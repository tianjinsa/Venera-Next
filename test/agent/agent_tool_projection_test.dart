import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'package:venera_next/features/agent/agent_tools.dart';
import 'package:venera_next/features/agent/agent_web_reader.dart';
import 'package:venera_next/features/agent/agent_wire.dart';

import 'agent_test_support.dart';
import 'agent_web_search_fixtures.dart';

const _model = AgentModel(
  id: 'fixture',
  name: 'Fixture',
  baseUrl: 'https://example.invalid/v1',
  model: 'fixture',
);

const _requestedUrl = 'https://example.org/lookup';
const _citationUrl = 'https://example.org/evidence';
const _timestamp = '2026-12-10T00:00:00.000Z';

AgentJson _call(String id, String name, AgentJson args, AgentJson result) => {
  'type': 'tool_call',
  'id': id,
  'name': name,
  'arguments': args,
  'state': 'done',
  'result': result,
};

AgentMessage _message(String conversationId, List<AgentJson> calls) =>
    AgentMessage(
      id: 'fixture-response',
      conversationId: conversationId,
      role: 'assistant',
      createdAt: 1,
      parts: calls,
    );

Map<String, String> _receipts(AgentMessage message) => {
  for (final row in agentWire([message], _model))
    if (row['role'] == 'tool')
      row['tool_call_id'] as String: row['content'] as String,
};

void _compareSize(String name, AgentJson local, String projected) {
  final before = utf8.encode(jsonEncode(local)).length;
  final after = utf8.encode(projected).length;
  // Printed for repeatable UTF-8 comparison of the same fixed receipt.
  stdout.writeln('$name UTF-8 bytes: $before -> $after');
  expect(after, lessThan(before ~/ 2), reason: name);
}

