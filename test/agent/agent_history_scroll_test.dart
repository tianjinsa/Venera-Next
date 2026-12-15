import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_integration.dart';
import 'package:venera_next/features/agent/agent_markdown.dart';
import 'package:venera_next/features/agent/agent_message_view.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_session.dart';

import 'agent_test_support.dart';

void main() {
  testWidgets(
    'dragging across both history slivers keeps visible text anchored',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final root = Directory.systemTemp.createTempSync('agent-scroll-');
      configureAgentTestPaths(root.path);
      addTearDown(() async {
        await AgentSession.reset();
        root.deleteSync(recursive: true);
      });
      final controller = (await tester.runAsync(AgentSession.open))!;
      const model = AgentModel(
        id: 'history',
        name: 'History',
        baseUrl: 'https://example.invalid/v1',
        model: 'test',
      );
      await tester.runAsync(
        () => controller.store.saveSettings(
          const AgentSettings(models: [model]),
          {},
        ),
      );
      final id = controller.conversation.id;
      final parser = AgentMarkdownParser();
      final cache = AgentMarkdownCache.of(controller);

      // Use the real frame-batched delivery path. A synchronous parser would
      // hide the placeholder and the height changes on recycled rows.
      void append(int start, int end) {
        for (var i = start; i < end; i++) {
          final text = i.isEven
              ? 'question-$i'
              : i % 16 == 7 || i == 47
              ? List.generate(
                  5,
                  (part) =>
                      'part-$i-$part\n\n~~~dart\nfinal line = "${'x' * 1510}";\n~~~',
                ).join('\n\n')
              : 'reply-$i **${'variable length ' * (i % 4 + 1)}**';
          final message = AgentMessage(
            id: 'row-$i',
            conversationId: id,
            role: i.isEven ? 'user' : 'assistant',
            createdAt: i,
            parts: [
              {'type': 'text', 'text': text},
            ],
          );
          controller.store.saveMessage(message);
          if (i.isOdd) {
            cache.store((id, message.id, 0), text, parser.parse(text));
          }
        }
        controller.reload();
      }

      append(0, 48);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          // Measure message layout independently of Android's stretch effect.
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            overscroll: false,
          ),
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: const AgentPage(),
        ),
      );
      await tester.pumpAndSettle();
      // Older messages grow up from the original tail. Appends grow down.
      append(48, 64);
      await tester.pumpAndSettle();
      final list = find.byKey(const ValueKey('agent-messages'));
      final position = tester.widget<ScrollView>(list).controller!.position;
      final view = tester.getRect(list);
      final more = find.text('加载更早的消息').hitTestable();
      expect(position.extentAfter, lessThan(1));
      expect(
        find.byKey(const ValueKey('row-63')).hitTestable(),
        findsOneWidget,
      );

      final text = find.byWidgetPredicate(
        (widget) => widget is AgentUserMessageView || widget is MarkdownBody,
      );
      Map<String, Rect> visible() {
        final found = <String, Rect>{};
        for (final element in text.evaluate()) {
          final box = element.renderObject! as RenderBox;
          final rect = box.localToGlobal(Offset.zero) & box.size;
          if (!rect.overlaps(view)) continue;
          final widget = element.widget;
          final label = widget is AgentUserMessageView
              ? widget.message.id
              : (widget as MarkdownBody).data.split('\n').first;
          found[label] = rect;
        }
        return found;
      }

      final seen = <String>{};
      Future<void> frame([Future<void> Function()? action]) async {
        final before = visible();
        final start = position.pixels;
        await action?.call();
        // A layout correction can change pixels. Only the motion applied by
        // the gesture before layout should move the text on screen.
        final movement = Offset(0, start - position.pixels);
        await tester.pump(const Duration(milliseconds: 16));
        final after = visible();
        seen.addAll(after.keys);
        for (final item in before.entries) {
          final expected = item.value.shift(movement);
          if (expected.overlaps(view)) {
            expect(
              after[item.key]?.top,
              closeTo(expected.top, .1),
              reason: item.key,
            );
          }
        }
      }

      var batches = 0;
      for (final direction in [1.0, -1.0]) {
        seen.clear();
        final older = direction > 0;
        for (var swipe = 0; swipe < 80; swipe++) {
          final gesture = await tester.startGesture(
            Offset(view.left + 8, older ? view.top + 80 : view.bottom - 160),
          );
          for (final dy in [30, 90, 140, 180, 105]) {
            await frame(() async {
              final available = older
                  ? position.extentBefore
                  : position.extentAfter;
              final initial = position.pixels;
              await gesture.moveBy(Offset(0, direction * dy));
              if (dy > 30 && available > dy) {
                expect(initial - position.pixels, closeTo(direction * dy, .1));
              }
            });
          }
          await frame(gesture.up);
          for (var i = 0; i < 3; i++) {
            await frame();
          }
          if (older &&
              position.extentBefore < 1 &&
              more.evaluate().isNotEmpty) {
            await frame(() => tester.tap(more));
            batches++;
            continue;
          }
          if ((older ? position.extentBefore : position.extentAfter) < 1) break;
        }
        expect(
          seen,
          containsAll(['part-7-0', 'part-7-4', 'part-55-0', 'part-55-4']),
        );
        expect(
          older ? position.extentBefore : position.extentAfter,
          lessThan(1),
        );
        expect(
          find.byKey(ValueKey(older ? 'row-0' : 'row-63')).hitTestable(),
          findsOneWidget,
        );
      }
      expect(batches, 2);
      // After both lists have recycled their children, an explicit jump must
      // still settle on the newest turn and follow the next append.
      await tester.flingFrom(
        Offset(view.left + 8, view.top + 80),
        const Offset(0, 300),
        5000,
      );
      await tester.pumpAndSettle();
      expect(position.extentAfter, greaterThan(view.height));
      await tester.tap(find.byKey(const ValueKey('agent-jump-bottom')));
      await tester.pumpAndSettle();
      expect(position.extentAfter, lessThan(1));
      append(64, 66);
      await tester.pumpAndSettle();
      expect(position.extentAfter, lessThan(1));
      expect(
        find.byKey(const ValueKey('row-65')).hitTestable(),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
