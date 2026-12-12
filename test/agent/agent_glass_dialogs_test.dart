import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/dialog.dart' as prism show AlertDialog;
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_controller.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_page.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'agent_test_support.dart';

class _ReplyClient extends AgentClient {
  @override
  Future<AgentResponse> complete({
    required AgentModel model,
    required String apiKey,
    required String? thinkingId,
    required List<AgentJson> messages,
    required List<AgentJson> tools,
    required AgentRun run,
    required AgentDelta onDelta,
  }) async => const AgentResponse('已更新清单。', '', []);
}

void main() {
  setUp(useFrameSynchronousMarkdown);
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late AgentStore store;
  late AgentController controller;
  late AgentConversation earlier;
  const model = AgentModel(
    id: 'test',
    name: '阅读助手',
    baseUrl: 'https://example.invalid/v1',
    model: 'synthetic',
  );
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('agent-glass-dialogs-');
    configureAgentTestPaths(directory.path);
    store = await AgentStore.open(directory.path);
    await store.saveSettings(const AgentSettings(models: [model]), {});
    earlier = store.createConversation()
      ..title = '较早的对话'
      ..updatedAt = 1;
    store.saveConversation(earlier);
    final current = store.createConversation(modelId: model.id)..title = '秋季清单';
    store.saveConversation(current);
    for (final (role, text) in [
      ('user', '整理本周阅读清单'),
      ('assistant', '已整理清单。'),
    ]) {
      store.saveMessage(
        AgentMessage(
          id: role,
          conversationId: current.id,
          role: role,
          createdAt: 2,
          modelId: model.id,
          parts: [
            {'type': 'text', 'text': text},
          ],
        ),
      );
    }
    controller = AgentController(store, client: _ReplyClient());
  });
  tearDown(() async {
    controller.dispose();
    await directory.delete(recursive: true);
  });

  testWidgets(
    'glass phone dialogs cancel and commit only the requested edit, deletion or discard',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844)
        ..padding = const FakeViewPadding(top: 24, bottom: 34);
      addTearDown(tester.view.reset);
      addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) =>
              MobileUiTheme(glass: 'standard', child: child!),
          home: AgentPage(controller: controller, standalone: true),
        ),
      );
      await tester.pumpAndSettle();
      final dialog = find.byType(prism.AlertDialog);
      Finder action(String label) => find.byWidgetPredicate(
        (w) => w is MobileToolbarButton && w.label == label,
      );
      Future<void> tap(Finder finder) async {
        expect(finder.hitTestable(), findsOneWidget);
        await tester.tap(finder.hitTestable());
        await tester.pumpAndSettle();
      }

      Future<void> edit(String text) async {
        await tap(action('编辑后重发'));
        final field = find.descendant(
          of: dialog,
          matching: find.byType(EditableText),
        );
        await tester.enterText(field, text);
        await tester.pump();
      }

      List<String> transcript() => store
          .messages(controller.conversation.id)
          .map((m) => m.text)
          .toList();
      await edit('取消的修改');
      await tap(find.text('取消'));
      expect(transcript(), ['整理本周阅读清单', '已整理清单。']);
      await edit('仅整理周末清单');
      await tap(find.text('确定'));
      expect(transcript(), ['仅整理周末清单', '已更新清单。']);

      await tap(action('历史对话'));
      final options = find.descendant(
        of: find.byKey(ValueKey('history-${earlier.id}')),
        matching: action('对话选项'),
      );
      Future<void> deletion() async {
        await tap(options);
        await tap(find.text('删除'));
        expect(tester.widget<prism.AlertDialog>(dialog).destructive, isTrue);
      }

      await deletion();
      await tap(find.text('取消'));
      expect(store.conversations(earlier.title).single.id, earlier.id);
      await deletion();
      await tap(find.byKey(const ValueKey('agent-confirm-delete')));
      expect(store.conversations(earlier.title), isEmpty);
      expect(transcript().first, '仅整理周末清单');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tap(find.byKey(const ValueKey('agent-settings')));
      await tapAgentSetting(tester, 'agent-settings-models');
      await tap(find.text(model.name));
      final name = find.descendant(
        of: find.byKey(const ValueKey('agent-model-name')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(name, '尚未保存的草稿');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await tap(find.text('继续编辑'));
      expect(tester.widget<EditableText>(name).controller.text, '尚未保存的草稿');
      expect(store.settings.models.single.name, model.name);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.text('放弃修改'));
      expect(find.text('模型管理'), findsOneWidget);
      expect(store.settings.models.single.name, model.name);
      expect(tester.takeException(), isNull);
    },
  );
}
