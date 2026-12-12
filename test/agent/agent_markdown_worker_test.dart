import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/navigation_bar.dart';
import 'package:venera_next/features/agent/agent_integration.dart';
import 'package:venera_next/features/agent/agent_markdown.dart';
import 'package:venera_next/features/agent/agent_message_view.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_session.dart';
import 'package:venera_next/features/agent/agent_stream_tail.dart';

import 'agent_test_support.dart';

Future<void> _until(WidgetTester tester, bool Function() done) async {
  final clock = Stopwatch()..start();
  while (!done()) {
    if (clock.elapsed > const Duration(seconds: 10)) fail('No worker result');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Widget _body(AgentMessage message) => MaterialApp(
  builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
  home: Scaffold(
    body: SingleChildScrollView(
      child: AgentMessageParts(
        key: ValueKey(message.id),
        message: message,
        busy: message.state == 'running',
        indices: const [0],
        canRetry: (_) => false,
        onRetry: (_) {},
        onShowcase: (_) {},
        hasUndo: (_) => false,
        onUndo: (_) {},
      ),
    ),
  ),
);

class _DelayedMarkdown extends AgentMarkdownQueue {
  _DelayedMarkdown(super.cache) : super(frameBatched: true);

  final pending = <Object, void Function()>{};

  @override
  AgentDocument? request(
    Object owner,
    AgentPartKey key,
    String text,
    void Function(AgentDocument) ready, {
    required bool live,
  }) {
    pending[owner] = () => ready(AgentMarkdownParser().parse(text));
    return null;
  }

  @override
  void cancel(Object owner) {
    pending.remove(owner);
    super.cancel(owner);
  }
}

void main() {
  testWidgets(
    'tab retains one loading surface until short history is in its final position',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 740);
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('agent-entry-');
      configureAgentTestPaths(root.path);
      addTearDown(() async {
        AgentMarkdownQueue.factoryForTesting = null;
        await AgentSession.reset();
        root.deleteSync(recursive: true);
      });
      late _DelayedMarkdown queue;
      AgentMarkdownQueue.factoryForTesting = (cache) =>
          queue = _DelayedMarkdown(cache);
      final controller = (await tester.runAsync(AgentSession.open))!;
      for (var i = 0; i < 4; i++) {
        controller.store.saveMessage(
          AgentMessage(
            id: 'message-$i',
            createdAt: i,
            conversationId: controller.conversation.id,
            role: i.isEven ? 'user' : 'assistant',
            parts: [
              {
                'type': 'text',
                'text': i == 3 ? '${'paragraph\n\n' * 55}**ready**' : 'row $i',
              },
            ],
          ),
        );
      }
      controller.reload();
      Widget page(bool entering) => MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
        home: MobileTabTransition(entering: entering, child: const AgentPage()),
      );
      await tester.pumpWidget(page(true));
      final loading = find
          .byKey(const ValueKey('agent-entry-progress'))
          .hitTestable();
      final rect = tester.getRect(loading);
      final list = find.byKey(const ValueKey('agent-messages'));
      final tail = find.text('ready', findRichText: true);
      await tester.pumpWidget(page(false));
      for (var i = 0; i < 16; i++) {
        expect(tester.getRect(loading), rect, reason: 'frame $i');
        expect(list, findsNothing);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(queue.pending, isNotEmpty);
      for (final release in queue.pending.values.toList()) {
        release();
      }
      Rect? first;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (loading.evaluate().isNotEmpty) {
          expect(first, isNull);
          expect(list, findsNothing);
          continue;
        }
        final position = tester.widget<ScrollView>(list).controller!.position;
        expect(position.extentAfter, lessThan(1));
        expect(position.isScrollingNotifier.value, isFalse);
        expect(tail, findsOneWidget);
        first ??= tester.getRect(tail);
        expect(tester.getRect(tail), first, reason: 'frame $i');
        expect(tester.getRect(list).overlaps(first), isTrue);
      }
      expect(first, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('cached history results apply in bounded cancellable frames', (
    tester,
  ) async {
    final cache = AgentMarkdownCache();
    final queue = AgentMarkdownQueue(cache, frameBatched: true);
    final applied = <int>[];
    final owners = List.generate(7, (_) => Object());
    for (var i = 0; i < owners.length; i++) {
      final key = ('a', '$i', 0);
      cache.store(key, 'text', const []);
      expect(
        queue.request(
          owners[i],
          key,
          'text',
          (_) => applied.add(i),
          live: false,
        ),
        isNull,
      );
    }
    queue.cancel(owners[2]);
    expect(applied, isEmpty);
    await tester.pump();
    expect(applied, [0, 1]);
    await tester.pump();
    expect(applied, [0, 1, 3, 4]);
    queue.dispose();
    await tester.pump();
    expect(applied, [0, 1, 3, 4]);
  });

  test(
    'worker coalesces pending and in-flight revisions, isolates cache keys',
    () async {
      const key = ('a', 'id', 0);
      final cache = AgentMarkdownCache();
      final queue = AgentMarkdownQueue(cache);
      addTearDown(queue.dispose);
      final owner = Object();
      final first = Completer<AgentDocument>();
      expect(
        queue.request(owner, key, '**A**', first.complete, live: false),
        isNull,
      );
      final tree = await first.future;
      expect(cache.lookup(key, '**A**'), same(tree));
      expect(cache.lookup(key, '**B**'), isNull);
      expect(cache.lookup(('b', 'id', 0), '**A**'), isNull);
      expect(cache.lookup(('a', 'id', 1), '**A**'), isNull);
      final published = <String>[];
      final finish = Completer<void>();
      for (var i = 0; i <= 150; i++) {
        queue.request(owner, key, 'version $i', (result) {
          published.add(result.single.source);
          if (i == 150) finish.complete();
        }, live: true);
      }
      final other = Object();
      queue.request(
        other,
        ('b', 'id', 0),
        'cancelled',
        (_) => fail('cancelled'),
        live: false,
      );
      queue.cancel(other);
      await finish.future;
      expect(published, ['version 150']);
      expect(cache.lookup(key, '**A**'), isNull);
      expect(cache.lookup(key, 'version 150'), isNotNull);
      expect(cache.lookup(('b', 'id', 0), 'cancelled'), isNull);
      for (var i = 0; i < 100; i++) {
        cache.store(('a', '$i', 0), 'item', tree);
      }
      expect(cache.lookup(key, 'version 150'), isNull);
      expect(cache.lookup(('a', '99', 0), 'item'), same(tree));
    },
  );

  testWidgets('a long history reply mounts its final chunks first', (
    tester,
  ) async {
    final text = List.generate(
      8,
      (i) => 'part-$i ${'word ' * 310}',
    ).join('\n\n');
    final message = AgentMessage(
      id: 'history',
      conversationId: 'c',
      role: 'assistant',
      createdAt: 1,
      parts: [
        {'type': 'text', 'text': text},
      ],
    );
    await tester.pumpWidget(_body(message));
    final bodies = find.bySubtype<MarkdownBody>();
    await _until(tester, () => bodies.evaluate().isNotEmpty);
    expect(bodies, findsNWidgets(2));
    expect(tester.widget<MarkdownBody>(bodies.last).data, contains('part-7'));
    for (final count in [4, 6, 8]) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(bodies, findsNWidgets(count));
    }
    expect(tester.widget<MarkdownBody>(bodies.first).data, contains('part-0'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'large code is highlighted, scrollable and copied in full before expansion',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(380, 740);
      addTearDown(tester.view.reset);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final code = List.generate(
        500,
        (i) => 'const int item$i = $i; // ${'wide' * 20}',
      ).join('\n');
      final msg = AgentMessage(
        id: 'fence',
        conversationId: 'a',
        role: 'assistant',
        createdAt: 0,
        parts: [
          {'type': 'text', 'text': '```cpp\n$code\n```'},
        ],
      );
      await tester.pumpWidget(_body(msg));
      final loading = find.byType(LinearProgressIndicator);
      expect(loading, findsOneWidget);
      final placeholder = tester.getRect(loading);
      await tester.pump(const Duration(milliseconds: 32));
      expect(tester.getRect(loading), placeholder);
      final expand = find.text('展开全部代码');
      await _until(tester, () => expand.evaluate().isNotEmpty);
      expect(loading, findsNothing);
      expect(find.textContaining('item0 =', findRichText: true), findsNothing);
      final tail = find.textContaining('item499 =', findRichText: true);
      expect(tail, findsOneWidget);
      final colors = <Color>{};
      tester.widget<RichText>(tail).text.visitChildren((span) {
        if (span.style?.color case final color?) colors.add(color);
        return true;
      });
      expect(colors.length, greaterThan(1));
      await tester.tap(find.byIcon(Icons.copy_outlined));
      expect(copied, code);
      final horizontal = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
      );
      expect(
        tester.getTopLeft(expand).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(horizontal).dy),
      );
      expect(
        find.textContaining('item495 =', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('item496 =', findRichText: true),
        findsOneWidget,
      );
      expect(tester.getSize(horizontal).height, lessThan(140));
      final position = tester.state<ScrollableState>(horizontal).position;
      await tester.dragFrom(
        tester.getTopLeft(horizontal) + const Offset(260, 60),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(50));
      await tester.tap(expand);
      await tester.pump();
      expect(
        find.textContaining('item0 =', findRichText: true),
        findsOneWidget,
      );
      expect(
        tester.state<ScrollableState>(horizontal).position,
        same(position),
      );
      expect(tail, findsOneWidget);
      final prior = position.pixels;
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: const SizedBox.shrink(),
        ),
      );
      await tester.pumpWidget(_body(msg));
      await _until(tester, () => tail.evaluate().isNotEmpty);
      expect(expand, findsNothing);
      expect(
        tester.state<ScrollableState>(horizontal).position.pixels,
        closeTo(prior, 1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'real streaming worker settles the final revision without replaying obsolete text',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final part = <String, dynamic>{'type': 'text', 'text': 'start'};
      final message = AgentMessage(
        id: 'stream',
        conversationId: 'c',
        role: 'assistant',
        createdAt: 0,
        state: 'running',
        parts: [part],
      );
      await tester.pumpWidget(_body(message));
      await _until(
        tester,
        () => find.byType(AgentStreamTail).evaluate().isNotEmpty,
      );
      for (var i = 0; i < 24; i++) {
        part['text'] += '\n\npacket $i ${'甲' * 128}';
        await tester.pumpWidget(
          _body(message),
          duration: const Duration(milliseconds: 16),
        );
      }
      part['display_text'] = '**replacement**';
      message.state = 'done';
      await tester.pumpWidget(_body(message));
      await _until(
        tester,
        () =>
            find.text('replacement', findRichText: true).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AgentStreamTail), findsNothing);
      expect(
        tester.widget<MarkdownBody>(find.bySubtype<MarkdownBody>()).data,
        '**replacement**',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'rapid tab and conversation changes cancel old work and reenter at the tail',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('agent-worker-');
      configureAgentTestPaths(root.path);
      addTearDown(() async {
        await AgentSession.reset();
        root.deleteSync(recursive: true);
      });
      final controller = (await tester.runAsync(AgentSession.open))!;
      final store = controller.store;
      final original = controller.conversation;
      final next = store.createConversation();
      void save(String id, String conversation, String text) =>
          store.saveMessage(
            AgentMessage(
              id: id,
              role: 'assistant',
              createdAt: 1,
              conversationId: conversation,
              parts: [
                {'type': 'text', 'text': text},
              ],
            ),
          );
      save(
        'old',
        original.id,
        '```cpp\n${'const int a = 1;\n' * 3000}```\n\nold reply',
      );
      save('new', next.id, '${'new content\n\n' * 35}**end of reply**');
      controller.reload();
      final key = GlobalKey<NaviPaneState>();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: Material(
            child: NaviPane(
              key: key,
              navigatorKey: GlobalKey<NavigatorState>(),
              observer: NaviObserver(),
              paneItems: [
                PaneItemEntry(
                  label: 'Home',
                  icon: Icons.home,
                  activeIcon: Icons.home,
                  mobileGlyph: MobileNavGlyphs.home,
                ),
                agentPaneItem,
              ],
              paneActions: const [],
              pageBuilder: (i) => i == 0
                  ? const Text('Welcome')
                  : const AgentPage(key: PageStorageKey('agent')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> switchTo(int i) async {
        key.currentState!.updatePage(i);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
      }

      key.currentState!.updatePage(1);
      await tester.pump();
      expect(key.currentState!.currentPage, 1);
      expect(find.byType(AgentPage), findsNothing);
      await tester.pump(const Duration(milliseconds: 32));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      final loading = find
          .byKey(const ValueKey('agent-entry-progress'))
          .hitTestable();
      CustomPainter painter() => tester
          .widget<CustomPaint>(
            find.descendant(of: loading, matching: find.byType(CustomPaint)),
          )
          .painter!;
      var prior = painter();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(loading, findsOneWidget);
        final current = painter();
        expect(current.shouldRepaint(prior), isTrue);
        prior = current;
      }
      await switchTo(0);
      await switchTo(1);
      expect(find.byType(AgentPage), findsOneWidget);
      await tester.runAsync(() => controller.selectConversation(next));
      await tester.pump();
      var discarded = false;
      final selections = <String>[];
      void record() => selections.add(controller.conversation.id);
      controller.addListener(record);
      unawaited(
        controller.selectConversation(original).then((_) => discarded = true),
      );
      await tester.pump();
      await controller.selectConversation(next);
      await _until(tester, () => discarded);
      controller.removeListener(record);
      expect(selections, isNot(contains(original.id)));
      expect(controller.conversation.id, next.id);
      await tester.pump();
      final latest = find.text('end of reply', findRichText: true);
      await _until(tester, () => latest.evaluate().isNotEmpty);
      final list = find.byKey(const ValueKey('agent-messages'));
      ScrollPosition position() =>
          tester.widget<ScrollView>(list).controller!.position;
      expect(position().extentAfter, lessThan(1));
      expect(
        position().maxScrollExtent - position().minScrollExtent,
        greaterThan(300),
      );
      expect(find.text('old reply', findRichText: true), findsNothing);
      await switchTo(0);
      await tester.pumpAndSettle();
      expect(find.byType(AgentPage), findsNothing);
      await switchTo(1);
      expect(
        find.byKey(const ValueKey('agent-entry-progress')),
        findsOneWidget,
      );
      await _until(tester, () => latest.evaluate().isNotEmpty);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(latest, findsOneWidget);
      final initial = tester.getRect(latest);
      for (var i = 0; i < 24; i++) {
        expect(tester.getRect(latest), initial, reason: 're-entry frame $i');
        expect(position().extentAfter, lessThan(1));
        expect(position().isScrollingNotifier.value, isFalse);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
}
