import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:prism_ui/navigation_dock.dart' as prism;
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/github.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/navigation_bar.dart';
import 'package:venera_next/features/agent/agent_integration.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_session.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'package:venera_next/foundation/app.dart';

class _LayoutProbe extends SingleChildRenderObjectWidget {
  const _LayoutProbe({required super.child});
  @override
  _Probe createRenderObject(BuildContext context) => _Probe();
}

class _Probe extends RenderProxyBox {
  int? first;
  @override
  void performLayout() {
    final watch = Stopwatch()..start();
    super.performLayout();
    first ??= watch.elapsedMicroseconds;
  }
}

String _ms(int us) => (us / 1000).toStringAsFixed(2);
String _measure(void Function() work) {
  final samples = <int>[];
  for (var i = 0; i < 5; i++) {
    final watch = Stopwatch()..start();
    work();
    samples.add(watch.elapsedMicroseconds);
  }
  final first = samples.first;
  samples.sort();
  return '${_ms(first)}/${_ms(samples[2])}';
}

void main() {
  testWidgets('Agent tab entry with empty and long history', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('agent-entry-'),
    ))!;
    App.dataPath = root.path;
    App.cachePath = root.path;
    final controller = (await tester.runAsync(AgentSession.open))!;
    addTearDown(() async {
      await AgentSession.closeAndWait();
      await root.delete(recursive: true);
    });
    for (final pairs in [0, 8, 80]) {
      final store = controller.store;
      final id = controller.conversation.id;
      final code = 'int sum(int a, int b) { return a + b; }\n' * 256;
      final reply =
          '**示例** [link](https://example.invalid) and `inline` code.\n\n' * 3;
      for (var i = 0; i < pairs * 2; i++) {
        final text = i.isEven
            ? 'Question $i'
            : i == pairs * 2 - 1 && pairs == 80
            ? '```cpp\n$code```\n\nLatest reply'
            : i == pairs * 2 - 1
            ? 'Latest reply'
            : reply;
        store.saveMessage(
          AgentMessage(
            id: '$id-$i',
            conversationId: id,
            role: i.isEven ? 'user' : 'assistant',
            state: 'done',
            createdAt: i,
            parts: [
              {'type': 'text', 'text': text},
            ],
          ),
        );
      }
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
                  ? const SizedBox.expand()
                  : const _LayoutProbe(
                      child: AgentPage(key: PageStorageKey('agent')),
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var pass = 0; pass < 4; pass++) {
        final dock = find.byType(prism.NavigationDock);
        final touch = await tester.startGesture(
          tester.getCenter(
            find.descendant(of: dock, matching: find.text('Agent')),
          ),
        );
        final clock = Stopwatch()..start();
        await touch.up();
        await tester.pump();
        final feedback = clock.elapsedMicroseconds;
        expect(
          tester
              .widget<prism.NavigationDock>(find.byType(prism.NavigationDock))
              .selectedIndex,
          1,
        );
        final marker = find.text(
          pairs == 0 ? '先连接一个模型' : 'Latest reply',
          findRichText: true,
        );
        var visible = false;
        var progress = 0;
        var worst = 0;
        var applied = 0;
        var streak = 0;
        var consecutive = 0;
        for (var frame = 0; frame < 200; frame++) {
          if (frame > 0) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 2)),
            );
          }
          final timer = Stopwatch()..start();
          await tester.pump(const Duration(milliseconds: 16));
          final cost = timer.elapsedMicroseconds;
          if (cost > worst) worst = cost;
          if (find
              .byKey(const ValueKey('agent-entry-progress'))
              .hitTestable()
              .evaluate()
              .isNotEmpty) {
            progress++;
            if (++streak > consecutive) consecutive = streak;
          } else {
            streak = 0;
          }
          if (marker.evaluate().isEmpty) continue;
          final rect = tester.getRect(marker);
          final viewport = pairs == 0
              ? const Rect.fromLTWH(0, 0, 390, 844)
              : tester.getRect(find.byKey(const ValueKey('agent-messages')));
          if (rect.overlaps(viewport) && rect.top < 658) {
            visible = true;
            applied = cost;
            break;
          }
        }
        expect(visible, isTrue);
        final elapsed = clock.elapsedMicroseconds;
        if (pairs > 0) expect(consecutive, greaterThanOrEqualTo(5));
        final first = tester
            .renderObject<_Probe>(find.byType(_LayoutProbe))
            .first!;
        print(
          'entry pairs=$pairs pass=$pass feedback_ms=${_ms(feedback)} '
          'layout_ms=${_ms(first)} visible_ms=${_ms(elapsed)} apply_frame_ms=${_ms(applied)} max_ms=${_ms(worst)} progress=$progress streak=$consecutive',
        );
        // Other rows in the cache region may still be awaiting real ports.
        for (
          var step = 0;
          step < 200 && tester.binding.hasScheduledFrame;
          step++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        key.currentState!.updatePage(0);
        await tester.pumpAndSettle();
      }
      if (pairs > 0) {
        _components(store, id, code);
        final watch = Stopwatch()..start();
        await tester.runAsync(() => store.openingHistory(id));
        print(
          'history pairs=$pairs worker_ms=${_ms(watch.elapsedMicroseconds)}',
        );
      }
      final rapid = Stopwatch()..start();
      for (final i in [1, 0, 1, 0]) {
        key.currentState!.updatePage(i);
        await tester.pump(const Duration(milliseconds: 22));
      }
      await tester.pumpAndSettle();
      print('rapid pairs=$pairs elapsed_ms=${_ms(rapid.elapsedMicroseconds)}');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}

// Independent micro-replays of the original pipeline. These are not additive
// with the entry samples, which use an already-open session on both versions.
void _components(AgentStore store, String id, String code) {
  final read = _measure(() => store.messages(id));
  final replies = store
      .messages(id)
      .where((m) => m.role == 'assistant')
      .map((m) => m.text)
      .toList();
  final parse = _measure(() {
    for (final text in replies) {
      md.Document(
        extensionSet: md.ExtensionSet.gitHubFlavored,
        encodeHtml: false,
      ).parseLines(const LineSplitter().convert(text));
    }
  });
  final highlighter = Highlight()..registerLanguages(builtinAllLanguages);
  final syntax = _measure(() {
    var start = 0;
    while (start < code.length) {
      final newline = code.indexOf('\n', (start + 768).clamp(0, code.length));
      final end = newline == -1 ? code.length : newline;
      highlighter
          .highlight(code: code.substring(start, end), language: 'cpp')
          .render(TextSpanRenderer(null, githubTheme));
      start = end + 1;
    }
  });
  print('components_ms first/median read=$read parse=$parse highlight=$syntax');
}
