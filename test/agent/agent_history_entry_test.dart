import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_session.dart';
import 'package:venera_next/features/agent/agent_store.dart';

import 'agent_test_support.dart';

void main() {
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
      await Future<void>.delayed(Duration.zero);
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
      await Future<void>.delayed(Duration.zero);
      await controller.deleteConversation(b);
      await discarded;
      check(a);
      expect(controller.conversations, isEmpty);
    },
  );
}
