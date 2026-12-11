import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'package:venera_next/features/agent/agent_tools.dart';

const _piece = '固定本地回放0123456789abcdef';
const _count = 3000;

List<List<int>> _events(AgentProtocol protocol) {
  Map<String, Object?> chat(
    String args, {
    bool first = false,
    bool last = false,
  }) => {
    'choices': [
      {
        'delta': {
          'tool_calls': [
            {
              'index': 0,
              if (first) 'id': 'call',
              'function': {
                if (first) 'name': 'search_source',
                'arguments': args,
              },
            },
          ],
        },
        if (last) 'finish_reason': 'tool_calls',
      },
    ],
  };
  final events = switch (protocol) {
    AgentProtocol.chat => [
      chat('{"keyword":"', first: true),
      ...List.filled(_count, chat(_piece)),
      chat('"}', last: true),
    ],
    AgentProtocol.responses => [
      {
        'type': 'response.output_item.added',
        'output_index': 0,
        'item': {
          'type': 'function_call',
          'call_id': 'call',
          'name': 'search_source',
          'arguments': '{"keyword":"',
        },
      },
      ...List.filled(_count, {
        'type': 'response.function_call_arguments.delta',
        'output_index': 0,
        'delta': _piece,
      }),
      {
        'type': 'response.function_call_arguments.delta',
        'output_index': 0,
        'delta': '"}',
      },
      {
        'type': 'response.completed',
        'response': {'status': 'completed'},
      },
    ],
    AgentProtocol.messages => [
      {
        'type': 'content_block_start',
        'index': 0,
        'content_block': {'type': 'text', 'text': ''},
      },
      ...List.filled(_count, {
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'text_delta', 'text': _piece},
      }),
      {'type': 'content_block_stop', 'index': 0},
      {
        'type': 'message_delta',
        'delta': {'stop_reason': 'end_turn'},
      },
      {'type': 'message_stop'},
    ],
  };
  return [
    for (final event in events) utf8.encode('data: ${jsonEncode(event)}\n\n'),
    if (protocol == AgentProtocol.chat) utf8.encode('data: [DONE]\n\n'),
  ];
}

void main() {
  test('local protocol streams and cancellation after completed waits', () async {
    for (final protocol in AgentProtocol.values) {
      final events = _events(protocol);
      final parse = <int>[], cancel = <int>[];
      for (var i = 0; i < 7; i++) {
        final run = AgentRun();
        final clock = Stopwatch()..start();
        final result = await AgentClient.readResponse(
          Stream.fromIterable(events),
          run,
          (_, _) {},
          protocol: protocol,
        );
        final us = clock.elapsedMicroseconds;
        final text = protocol == AgentProtocol.messages
            ? result.text
            : jsonDecode(result.tools.single.arguments)['keyword'];
        expect(text, _piece * _count);
        clock.reset();
        run.cancel();
        await Future<void>.delayed(Duration.zero);
        if (i >= 2) {
          parse.add(us);
          cancel.add(clock.elapsedMicroseconds);
        }
      }
      parse.sort();
      cancel.sort();
      print(
        '${protocol.id} events=${events.length} parse_us=${parse[2]} cancel_drain_us=${cancel[2]}',
      );
    }
  });
  test('tool bytes in eight consecutive requests', () async {
    final root = await Directory.systemTemp.createTemp('venera-tools-');
    final store = await AgentStore.open(root.path);
    try {
      final tools = AgentTools(store);
      for (final protocol in AgentProtocol.values) {
        final model = AgentModel(
          id: 'local',
          name: 'local',
          model: 'local',
          baseUrl: 'https://example.invalid',
          protocol: protocol,
        );
        final history = <AgentJson>[];
        var total = 0, schemas = 0;
        for (var i = 0; i < 8; i++) {
          history.add({'role': 'user', 'content': '列出来源 $i'});
          final body = AgentClient.requestBody(
            model: model,
            thinkingId: null,
            messages: history,
            tools: tools.availableSchemas,
          );
          schemas = utf8.encode(jsonEncode(body['tools'])).length;
          total += utf8.encode(jsonEncode(body)).length;
          history.add({'role': 'assistant', 'content': '本地回放'});
        }
        print(
          '${protocol.id} tools=${tools.availableSchemas.length} tools_bytes=$schemas eight_body_bytes=$total',
        );
      }
    } finally {
      store.close();
      await root.delete(recursive: true);
    }
  });
}
