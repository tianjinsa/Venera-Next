import 'dart:async';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/navigation_dock.dart' show FloatingNavigationBar;
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_controller.dart';
import 'package:venera_next/features/agent/agent_integration.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_message_view.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'package:venera_next/features/agent/agent_session.dart';
import 'package:venera_next/components/navigation_bar.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/mobile_dock_inset.dart';
import 'package:venera_next/features/agent/agent_floating_composer.dart';
import 'agent_images_resources_test.dart' show resourceImage;
import 'agent_test_support.dart';

class _StreamingClient extends AgentClient {
  late AgentDelta _onDelta;
  late Completer<AgentResponse> _response;

  void emit(String text) => _onDelta('text', text);

  @override
  Future<AgentResponse> complete({
    required AgentModel model,
    required String apiKey,
    required String? thinkingId,
    required List<AgentJson> messages,
    required List<AgentJson> tools,
    required AgentRun run,
    required AgentDelta onDelta,
  }) {
    _onDelta = onDelta;
    _response = Completer<AgentResponse>();
    return run.wait(_response.future);
  }
}

void main() {
  setUp(useFrameSynchronousMarkdown);
  const model = AgentModel(
    id: 'streaming',
    name: '流式模型',
    baseUrl: 'https://example.invalid/v1',
    model: 'test',
    supportsVision: true,
  );
  final input = find.byKey(const ValueKey('agent-input'));
  final send = find.byKey(const ValueKey('agent-send'));
  final pause = find.byKey(const ValueKey('agent-stop'));
  final messages = find.byKey(const ValueKey('agent-messages'));
  late Directory root;
  late AgentStore store;
  late AgentController controller;
  late _StreamingClient client;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('agent-chat-interaction-');
    configureAgentTestPaths(root.path);
    store = await AgentStore.open('${root.path}/agent');
    await store.saveSettings(const AgentSettings(models: [model]), {});
    client = _StreamingClient();
    controller = AgentController(store, client: client);
  });

  tearDown(() async {
    controller.dispose();
    await root.delete(recursive: true);
  });

  Future<void> pumpAgent(
    WidgetTester tester, {
    bool withNavigation = false,
    bool withDock = false,
    String? glass,
    bool reduceMotion = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = glass == null
        ? const Size(400, 900)
        : const Size(320, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final page = AgentPage(
      controller: controller,
      imagePicker: () async => [resourceImage('draft')],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: glass == null
            ? null
            : (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(2),
                  disableAnimations: reduceMotion,
                ),
                child: MobileUiTheme(
                  glass: glass,
                  child: MobileDockInset(clearance: 70, child: child!),
                ),
              ),
        home: withNavigation || withDock
            ? NaviPane(
                initialPage: withDock ? agentTabIndex : 1,
                paneItems: [
                  PaneItemEntry(
                    label: '首页',
                    icon: Icons.home_outlined,
                    activeIcon: Icons.home,
                    mobileGlyph: withDock ? MobileNavGlyphs.home : null,
                  ),
                  if (withDock)
                    PaneItemEntry(
                      label: '收藏',
                      icon: Icons.favorite_outline,
                      activeIcon: Icons.favorite,
                      mobileGlyph: MobileNavGlyphs.favorites,
                    ),
                  agentPaneItem,
                  if (withDock)
                    for (final (label, glyph) in [
                      ('探索', MobileNavGlyphs.explore),
                      ('分类', MobileNavGlyphs.categories),
                    ])
                      PaneItemEntry(
                        label: label,
                        icon: Icons.explore_outlined,
                        activeIcon: Icons.explore,
                        mobileGlyph: glyph,
                      ),
                ],
                paneActions: const [],
                pageBuilder: (_) => page,
                observer: NaviObserver(),
                navigatorKey: GlobalKey<NavigatorState>(),
              )
            : page,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('keyboard insets reuse mobile conversation rows', (tester) async {
    addTearDown(tester.view.resetViewInsets);
    for (var i = 0; i < 4; i++) {
      store.saveMessage(
        AgentMessage(
          id: 'ime-$i',
          conversationId: controller.conversation.id,
          role: 'user',
          createdAt: i + 1,
          state: 'done',
          parts: [
            {'type': 'text', 'text': '消息 $i'},
          ],
        ),
      );
    }
    controller.reload();
    await pumpAgent(tester, glass: 'standard');
    SliverPadding tail() =>
        tester.widget<CustomScrollView>(messages).slivers.last as SliverPadding;
    final original = tail();
    final position = tester
        .widget<CustomScrollView>(messages)
        .controller!
        .position;
    final before = tester.getRect(messages);
    for (final height in [120.0, 180.0, 240.0, 300.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: height);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tail().child, same(original.child));
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(messages), before);
    expect(
      tail().padding.resolve(TextDirection.ltr).bottom,
      greaterThan(original.padding.resolve(TextDirection.ltr).bottom + 180),
    );
    expect(position.extentAfter, lessThan(1));
    expect(input.hitTestable(), findsOneWidget);
    expect(tail().child, same(original.child));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'tab lays out at the tail or the saved reading position on its first frame',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 720);
      addTearDown(tester.view.reset);
      controller.dispose();
      controller = (await tester.runAsync(AgentSession.open))!;
      store = controller.store;
      addTearDown(AgentSession.reset);
      final id = controller.conversation.id;
      void append(int start, int count) {
        for (var i = start; i < start + count; i++) {
          store.saveMessage(
            AgentMessage(
              id: 'row-$i',
              conversationId: id,
              role: i.isEven ? 'user' : 'assistant',
              createdAt: i + 1,
              state: 'done',
              parts: [
                {'type': 'text', 'text': '第 $i 条 ${'较长的一段。' * (1 + i % 7)}'},
              ],
            ),
          );
        }
      }

      append(0, 36);
      controller.reload();
      final active = ValueNotifier(false);
      addTearDown(active.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          home: MobileUiTheme(
            glass: 'off',
            child: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (_, open, _) => open
                  ? const AgentPage(key: PageStorageKey('agent'))
                  : const SizedBox(),
            ),
          ),
        ),
      );
      Future<ScrollPosition> enter() async {
        active.value = true;
        await tester.pump();
        return tester.widget<CustomScrollView>(messages).controller!.position;
      }

      Future<void> leave() async {
        active.value = false;
        await tester.pump();
      }

      final initial = await enter();
      expect(initial.extentAfter, lessThan(1));
      expect(initial.isScrollingNotifier.value, isFalse);
      expect(
        find.byKey(const ValueKey('row-35')).hitTestable(),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      await tester.dragFrom(tester.getCenter(messages), const Offset(0, 320));
      await tester.pumpAndSettle();
      final held = initial.pixels;
      expect(initial.extentAfter, greaterThan(100));
      await leave();
      append(36, 6);
      controller.reload();
      final restored = await enter();
      expect(restored.pixels, closeTo(held, .1));
      await tester.pumpAndSettle();
      expect(restored.pixels, closeTo(held, .1));
      await tester.tap(find.byKey(const ValueKey('agent-jump-bottom')));
      await tester.pumpAndSettle();
      expect(restored.extentAfter, lessThan(1));
      await leave();
      append(42, 8);
      controller.reload();
      final latest = await enter();
      expect(latest.extentAfter, lessThan(1));
      expect(latest.isScrollingNotifier.value, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('prepending batches retains the visible row and full search', (
    tester,
  ) async {
    final id = controller.conversation.id;
    for (var i = 0; i < 96; i++) {
      store.saveMessage(
        AgentMessage(
          id: 'history-$i',
          conversationId: id,
          role: i.isEven ? 'user' : 'assistant',
          createdAt: i,
          parts: [
            {'type': 'text', 'text': 'query-$i ${'内容。' * (i % 5 + 1)}'},
          ],
        ),
      );
    }
    controller.reload();
    final other = store.createConversation();
    await pumpAgent(tester, glass: 'off');
    final list = tester.widget<CustomScrollView>(messages);
    ScrollPosition getPosition() =>
        tester.widget<CustomScrollView>(messages).controller!.position;
    var position = getPosition();
    Finder row(int i) => find.byKey(ValueKey('history-$i'));
    expect(row(95).hitTestable(), findsOneWidget);
    expect(position.extentAfter, lessThan(1));
    expect(row(0), findsNothing);
    expect(list.semanticChildCount, 16);
    controller.searchHistory('query-0 ');
    expect(controller.conversations.single.id, id);
    final original = controller.conversation;
    await tester.dragFrom(tester.getCenter(messages), const Offset(0, 320));
    await tester.pumpAndSettle();
    for (var i = 80; i >= 16; i -= 16) {
      for (var tries = 0; tries < 4; tries++) {
        position.jumpTo(position.minScrollExtent);
        await tester.pumpAndSettle();
        if (find.text('加载更早的消息').hitTestable().evaluate().isNotEmpty) break;
      }
      final top = tester.getTopLeft(row(i));
      final offset = position.pixels;
      await tester.tap(find.text('加载更早的消息'));
      await tester.pump();
      expect(tester.getTopLeft(row(i)), top);
      expect(position.pixels, closeTo(offset, .1));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(row(i)), top);
      if (i == 80 || i == 16) {
        await tester.runAsync(() => controller.selectConversation(other));
        await tester.pump();
        expect(messages, findsNothing);
        var builtUsers = 0;
        final previous = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, _) {
          if (element.widget is AgentUserMessageView) builtUsers++;
        };
        try {
          await tester.runAsync(() => controller.selectConversation(original));
          await tester.pumpAndSettle();
          position = getPosition();
          expect(tester.getTopLeft(row(i)), top);
          expect(
            builtUsers,
            lessThan(10),
            reason: 'skip off-screen rows on restore',
          );
        } finally {
          debugOnRebuildDirtyWidget = previous;
        }
      }
    }
    expect(find.text('加载更早的消息'), findsNothing);
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    expect(row(0).hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agent-jump-bottom')));
    await tester.pumpAndSettle();
    expect(row(95).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final finishDelay in [300, 35]) {
    testWidgets(
      'full chat paints timed Chinese packets, finish at ${finishDelay}ms',
      (tester) async {
        final camera = GlobalKey();
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(390, 1000);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: TargetPlatform.android),
            localizationsDelegates: const [MobileUiLocalizations.delegate],
            home: MobileUiTheme(
              glass: 'off',
              child: RepaintBoundary(
                key: camera,
                child: AgentPage(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(input, '写三段');
        await tester.pump();
        await tester.tap(send);
        await tester.pump();
        final packets = ['甲' * 96, '乙' * 96, '丙' * 96];
        // Sample the composited page, including the terminal turn's new layout.
        // Count ink only within the corresponding paragraph's glyph boxes.
        Future<List<int>> ink() async {
          final paragraphs = find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().startsWith('甲'),
          );
          if (paragraphs.evaluate().isEmpty) return [];
          final para = tester.renderObject<RenderParagraph>(paragraphs);
          final scene =
              camera.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          return agentGlyphInk(tester, scene, para, inset: 1);
        }

        final end = 1300 + finishDelay;
        int? tail;
        final first = <int, int>{};
        final finishFrames = <int>{};
        var peak = 0;
        final settled = <int, int>{};
        var received = 0, atFinish = -1, lastRevision = -1, lastPainted = 0;
        for (var ms = 0; ms <= end + 300; ms += 5) {
          await tester.pump(Duration(milliseconds: ms == 0 ? 0 : 5));
          if (ms % 650 == 0 && ms <= 1300) {
            lastRevision = controller.streamRevision.value;
            client.emit(packets[ms ~/ 650]);
            received += 96;
          }
          if (ms == end) {
            if (finishDelay == 35) {
              expect(controller.streamRevision.value, lastRevision);
            }
            client._response.complete(
              AgentResponse(packets.join(), '', const []),
            );
            await tester.pump();
            await tester.pump();
            expect(controller.busy, isFalse);
          }
          if (ms % 10 != 0 && ms != end) continue;
          final pixels = await ink();
          for (final n in [1, 97, 193]) {
            if (pixels.length >= n && pixels[n - 1] < 200) {
              first.putIfAbsent(n, () => ms);
            }
          }
          final painted = pixels.where((v) => v < 200).length;
          expect(painted, greaterThanOrEqualTo(lastPainted));
          lastPainted = painted;
          if (received - painted > peak) peak = received - painted;
          for (final n in [96, 192, 288]) {
            if (pixels.length >= n && pixels[n - 1] < 55) {
              settled.putIfAbsent(n, () => ms);
            }
          }
          if (ms == end) atFinish = painted;
          if (ms >= end) {
            expect(pixels.first, lessThan(55));
            finishFrames.add(painted);
          }
          if (ms >= end && settled.containsKey(288)) {
            tail = ms - end;
            break;
          }
        }
        final firstInk = first[1]!;
        final idle = [
          (first[97]! - settled[96]!).clamp(0, 650),
          (first[193]! - settled[192]!).clamp(0, 650),
        ];
        debugPrint(
          'PAGE_CADENCE delay=$finishDelay first=$firstInk idle=$idle peak=$peak atFinish=$atFinish tail=$tail',
        );
        expect(firstInk, inInclusiveRange(0, 32));
        expect(idle, everyElement(lessThanOrEqualTo(110)));
        expect(finishFrames.length, greaterThan(3));
        expect(peak, lessThanOrEqualTo(128));
        if (finishDelay == 35) {
          // The third delta has not been notified yet. Its first ink follows
          // the already painted prefix in the completed turn.
          expect(atFinish, inInclusiveRange(96, 192));
        } else {
          expect(atFinish, inExclusiveRange(192, 288));
        }
        expect(tail, inInclusiveRange(60, 180));
      },
    );
  }

  Future<void> emit(WidgetTester tester, String text) async {
    client.emit(text);
    await tester.pump(const Duration(milliseconds: 100));
    // Follow both content layout and any lazy-list scroll extent correction.
    await tester.pump();
    await tester.pump();
  }

  Future<void> insertDraft(WidgetTester tester) async {
    await tester.tap(send);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('插入消息'), findsOneWidget);
    expect(find.text('排队消息'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agent-send-insert')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  Future<ScrollPosition> startLongReply(WidgetTester tester) async {
    await pumpAgent(tester);
    await tester.enterText(input, '列出漫画');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    await emit(
      tester,
      List.generate(60, (i) => '第 $i 行 **漫画介绍**。').join('\n\n'),
    );
    final position = tester
        .widget<CustomScrollView>(messages)
        .controller!
        .position;
    expect(position.maxScrollExtent, greaterThan(1000));
    expect(position.extentAfter, lessThan(1));
    return position;
  }

  Future<TestGesture> startDrag(WidgetTester tester, double delta) async {
    final rect = tester.getRect(messages);
    // Exercise the outer list here; Markdown glyph gestures have their own test.
    final gesture = await tester.startGesture(
      Offset(rect.left + 4, rect.center.dy),
    );
    await gesture.moveBy(Offset(0, delta));
    await tester.pump();
    return gesture;
  }

  Future<void> endDrag(WidgetTester tester, TestGesture gesture) async {
    // Release without a fling, so the final direction and distance are explicit.
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pump();
    await tester.pump();
  }

  for (final glass in ['off', 'standard']) {
    testWidgets('the whole composer follows the five-tab dock ($glass)', (
      tester,
    ) async {
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetViewInsets);
      await pumpAgent(tester, glass: glass, withDock: true);
      final panel = find.byKey(const ValueKey('agent-composer-panel'));
      final dock = find.byType(FloatingNavigationBar);
      final attach = find.byKey(const ValueKey('agent-attach'));
      final status = find.byKey(const ValueKey('agent-context-status'));

      void checkAlignment() {
        final outer = tester.getRect(panel);
        final bar = tester.getRect(dock);
        expect(outer.left, closeTo(bar.left, .01));
        expect(outer.right, closeTo(bar.right, .01));
        expect(outer.bottom, lessThanOrEqualTo(bar.top));
        for (final control in [
          status,
          attach,
          input,
          controller.busy ? pause : send,
        ]) {
          expect(outer.contains(tester.getCenter(control)), isTrue);
        }
        expect(tester.takeException(), isNull);
      }

      for (final width in [393.0, 500.0, 320.0]) {
        tester.view.physicalSize = Size(width, 844);
        await tester.pumpAndSettle();
        checkAlignment();
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      checkAlignment();
      expect(tester.getBottomLeft(panel).dy, lessThanOrEqualTo(844 - 300));
      await tester.tap(attach);
      await tester.pumpAndSettle();
      await tester.tap(find.text('上传图片'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('agent-draft-attachments')),
        findsOneWidget,
      );
      checkAlignment();
      await tester.enterText(input, '发送一条消息');
      await tester.pump();
      await tester.tap(send);
      await tester.pump();
      expect(controller.busy, isTrue);
      expect(
        controller.messages.expand((message) => message.images).single.id,
        'draft',
      );
      checkAlignment();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      checkAlignment();
      await tester.tap(pause);
      await tester.pumpAndSettle();
      expect(controller.busy, isFalse);
      checkAlignment();
    });

    testWidgets(
      'phone floats over the list and follows without stealing a drag ($glass)',
      (tester) async {
        tester.view.viewPadding = const FakeViewPadding(bottom: 24);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetViewInsets);
        await pumpAgent(tester, glass: glass);
        await tester.enterText(input, '请展开说明');
        await tester.pump();
        await tester.tap(send);
        await tester.pump();
        final lines = List.generate(30, (i) => '第 $i 段的推荐漫画。').join('\n\n');
        await emit(tester, lines);
        Future<void> frames(int n) async {
          for (var i = 0; i < n; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        // Allow a paced first packet and the following scroll to settle.
        await frames(100);
        final position = tester
            .widget<CustomScrollView>(messages)
            .controller!
            .position;
        expect(position.extentAfter, lessThan(1));
        final viewport = tester.getRect(messages);
        final contextAction = find.byKey(const ValueKey('agent-jump-bottom'));
        final compress = find.byKey(const ValueKey('agent-compact'));
        expect(viewport.bottom, greaterThan(tester.getBottomLeft(input).dy));
        expect(tester.getSize(contextAction).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(compress).shortestSide, greaterThanOrEqualTo(44));
        final list = tester.widget<CustomScrollView>(messages);
        final clearance = (list.slivers.last as SliverPadding).padding
            .resolve(TextDirection.ltr)
            .bottom;
        expect(
          viewport.bottom - clearance,
          lessThanOrEqualTo(tester.getTopLeft(contextAction).dy),
        );
        final top = tester.getTopLeft(find.byType(AgentChatOverlay)).dy;
        final positions = <double>[];
        for (var packet = 0; packet < 3; packet++) {
          client.emit('\n\n$lines');
          for (var frame = 0; frame < 7; frame++) {
            await frames(1);
            positions.add(position.pixels);
          }
        }
        expect(positions.toSet().length, greaterThan(5));
        for (var i = 1; i < positions.length; i++) {
          expect(positions[i], greaterThanOrEqualTo(positions[i - 1]));
        }
        expect(position.extentAfter, greaterThan(1));
        final hold = await tester.startGesture(
          Offset(viewport.left + 4, viewport.center.dy),
        );
        await tester.pump();
        final held = position.pixels;
        client.emit('\n\n$lines');
        await frames(7);
        expect(position.pixels, closeTo(held, 1));
        await hold.moveBy(const Offset(0, 170));
        await tester.pump();
        await endDrag(tester, hold);
        final detached = position.pixels;
        await emit(tester, '\n\n$lines');
        await frames(32);
        expect(position.pixels, closeTo(detached, 1));
        await tester.tap(contextAction);
        await frames(3);
        expect(position.pixels, greaterThan(detached));
        expect(position.extentAfter, greaterThan(1));
        await frames(45);
        expect(position.extentAfter, lessThan(1));
        // Scrolling back to the end by hand also resumes following.
        await endDrag(tester, await startDrag(tester, 120));
        expect(position.extentAfter, greaterThan(24));
        await endDrag(tester, await startDrag(tester, -240));
        await frames(20);
        expect(position.extentAfter, lessThan(1));
        await emit(tester, '\n\n继续阅读。' * 8);
        await frames(45);
        expect(position.extentAfter, lessThan(1));
        // Padding moves the last message above the keyboard without shrinking
        // the viewport or moving the toolbar. The pane retains live hit targets.
        tester.view.viewInsets = const FakeViewPadding(bottom: 270);
        await frames(40);
        expect(tester.getRect(messages), viewport);
        expect(tester.getTopLeft(find.byType(AgentChatOverlay)).dy, top);
        expect(tester.getBottomLeft(input).dy, lessThanOrEqualTo(844 - 270));
        expect(input.hitTestable(), findsOneWidget);
        expect(position.extentAfter, lessThan(1));
        await tester.enterText(input, '多行草稿\n第二行');
        await frames(20);
        expect(input.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets(
    'phone reduced motion settles a burst without intermediate offsets',
    (tester) async {
      await pumpAgent(tester, glass: 'standard', reduceMotion: true);
      await tester.enterText(input, '减少动态效果');
      await tester.pump();
      await tester.tap(send);
      await tester.pump();
      await emit(tester, '追加一行。\n\n' * 50);
      final position = tester
          .widget<CustomScrollView>(messages)
          .controller!
          .position;
      expect(position.maxScrollExtent, greaterThan(1000));
      expect(position.extentAfter, lessThan(1));
      expect(position.isScrollingNotifier.value, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'keyboard only moves the composer and keeps messages and tabs fixed',
    (tester) async {
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewInsets);
      await pumpAgent(tester, withNavigation: true);
      await tester.enterText(input, '键盘布局');
      await tester.pump();
      await tester.tap(send);
      await tester.pump();
      await emit(tester, List.generate(60, (i) => '消息第 $i 行').join('\n\n'));
      await tester.pumpAndSettle();
      final messageRect = tester.getRect(messages);
      final position = tester
          .widget<CustomScrollView>(messages)
          .controller!
          .position;
      final scrollOffset = position.pixels;
      final tabs = find.byKey(const ValueKey('navi-bottom-bar'));
      final tabRect = tester.getRect(tabs);
      final tabElement = tester.element(tabs);
      final contextBar = find.byKey(const ValueKey('agent-context-status'));
      final contextGap =
          tester.getTopLeft(input).dy - tester.getTopLeft(contextBar).dy;
      for (final keyboardHeight in [0.0, 300.0, 370.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: keyboardHeight);
        tester.view.padding = FakeViewPadding(
          top: 24,
          bottom: keyboardHeight == 0 ? 24 : 0,
        );
        await tester.pump();
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getRect(messages), messageRect);
          expect(position.pixels, scrollOffset);
          expect(tester.getRect(tabs), tabRect);
          expect(tester.element(tabs), same(tabElement));
          expect(
            tester.getTopLeft(input).dy - tester.getTopLeft(contextBar).dy,
            closeTo(contextGap, .01),
          );
        }
        final bottomBar = keyboardHeight == 0 ? 58 + 24 : 0;
        expect(
          tester.getBottomLeft(input).dy,
          closeTo(900 - keyboardHeight - bottomBar - 12, 1),
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('one running action switches between insert and pause', (
    tester,
  ) async {
    await pumpAgent(tester);
    await tester.enterText(input, '开始任务');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    expect(controller.busy, isTrue);
    expect(pause, findsOneWidget);
    expect(send, findsNothing);

    await tester.enterText(input, '补充要求');
    await tester.pump();
    expect(send, findsOneWidget);
    expect(pause, findsNothing);
    expect(find.byTooltip('选择发送方式'), findsOneWidget);
    await tester.enterText(input, ' \n ');
    await tester.pump();
    expect(pause, findsOneWidget);
    expect(send, findsNothing);

    // Text-controller updates (including restoring drafts) also switch actions.
    tester.widget<TextField>(input).controller!.text = '改为只整理收藏';
    await tester.pump();
    await insertDraft(tester);
    expect(controller.messages.last.text, '改为只整理收藏');
    expect(controller.messages.last.state, 'queued');
    expect(pause, findsOneWidget);
    expect(send, findsNothing);

    // An image-only follow-up remains sendable with the same single action.
    await tester.tap(find.byKey(const ValueKey('agent-attach')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('agent-upload-images')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump();
    expect(send, findsOneWidget);
    expect(pause, findsNothing);
    await insertDraft(tester);
    expect(controller.messages.last.images.single.id, 'draft');
    expect(pause, findsOneWidget);
    expect(send, findsNothing);
    await tester.tap(pause);
    await tester.pumpAndSettle();
    expect(controller.busy, isFalse);
    expect(pause, findsNothing);
    expect(send, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stream yields to drags and resumes only at the end', (
    tester,
  ) async {
    final position = await startLongReply(tester);

    // A notification may already have queued a follow before the finger moves.
    controller.renameConversation(controller.conversation, '改名触发会话刷新');
    final away = await startDrag(tester, 65);
    expect(position.extentAfter, inExclusiveRange(0, 160));
    final draggedOffset = position.pixels;
    await emit(tester, '\n\n拖动期间的新内容。');
    expect(position.pixels, closeTo(draggedOffset, 1));
    await endDrag(tester, away);
    await emit(tester, '\n\n离开底部后继续输出。');
    expect(position.pixels, closeTo(draggedOffset, 1));

    final toward = await startDrag(tester, -70);
    final heldOffset = position.pixels;
    expect(position.extentAfter, lessThan(160));
    await emit(tester, '\n\n上滑期间也不抢占位置。');
    expect(position.pixels, closeTo(heldOffset, 1));
    await toward.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(position.extentAfter, lessThan(160));
    await endDrag(tester, toward);
    expect(position.extentAfter, lessThan(1));
    await emit(tester, '\n\n恢复自动跟随。');
    expect(position.extentAfter, lessThan(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'scrolling toward newer content far from the end stays detached',
    (tester) async {
      final position = await startLongReply(tester);
      await endDrag(tester, await startDrag(tester, 450));
      expect(position.extentAfter, greaterThan(300));
      await endDrag(tester, await startDrag(tester, -70));
      expect(position.extentAfter, greaterThan(160));
      final offset = position.pixels;
      await emit(tester, '\n\n仍在浏览历史时新增的内容。');
      expect(position.pixels, closeTo(offset, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('streamed text rebuilds only the running turn', (tester) async {
    await pumpAgent(tester);
    await tester.enterText(input, '开始');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    var pageNotifications = 0;
    void count() => pageNotifications++;
    controller.addListener(count);
    final revision = controller.streamRevision.value;
    for (var i = 0; i < 5; i++) {
      await emit(tester, '第 $i 段。');
    }
    controller.removeListener(count);
    expect(pageNotifications, 0);
    expect(controller.streamRevision.value, greaterThan(revision));
    expect(find.textContaining('第 4 段。', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dragging on a user message bubble scrolls the conversation', (
    tester,
  ) async {
    await pumpAgent(tester);
    final request = [
      '请帮我整理这些漫画',
      for (var i = 0; i < 16; i++) '第 $i 本：需要加入收藏并展示',
    ].join('\n');
    await tester.enterText(input, request);
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    await emit(
      tester,
      List.generate(60, (i) => '第 $i 行 **漫画介绍**。').join('\n\n'),
    );
    final position = tester
        .widget<CustomScrollView>(messages)
        .controller!
        .position;
    position.jumpTo(0);
    await tester.pump();
    // Accept either renderer so the gesture always starts on a glyph.
    final editable = find.descendant(
      of: messages,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is EditableText &&
            widget.controller.text.startsWith('请帮我整理'),
      ),
    );
    final paragraph = find.descendant(
      of: messages,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is RichText && widget.text.toPlainText().startsWith('请帮我整理'),
      ),
    );
    Offset glyph(int offset) {
      if (editable.evaluate().isNotEmpty) {
        final render = tester.state<EditableTextState>(editable).renderEditable;
        return render.localToGlobal(
          render.getLocalRectForCaret(TextPosition(offset: offset)).center,
        );
      }
      final render = tester.renderObject<RenderParagraph>(paragraph);
      return render.localToGlobal(
        render
            .getBoxesForSelection(
              TextSelection(baseOffset: offset, extentOffset: offset + 1),
            )
            .first
            .toRect()
            .center,
      );
    }

    for (final origin in [glyph(2), glyph(request.indexOf('第 8 本') + 2)]) {
      position.jumpTo(0);
      await tester.pump();
      await tester.dragFrom(
        origin,
        const Offset(0, -200),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(120));
    }
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the context status jumps to the newest message', (tester) async {
    final position = await startLongReply(tester);
    final icon = find.byKey(const ValueKey('agent-jump-bottom-icon'));
    expect(icon, findsNothing);
    await tester.dragFrom(
      tester.getRect(messages).centerLeft + const Offset(4, 0),
      const Offset(0, 600),
    );
    await tester.pumpAndSettle();
    expect(position.extentAfter, greaterThan(200));
    expect(icon, findsOneWidget);
    // Output that arrives while reading history does not move the list.
    await emit(tester, '\n\n新的一段');
    expect(position.extentAfter, greaterThan(200));

    await tester.tap(find.byKey(const ValueKey('agent-jump-bottom')));
    await tester.pumpAndSettle();
    expect(position.extentAfter, lessThan(1));
    expect(icon, findsNothing);
    // Following resumes after the jump.
    await emit(tester, List.filled(20, '\n\n继续输出').join());
    expect(position.extentAfter, lessThan(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('holding rendered text at the bottom prevents streaming jumps', (
    tester,
  ) async {
    final position = await startLongReply(tester);
    final rect = tester.getRect(messages);
    Offset? holdOrigin;
    final text = find.descendant(of: messages, matching: find.byType(RichText));
    for (final element in text.evaluate()) {
      final render = element.renderObject;
      if (render is! RenderParagraph) continue;
      final boxes = render.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      if (boxes.isEmpty) continue;
      final point = render.localToGlobal(boxes.first.toRect().center);
      if (rect.deflate(8).contains(point)) {
        holdOrigin = point;
        break;
      }
    }
    expect(holdOrigin, isNotNull);
    final hold = await tester.startGesture(holdOrigin!);
    await tester.pump();
    expect(position.isScrollingNotifier.value, isFalse);
    final offset = position.pixels;
    await emit(tester, '\n\n按住列表时到达的新内容。');
    expect(position.pixels, closeTo(offset, 1));
    await hold.up();
    await tester.pump();
    await tester.pump();
    expect(position.extentAfter, lessThan(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stopping just short of the end does not pull to the bottom', (
    tester,
  ) async {
    final position = await startLongReply(tester);
    await endDrag(tester, await startDrag(tester, 150));
    await endDrag(tester, await startDrag(tester, -100));
    expect(position.extentAfter, inExclusiveRange(24, 160));
    final offset = position.pixels;
    await emit(tester, '\n\n接近底部时新增的内容。');
    expect(position.pixels, closeTo(offset, 1));

    // The context row brings following back.
    await tester.tap(find.byKey(const ValueKey('agent-jump-bottom-icon')));
    await tester.pumpAndSettle();
    await emit(tester, '\n\n恢复跟随后的内容。');
    expect(position.extentAfter, lessThan(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('streaming waits for a user fling to finish before following', (
    tester,
  ) async {
    final position = await startLongReply(tester);
    await endDrag(tester, await startDrag(tester, 350));
    final rect = tester.getRect(messages);
    await tester.flingFrom(
      Offset(rect.left + 4, rect.center.dy),
      const Offset(0, -300),
      1000,
    );
    for (var frame = 0; frame < 30 && position.extentAfter > 150; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(position.extentAfter, inExclusiveRange(0, 160));
    expect(position.isScrollingNotifier.value, isTrue);
    client.emit('\n\n惯性滚动期间到达的新内容。');
    controller.renameConversation(controller.conversation, '改名触发会话刷新');
    await tester.pump(const Duration(milliseconds: 16));
    expect(position.isScrollingNotifier.value, isTrue);
    expect(position.extentAfter, greaterThan(1));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(position.extentAfter, lessThan(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
