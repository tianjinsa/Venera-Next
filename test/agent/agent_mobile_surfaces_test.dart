import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/button.dart' as prism show TonalButtonGroup;
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_attachment_view.dart';
import 'agent_images_resources_test.dart' show resourceImage;
import 'package:prism_ui/dialog.dart' as prism show AlertDialog;
import 'package:prism_ui/text_field.dart' as prism show TextFormField;
import 'package:prism_ui/search_field.dart' as prism show SearchField;
import 'package:prism_ui/sheet_header.dart' as prism show SheetDragHandle;
import 'package:prism_ui/snap_sheet.dart' as prism show SnapSheetRoute;
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_controller.dart';
import 'package:venera_next/features/agent/agent_history_view.dart';
import 'package:venera_next/features/agent/agent_page.dart';
import 'package:venera_next/features/agent/agent_settings_page.dart';
import 'package:venera_next/features/agent/agent_showcase_view.dart';
import 'package:venera_next/features/agent/agent_store.dart';

import 'agent_test_support.dart';

Finder _toolbarButton(String label) => find.byWidgetPredicate(
  (widget) => widget is MobileToolbarButton && widget.label == label,
);

void main() {
  testWidgets(
    'mobile selection overlays the row without shifting or narrowing its title',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 844);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final search = TextEditingController();
      addTearDown(search.dispose);
      final items = [
        for (final id in ['a', 'b'])
          AgentConversation(
            id: id,
            title: '较长的历史会话标题 $id',
            createdAt: 1,
            updatedAt: 2,
          ),
      ];
      final current = ValueNotifier('b');
      addTearDown(current.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: Scaffold(
            body: ValueListenableBuilder<String>(
              valueListenable: current,
              builder: (_, id, _) => AgentHistoryPanel(
                mobile: true,
                conversations: items,
                currentId: id,
                search: search,
                onSearch: (_) {},
                onNew: () {},
                onSelect: (c) => current.value = c.id,
                onRename: (_) {},
                onDelete: (_) async => false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.text(items.first.title);
      final mark = find.byKey(const ValueKey('agent-history-current'));
      final row = find.byKey(const ValueKey('history-a'));
      final background = find
          .ancestor(
            of: title,
            matching: find.byWidgetPredicate(
              (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
            ),
          )
          .first;
      Color? color() =>
          (tester.widget<DecoratedBox>(background).decoration
                  as ShapeDecoration)
              .color;
      final before = color();
      final rect = tester.getRect(title);
      double width() =>
          tester.renderObject<RenderBox>(title).constraints.maxWidth;
      final available = width();
      expect(find.descendant(of: row, matching: mark), findsNothing);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(mark, findsOneWidget);
      expect(tester.getTopLeft(mark), tester.getTopLeft(row));
      expect(tester.getRect(mark).overlaps(tester.getRect(title)), isFalse);
      expect(color(), isNot(before));
      expect(tester.getRect(title), rect);
      expect(width(), available);
      await tester.longPress(title);
      await tester.pumpAndSettle();
      expect(mark, findsNothing);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'history sheet opens every frame at tail including a revisited long conversation',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('agent-history-sheet-');
      configureAgentTestPaths(root.path);
      addTearDown(() => root.deleteSync(recursive: true));
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final store = (await tester.runAsync(
        () => AgentStore.open('${root.path}/agent'),
      ))!;
      final a = store.createConversation();
      final b = store.createConversation();
      for (final c in [a, b]) {
        final title = c == a ? 'earlier' : 'latest';
        for (var i = 0; i < 120; i++) {
          store.saveMessage(
            AgentMessage(
              id: '${c.id}-$i',
              conversationId: c.id,
              role: i.isEven ? 'user' : 'assistant',
              createdAt: i,
              parts: [
                {
                  'type': 'text',
                  'text': i == 119
                      ? '${'paragraph\n\n' * 35}**tail $title**'
                      : 'row $i $title',
                },
              ],
            ),
          );
        }
        store.saveConversation(
          c
            ..title = title
            ..updatedAt = c == a ? 1 : 2,
        );
      }
      final controller = AgentController(store);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: AgentPage(controller: controller),
        ),
      );
      final list = find.byKey(const ValueKey('agent-messages'));
      ScrollPosition position() =>
          tester.widget<ScrollView>(list).controller!.position;
      Future<void> nextFrame() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }

      Future<void> observe(AgentConversation target) async {
        final tail = find.text('tail ${target.title}', findRichText: true);
        var visible = 0;
        Rect? first;
        for (var i = 0; i < 300; i++) {
          await nextFrame();
          if (controller.conversation.id != target.id ||
              list.evaluate().isEmpty) {
            continue;
          }
          expect(position().extentAfter, lessThan(1), reason: 'frame $i');
          expect(position().isScrollingNotifier.value, isFalse);
          if (tail.evaluate().isEmpty) continue;
          expect(tester.getRect(list).overlaps(tester.getRect(tail)), isTrue);
          first ??= tester.getRect(tail);
          expect(tester.getRect(tail), first, reason: 'frame $i');
          if (++visible >= 25) return;
        }
        fail('target tail never became stable');
      }

      await observe(b);
      for (final target in [a, b]) {
        await tester.drag(list, const Offset(0, 380));
        await tester.pump(const Duration(milliseconds: 500));
        expect(position().extentAfter, greaterThan(100));
        await tester.tap(_toolbarButton('历史对话'));
        // The drag can start parsing offscreen replies. Let the worker port
        // deliver them during the sheet animation, just as in observe().
        for (var i = 0; i < 300; i++) {
          await nextFrame();
          if (!tester.binding.hasScheduledFrame) break;
        }
        expect(tester.binding.hasScheduledFrame, isFalse);
        await tester.tap(find.byKey(ValueKey('history-${target.id}')));
        await observe(target);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('phone draft previews and removal have separate tap targets', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);
    final image = resourceImage('draft');
    const file = AgentTextAttachment(
      id: 'file',
      name: '说明.txt',
      mimeType: 'text/plain',
      byteLength: 0,
    );
    final removed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (_, child) => MobileUiTheme(glass: 'standard', child: child!),
        home: Scaffold(
          body: AgentAttachmentStrip(
            images: [image.attachment],
            files: const [file],
            readImage: (_) => image.bytes,
            readFile: (_) => null,
            onRemoveImage: (item) => removed.add(item.id),
            onRemoveFile: (item) => removed.add(item.id),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final key in ['remove-file-file', 'remove-image-draft']) {
      final button = find.byKey(ValueKey(key));
      expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44));
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(removed, ['file', 'draft']);
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets(
    'large showcase count fits the corner and exposes its full value',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: Scaffold(
            body: MobileToolbar(
              title: const Text('Agent'),
              shortcuts: [
                MobileToolbarButton(
                  label: '历史对话',
                  icon: const Icon(Icons.history),
                  onPressed: () {},
                ),
                MobileToolbarButton(
                  label: '展示漫画',
                  icon: const Icon(Icons.view_sidebar_outlined),
                  count: 1234,
                  onPressed: () => taps++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = _toolbarButton('展示漫画');
      final badge = find.descendant(of: button, matching: find.byType(Badge));
      expect(
        find.descendant(of: badge, matching: find.text('99+')),
        findsOneWidget,
      );
      expect(
        tester
            .getSemantics(find.byIcon(Icons.view_sidebar_outlined))
            .getSemanticsData()
            .value,
        '1234',
      );
      expect(tester.getSize(button), tester.getSize(_toolbarButton('历史对话')));
      expect(tester.getSize(badge).height, lessThanOrEqualTo(16));
      await tester.tapAt(tester.getCenter(badge));
      expect(taps, 1);
    },
  );

  for (final glass in ['off', 'standard']) {
    testWidgets(
      'phone Agent sheets dismiss, select, and preserve navigation ($glass)',
      (tester) async {
        final root = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('agent-mobile-sheets-'),
        ))!;
        configureAgentTestPaths(root.path);
        final store = (await tester.runAsync(
          () => AgentStore.open('${root.path}/agent'),
        ))!;
        final earlier = store.createConversation()
          ..title = '较早的对话'
          ..updatedAt = 1;
        store.saveConversation(earlier);
        store.addShowcase(earlier.id, [
          const AgentComic(sourceKey: 'local', comicId: 'sample', title: '示例'),
        ], title: '合成展示');
        final controller = AgentController(store);
        await controller.newConversation();
        final original = controller.conversation.id;
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(390, 844)
          ..padding = const FakeViewPadding(top: 24, bottom: 34);
        try {
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: const [MobileUiLocalizations.delegate],
              builder: (_, child) => MobileUiTheme(glass: glass, child: child!),
              home: AgentPage(controller: controller),
            ),
          );
          await tester.pumpAndSettle();

          final emptyBadge = find.descendant(
            of: _toolbarButton('展示漫画'),
            matching: find.byType(Badge),
          );
          expect(emptyBadge, findsNothing);
          await tester.tap(_toolbarButton('历史对话'));
          await tester.pumpAndSettle();
          final history = find.byType(AgentHistoryPanel);
          final historyScroll = find.byKey(
            const ValueKey('agent-history-mobile-scroll'),
          );
          expect(
            ModalRoute.of(tester.element(history)),
            isA<prism.SnapSheetRoute>(),
          );
          expect(
            tester.widget<CustomScrollView>(historyScroll).primary,
            isTrue,
          );
          expect(find.byType(prism.SearchField), findsOneWidget);
          final searchInput = find.descendant(
            of: find.byType(prism.SearchField),
            matching: find.byType(EditableText),
          );
          await tester.enterText(searchInput, '较早');
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey('history-$original')), findsNothing);
          expect(find.byKey(ValueKey('history-${earlier.id}')), findsOneWidget);
          expect(controller.conversation.id, original);
          await tester.enterText(searchInput, '');
          await tester.pumpAndSettle();
          expect(find.byKey(ValueKey('history-$original')), findsOneWidget);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          final options = find.descendant(
            of: find.byKey(ValueKey('history-${earlier.id}')),
            matching: _toolbarButton('对话选项'),
          );
          await tester.tap(options);
          await tester.pumpAndSettle();
          await tester.tap(find.text('重命名'));
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.pumpAndSettle();
          final editor = find.descendant(
            of: find.byType(prism.TextFormField),
            matching: find.byType(EditableText),
          );
          await tester.enterText(editor, '重命名后的对话');
          expect(tester.getBottomLeft(find.text('确定')).dy, lessThan(844 - 300));
          await tester.tap(find.text('确定'));
          await tester.pumpAndSettle();
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          expect(store.conversations('重命名后').single.id, earlier.id);
          final renamed = '重命名后的对话';
          expect(
            find.byKey(const ValueKey('agent-history-delete-selected')),
            findsNothing,
          );

          expect(
            find.byKey(const ValueKey('agent-history-manage')),
            findsNothing,
          );
          await tester.tap(find.byKey(const ValueKey('agent-history-more')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('管理对话'));
          await tester.pumpAndSettle();
          final delete = find.byKey(
            const ValueKey('agent-history-delete-selected'),
          );
          expect(delete, findsOneWidget);
          await tester.tap(find.text(renamed));
          await tester.pumpAndSettle();
          await tester.tap(delete);
          await tester.pumpAndSettle();
          expect(find.byType(prism.AlertDialog), findsOneWidget);
          await tester.tap(find.text('取消'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('agent-history-manage')));
          await tester.pumpAndSettle();

          final handle = tester.getRect(find.byType(prism.SheetDragHandle));
          await tester.flingFrom(
            Offset(handle.center.dx, handle.bottom - 2),
            const Offset(0, 575),
            1600,
          );
          await tester.pumpAndSettle();
          expect(history, findsNothing);
          expect(controller.conversation.id, original);

          await tester.tap(_toolbarButton('历史对话'));
          await tester.pumpAndSettle();
          final title = find.descendant(
            of: history,
            matching: find.text(renamed),
          );
          final left = tester.getTopLeft(title).dx;
          final width = tester
              .renderObject<RenderBox>(title)
              .constraints
              .maxWidth;
          await tester.tap(title);
          await tester.pump();
          for (
            var i = 0;
            i < 100 && controller.conversation.id != earlier.id;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
          await tester.pumpAndSettle();
          expect(history, findsNothing);
          await tester.tap(_toolbarButton('历史对话'));
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(title).dx, closeTo(left, .01));
          expect(
            tester.renderObject<RenderBox>(title).constraints.maxWidth,
            closeTo(width, .01),
          );
          final row = find.byKey(ValueKey('history-${earlier.id}'));
          expect(
            find.descendant(
              of: row,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.selected == true,
              ),
            ),
            findsWidgets,
          );
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(controller.conversation.id, earlier.id);

          tester.view.physicalSize = const Size(320, 844);
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await tester.pumpAndSettle();
          final direct = _toolbarButton('展示漫画');
          final group = find.ancestor(
            of: direct,
            matching: find.byType(prism.TonalButtonGroup),
          );
          expect(
            find.descendant(of: group, matching: _toolbarButton('历史对话')),
            findsOneWidget,
          );
          expect(
            tester.widget<prism.TonalButtonGroup>(group).children,
            hasLength(2),
          );
          expect(
            find.descendant(of: direct, matching: find.text('1')),
            findsOneWidget,
          );
          final badge = tester.getRect(
            find.descendant(of: direct, matching: find.byType(Badge)),
          );
          final button = tester.getRect(direct);
          final historyButton = tester.getRect(_toolbarButton('历史对话'));
          expect(button.size, historyButton.size);
          expect(badge.height, lessThanOrEqualTo(16));
          expect(badge.width, lessThanOrEqualTo(16));
          expect(badge.top - button.top, inInclusiveRange(0, 5));
          expect(button.right - badge.right, inInclusiveRange(0, 5));
          for (final label in ['展示漫画', '历史对话', '新对话', 'Agent 设置']) {
            expect(_toolbarButton(label).hitTestable(), findsOneWidget);
          }
          await tester.tapAt(badge.center);
          await tester.pumpAndSettle();
          final showcase = find.byType(AgentShowcasePanel);
          expect(
            ModalRoute.of(tester.element(showcase)),
            isA<prism.SnapSheetRoute>(),
          );
          expect(
            tester.getBottomLeft(showcase).dy,
            lessThanOrEqualTo(844 - 34),
          );
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(showcase, findsNothing);
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.physicalSize = const Size(390, 844);
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const ValueKey('agent-settings')));
          await tester.pumpAndSettle();
          expect(find.byType(AgentSettingsPage), findsOneWidget);
          expect(find.byType(MobileToolbar), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byType(AgentSettingsPage), findsNothing);
          expect(controller.conversation.id, earlier.id);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
          tester.view
            ..resetViewInsets()
            ..resetPadding()
            ..resetPhysicalSize()
            ..resetDevicePixelRatio();
          await tester.runAsync(() => root.delete(recursive: true));
        }
      },
    );
  }
}
