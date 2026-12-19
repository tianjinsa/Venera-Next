import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/agent/agent_controller.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_session.dart';
import 'package:venera_next/features/agent/agent_store.dart';

import 'agent_test_support.dart';

// Release scans explicitly so that requests, errors and retries can be ordered
// independently of the host's SQLite speed.
class _SearchStore implements AgentStore {
  _SearchStore(this.store);
  final AgentStore store;
  final queries = <String>[];
  final first = Completer<List<AgentConversation>>();

  @override
  Future<AgentHistory> openingHistory([String? conversationId]) =>
      store.openingHistory(conversationId);

  @override
  Future<List<AgentConversation>> searchConversations(String query) {
    queries.add(query);
    if (queries.length == 1) return first.future;
    if (queries.length == 2) return Future.error(StateError('busy'));
    return store.searchConversations(query);
  }

  @override
  void close() => store.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('pending scans coalesce, and a failed query can be retried', () async {
    final root = await Directory.systemTemp.createTemp('agent-history-retry-');
    configureAgentTestPaths(root.path);
    addTearDown(() => root.delete(recursive: true));
    final store = await AgentStore.open('${root.path}/agent');
    final conversation = store.createConversation();
    store.saveMessage(
      AgentMessage(
        id: 'large',
        conversationId: conversation.id,
        role: 'user',
        createdAt: 1,
        parts: [
          {'type': 'text', 'text': 'needle${'x' * (1024 * 1024)}'},
        ],
      ),
    );
    // Open a small active chat. The long message lives in another session.
    store.createConversation();
    final gate = _SearchStore(store);
    final controller = await AgentController.open(gate);
    addTearDown(controller.dispose);
    final all = controller.conversations;
    final pending = [
      'n',
      'ne',
      'nee',
      'needle',
    ].map(controller.searchHistory).toList();
    expect(gate.queries, ['n']);
    gate.first.completeError(StateError('obsolete'));
    await Future.wait(pending);
    expect(gate.queries, ['n', 'needle']);
    expect(controller.historySearchState, AgentHistorySearchState.failed);
    expect(controller.conversations, same(all));
    await controller.searchHistory(controller.historyQuery);
    expect(controller.historySearchState, AgentHistorySearchState.ready);
    expect(controller.conversations.single.id, conversation.id);
    expect(gate.queries, ['n', 'needle', 'needle']);
  });

  test(
    'large history searches publish only the latest live snapshot',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'agent-history-search-',
      );
      configureAgentTestPaths(root.path);
      addTearDown(() => root.delete(recursive: true));
      final store = await AgentStore.open('${root.path}/agent');
      final target = store.createConversation()..title = 'Test title';
      store.saveConversation(target);
      store.saveMessage(
        AgentMessage(
          id: 'search',
          conversationId: target.id,
          role: 'user',
          createdAt: 1,
          parts: [
            {'type': 'text', 'text': 'Mixed 正文'},
          ],
        ),
      );
      for (var i = 0; i < 128; i++) {
        store.createConversation();
      }
      final controller = await AgentController.open(store);
      addTearDown(controller.dispose);
      final all = controller.conversations;
      final published = <String>[];
      var chatChanges = 0;
      controller.addListener(() => chatChanges++);
      controller.historySearchChanges.addListener(() {
        if (controller.historySearchState == AgentHistorySearchState.ready) {
          published.add(controller.historyQuery);
        }
      });
      final first = controller.searchHistory('Test');
      expect(controller.historySearchState, AgentHistorySearchState.searching);
      expect(controller.conversations, same(all));
      await Future.wait([
        first,
        controller.searchHistory('不存在'),
        controller.searchHistory('  M_x%d 正文  '),
      ]);
      expect(published, ['  M_x%d 正文  ']);
      expect(controller.conversations.single.id, target.id);
      expect(controller.conversations.single.messageCount, 1);
      expect(
        controller.conversations.single.storageBytes,
        all.firstWhere((c) => c.id == target.id).storageBytes,
      );
      await Future.wait([
        controller.searchHistory('无'),
        controller.searchHistory(''),
      ]);
      expect(published, ['  M_x%d 正文  ', '']);
      expect(controller.conversations.map((c) => c.id), all.map((c) => c.id));
      expect(chatChanges, 0);

      final beforeRename = controller.searchHistory('改名');
      controller.renameConversation(target, '改名');
      await beforeRename;
      expect(controller.conversations.single.id, target.id);
      expect(controller.historySearchState, AgentHistorySearchState.ready);
      final beforeDelete = controller.searchHistory('正文');
      await controller.deleteConversation(target);
      await beforeDelete;
      expect(controller.conversations, isEmpty);
      expect(controller.historySearchState, AgentHistorySearchState.ready);
      final abandoned = controller.searchHistory('');
      controller.dispose();
      await abandoned;
      expect(controller.conversations, isEmpty);
    },
  );

  test(
    'large on-disk sessions load in order and only the latest selection wins',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'agent-history-entry-',
      );
      configureAgentTestPaths(root.path);
      addTearDown(() async {
        await AgentSession.reset();
        await root.delete(recursive: true);
      });
      final store = await AgentStore.open('${root.path}/agent');
      final empty = store.createConversation();
      final first = store.createConversation();
      final second = store.createConversation();
      for (final conversation in [first, second]) {
        for (var i = 0; i < 256; i++) {
          store.saveMessage(
            AgentMessage(
              id: '${conversation.id}-$i',
              conversationId: conversation.id,
              role: i.isEven ? 'user' : 'assistant',
              createdAt: i,
              parts: [
                {'type': 'text', 'text': '正文 $i from ${conversation.id}'},
              ],
            ),
          );
        }
        store.saveMessage(
          AgentMessage(
            id: 'pending-${conversation.id}',
            conversationId: conversation.id,
            createdAt: 300,
            role: 'user',
            state: 'pending_task',
            parts: [
              {'type': 'text', 'text': 'later'},
            ],
          ),
        );
      }
      store.close();
      final controller = await AgentSession.open();
      final all = controller.conversations;
      final a = all.singleWhere((c) => c.id == first.id);
      final b = all.singleWhere((c) => c.id == second.id);
      void check(AgentConversation c) {
        expect(controller.conversation.id, c.id);
        expect(controller.messages.map((m) => m.id), [
          for (var i = 0; i < 256; i++) '${c.id}-$i',
        ]);
        expect(controller.pendingMessages.single.id, 'pending-${c.id}');
        expect(controller.messages.last.text, '正文 255 from ${c.id}');
      }

      check(b);
      final switches = <String>[];
      controller.addListener(() => switches.add(controller.conversation.id));
      final opening = controller.selectConversation(a);
      await Future<void>.value();
      await Future.wait([
        opening,
        controller.selectConversation(empty),
        controller.selectConversation(b),
      ]);
      check(b);
      expect(switches, isEmpty);
      await controller.selectConversation(a);
      check(a);
      controller.searchHistory('正文 0 from ${b.id}');
      expect(controller.conversations.single.id, b.id);
      final discarded = controller.selectConversation(b);
      await Future<void>.value();
      await controller.deleteConversation(b);
      await discarded;
      check(a);
      expect(controller.conversations, isEmpty);
    },
  );
}