void main() {
  test('web projection can read a redirected document to the end', () async {
    final root = await Directory.systemTemp.createTemp('agent-projection-');
    configureAgentTestPaths(root.path);
    final store = await AgentStore.open('${root.path}/agent');
    addTearDown(() async {
      store.close();
      await root.delete(recursive: true);
    });
    final evidence = '[核对资料](https://example.org/appendix) 链接与证据正文。';
    final article = '${'文' * 3999}📚$evidence${'证据' * 5200}';
    final adapter = SearchTestAdapter((request, _) {
      if (request.uri.path == '/lookup') {
        return searchBody(
          '',
          status: 302,
          headers: {
            'location': ['/evidence'],
          },
        );
      }
      return searchBody(
        article,
        headers: {
          'content-type': ['text/markdown; charset=utf-8'],
        },
      );
    });
    final tools = AgentTools(
      store,
      webReader: AgentWebReader(createDio: adapter.dio),
    );
    final conversation = store.createConversation();
    final context = AgentToolContext(conversation.id, AgentRun());
    final args = {
      'pages': [
        {'url': _requestedUrl, 'max_chars': 30000},
        {'url': _requestedUrl, 'unknown': true},
      ],
    };
    final local = await tools.execute('read_web', args, context);
    final rows = local['data']['results'] as List;
    expect(rows[0]['markdown'], article);
    expect(rows[0]['has_more'], false);
    rows[0]['retrieved_at'] = _timestamp;
    final message = _message(conversation.id, [
      _call('read', 'read_web', args, local),
    ]);
    store.saveMessage(message);
    final encoded = _receipts(store.messages(conversation.id).single)['read']!;
    final projected = jsonDecode(encoded)['data'];
    expect(projected['summary'], local['data']['summary']);
    expect(projected['results'][1], rows[1]);
    _compareSize('read_web', local, encoded);

    final combined = StringBuffer();
    final offsets = <int>[];
    var current = projected['results'][0];
    while (true) {
      expect(current['requested_url'], _requestedUrl);
      expect(current['url'], _citationUrl);
      expect(current['content_type'], 'text/markdown');
      expect(current['total_chars'], article.length);
      expect(current['start_char'], combined.length);
      combined.write(current['markdown']);
      if (current['has_more'] != true) break;
      final offset = current['next_start_char'] as int;
      expect(offset, combined.length);
      expect(offset, lessThan(article.length));
      offsets.add(offset);
      final receipt = await tools.execute('read_web', {
        'pages': [
          {'url': current['requested_url'], 'start_char': offset},
        ],
      }, context);
      current = jsonDecode(
        agentToolContent(receipt, tool: 'read_web'),
      )['data']['results'][0];
    }
    expect(offsets, [3999, 7999, 11999]);
    expect(combined.toString(), article);
    expect(combined.toString(), contains(evidence));
    expect(adapter.requests, hasLength(2));
    expect(
      store.messages(conversation.id).single.tools.single['result'],
      local,
    );
  });

  test('large search receipts stay verifiable and paired across protocols', () {
    final search = {
      'ok': true,
      'data': {
        'keyword': '固定样本',
        'per_source': 40,
        'next_continuations': {
          'numbered': {'page': 2},
          'opaque': {
            'cursor': 'source token',
            'offset': 40,
            'page_revision': 'a' * 64,
          },
        },
        'summary': {'total': 3, 'ok': 2, 'skipped': 0, 'failed': 1},
        'results': [
          for (final source in ['numbered', 'opaque'])
            {
              'source_key': source,
              'status': 'ok',
              'has_more': true,
              'count_on_page': source == 'opaque' ? 54 : 40,
              'items': [
                for (var i = 0; i < 40; i++)
                  {
                    'source_key': source,
                    'comic_id': '$source-$i',
                    'title': '样本 $i',
                    'subtitle': '作者',
                    'url': 'https://example.org/$source/$i',
                    'description': '固定脱敏漫画描述。' * 160,
                    'tags': List.generate(24, (tag) => '分类 $tag'),
                  },
              ],
            },
          {
            'source_key': 'failed',
            'status': 'failed',
            'error': {'code': 'SEARCH_FAILED', 'message': '固定错误'},
          },
        ],
      },
    };
    final web = {
      'ok': true,
      'data': {
        'engine': 'fixture',
        'retrieved_at': _timestamp,
        'returned_count': 10,
        'results': [
          for (var index = 0; index < 10; index++)
            {
              'title': '网页样本 $index',
              'url': 'https://example.org/web/$index',
              'snippet': '固定脱敏网页摘要。' * 200,
            },
        ],
      },
    };
    final message = _message('fixture', [
      _call('search_comics', 'search_all', {'keyword': '固定样本'}, search),
      _call('search_web', 'search_web', {'query': '固定样本'}, web),
    ]);
    final projected = _receipts(message);
    _compareSize('search_all', search, projected['search_comics']!);
    _compareSize('search_web', web, projected['search_web']!);

    final compact = jsonDecode(projected['search_comics']!)['data'];
    expect(
      compact['next_continuations'],
      (search['data'] as Map)['next_continuations'],
    );
    final comicRows = compact['results'] as List;
    expect(comicRows.last, ((search['data'] as Map)['results'] as List).last);
    for (final row in comicRows.take(2)) {
      final source = row['source_key'];
      final items = row['items'] as List;
      expect(
        items.map((item) => item['comic_id']),
        List.generate(40, (i) => '$source-$i'),
      );
      expect(items.last['url'], 'https://example.org/$source/39');
      expect(items.last['description_truncated'], true);
      expect(items.last['tags_truncated'], true);
    }
    final links =
        jsonDecode(projected['search_web']!)['data']['results'] as List;
    expect(
      links.map((row) => row['url']),
      List.generate(10, (i) => 'https://example.org/web/$i'),
    );
    expect(links.every((row) => row['snippet_truncated'] == true), true);

    final user = AgentMessage(
      id: 'fixture-user',
      conversationId: 'fixture',
      role: 'user',
      createdAt: 0,
      parts: [
        {'type': 'text', 'text': '比较搜索结果并核对来源'},
      ],
    );
    for (final protocol in AgentProtocol.values) {
      final model = AgentModel.fromJson({
        ..._model.toJson(),
        'protocol': protocol.id,
      });
      final request = AgentClient.requestBody(
        model: model,
        thinkingId: null,
        messages: agentWire([user, message], model),
        tools: AgentTools.schemas,
      );
      final items =
          (request[protocol == AgentProtocol.responses ? 'input' : 'messages']
                  as List)
              .cast<Map>();
      final (callIds, outputs) = switch (protocol) {
        AgentProtocol.chat => (
          (items.firstWhere((row) => row['role'] == 'assistant')['tool_calls']
                  as List)
              .map((row) => row['id']),
          {
            for (final row in items.where((row) => row['role'] == 'tool'))
              row['tool_call_id']: row['content'],
          },
        ),
        AgentProtocol.responses => (
          items
              .where((row) => row['type'] == 'function_call')
              .map((row) => row['call_id']),
          {
            for (final row in items.where(
              (row) => row['type'] == 'function_call_output',
            ))
              row['call_id']: row['output'],
          },
        ),
        AgentProtocol.messages => (
          (items.firstWhere((row) => row['role'] == 'assistant')['content']
                  as List)
              .where((row) => row['type'] == 'tool_use')
              .map((row) => row['id']),
          {
            for (final row in (items.last['content'] as List).where(
              (row) => row['type'] == 'tool_result',
            ))
              row['tool_use_id']: row['content'],
          },
        ),
      };
      expect(callIds, projected.keys, reason: protocol.id);
      expect(outputs, projected, reason: protocol.id);
    }
  });
}
