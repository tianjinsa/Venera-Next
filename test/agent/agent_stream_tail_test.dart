import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_message_view.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_stream_tail.dart';
import 'package:venera_next/features/agent/agent_store.dart';

import 'agent_test_support.dart'
    show agentGlyphInk, useFrameSynchronousMarkdown;

const _scene = ValueKey('reply-scene');

Widget _reply(
  AgentMessage message, {
  bool reduceMotion = false,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(360, 800),
      disableAnimations: reduceMotion,
    ),
    child: MobileUiTheme(
      glass: 'off',
      child: Scaffold(
        body: RepaintBoundary(
          key: _scene,
          child: ColoredBox(
            color: Colors.white,
            child: AgentMessageParts(
              message: message,
              indices: const [0],
              busy: message.state == 'running',
              canRetry: (_) => false,
              onRetry: (_) {},
              onShowcase: (_) {},
              hasUndo: (_) => false,
              onUndo: (_) {},
            ),
          ),
        ),
      ),
    ),
  ),
  theme: ThemeData(
    brightness: brightness,
    scaffoldBackgroundColor: Colors.white,
  ),
);

/// Use the darkest pixel in each actual glyph box, independent of the font.
Future<List<int>> _ink(WidgetTester tester, String text, {int? limit}) async {
  final scene = tester.renderObject<RenderRepaintBoundary>(find.byKey(_scene));
  final paragraph = tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == text,
    ),
  );
  return agentGlyphInk(tester, scene, paragraph, limit: limit);
}

void main() {
  setUp(useFrameSynchronousMarkdown);
  testWidgets(
    'timed large packets sustain the writing front until the next packet',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(800, 1600);
      addTearDown(tester.view.reset);
      final part = <String, dynamic>{'type': 'text', 'text': ''};
      final message = AgentMessage(
        id: 'timed',
        conversationId: 'c',
        role: 'assistant',
        createdAt: 0,
        parts: [part],
        state: 'running',
      );
      String visible() => tester
          .widgetList<MarkdownBody>(find.bySubtype<MarkdownBody>())
          .map((b) => b.data)
          .join();
      var maxPending = 0, firstInkMs = -1, idleMs = 0, tailMs = 0;
      final idleGaps = <int>[];
      for (var packet = 0; packet < 6; packet++) {
        part['text'] += '漫画书单' * 60;
        await tester.pumpWidget(_reply(message));
        maxPending = math.max(
          maxPending,
          (part['text'] as String).length - visible().length,
        );
        for (var f = 0; f < (packet == 5 ? 6 : 60); f++) {
          if (!tester.hasRunningAnimations && visible() == part['text']) {
            idleMs += 16;
          }
          await tester.pump(const Duration(milliseconds: 16));
          if (packet == 0 &&
              firstInkMs < 0 &&
              (await _ink(tester, visible(), limit: 1)).first < 220) {
            firstInkMs = (f + 1) * 16;
          }
        }
        if (packet < 5) {
          idleGaps.add(idleMs);
          idleMs = 0;
        }
      }
      message.state = 'done';
      await tester.pumpWidget(_reply(message));
      while (tester.hasRunningAnimations && tailMs < 512) {
        await tester.pump(const Duration(milliseconds: 16));
        tailMs += 16;
      }
      expect(visible(), part['text']);
      debugPrint(
        'CADENCE first=$firstInkMs idle=$idleGaps peak=$maxPending finish=$tailMs',
      );
      expect(firstInkMs, inInclusiveRange(0, 32));
      expect(idleGaps.skip(1), everyElement(lessThanOrEqualTo(96)));
      expect(maxPending, lessThanOrEqualTo(2048));
      expect(tailMs, inInclusiveRange(64, 160));
    },
  );

  testWidgets('a long upstream pause does not prolong the next packet', (
    tester,
  ) async {
    final part = <String, dynamic>{'type': 'text', 'text': '开始'};
    final message = AgentMessage(
      id: 'pause',
      conversationId: 'c',
      role: 'assistant',
      createdAt: 0,
      parts: [part],
      state: 'running',
    );
    await tester.pumpWidget(_reply(message));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    part['text'] += '甲乙丙丁' * 24;
    await tester.pumpWidget(_reply(message));
    String visible() =>
        tester.widget<MarkdownBody>(find.bySubtype<MarkdownBody>()).data;
    expect(visible().length, inExclusiveRange(2, 98));
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(visible(), part['text']);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
    'rapid packets fade only new glyphs and final display replacement never replays',
    (tester) async {
      final part = <String, dynamic>{'type': 'text', 'text': '旧字'};
      final message = AgentMessage(
        id: 'stream',
        conversationId: 'test',
        role: 'assistant',
        createdAt: 0,
        parts: [part],
        state: 'running',
      );
      await tester.pumpWidget(_reply(message));
      await tester.pumpAndSettle();
      final old = await _ink(tester, '旧字');
      part['text'] = '旧字甲';
      await tester.pumpWidget(_reply(message));
      final first = await _ink(tester, '旧字甲');
      expect(first.take(2), old);
      expect(first.last, greaterThan(old.last + 25));
      await tester.pump(const Duration(milliseconds: 45));
      final partial = await _ink(tester, '旧字甲');
      expect(partial.last, lessThan(first.last));
      part['text'] = '旧字甲甲';
      await tester.pumpWidget(_reply(message));
      // The next packet waits for the previous sweep, including equal text.
      expect(await _ink(tester, '旧字甲'), partial);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      final second = await _ink(tester, '旧字甲甲');
      expect(second.take(2), old);
      expect(second[2], lessThanOrEqualTo(partial.last));
      expect(second.last, greaterThan(second[2] + 25));
      final markdown = tester.widget<MarkdownBody>(
        find.bySubtype<MarkdownBody>(),
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(
        tester.widget<MarkdownBody>(find.bySubtype<MarkdownBody>()),
        same(markdown),
      );
      final beforeRebuild = await _ink(tester, '旧字甲甲');
      await tester.pumpWidget(_reply(message));
      expect(await _ink(tester, '旧字甲甲'), beforeRebuild);
      part['text'] += '尚在等待的长包' * 32;
      await tester.pumpWidget(_reply(message));
      part['display_text'] =
          '最终版本\n\n```dart\nfinal n = 1;\n```\n\n[链接](https://example.invalid)';
      await tester.pumpWidget(_reply(message));
      expect(find.byType(AgentStreamTail), findsNothing);
      expect(await _ink(tester, '最终版本'), everyElement(equals(old.first)));
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.text('final n = 1;', findRichText: true), findsOneWidget);
      expect(find.text('链接', findRichText: true), findsOneWidget);
      message.state = 'done';
      await tester.pumpWidget(_reply(message));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_reply(message));
      expect(find.byType(AgentStreamTail), findsNothing);
    },
  );

  for (final prefix in ['', '${'a' * 79}\n' * 10]) {
    testWidgets(
      'an open code fence streams in place without replay, prefix=${prefix.length}',
      (tester) async {
        final part = <String, dynamic>{
          'type': 'text',
          'text': '示例\n\n```dart\n${prefix}x=1',
        };
        final msg = AgentMessage(
          id: 'code',
          conversationId: 'c',
          role: 'assistant',
          createdAt: 1,
          parts: [part],
          state: 'running',
        );
        await tester.pumpWidget(_reply(msg));
        await tester.pumpAndSettle();
        final completeCode = find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText() == prefix.trimRight(),
        );
        final laidOut = prefix.isEmpty
            ? null
            : tester.renderObject<RenderParagraph>(completeCode);
        final before = await _ink(tester, 'x=1');
        part['text'] += '1';
        await tester.pumpWidget(_reply(msg));
        final early = await _ink(tester, 'x=11');
        if (laidOut != null) {
          expect(
            tester.renderObject<RenderParagraph>(completeCode),
            same(laidOut),
          );
        }
        expect(early.take(3), before);
        await tester.pumpAndSettle();
        final settled = await _ink(tester, 'x=11');
        expect(early.last, greaterThan(settled.last + 25));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(_reply(msg));
        expect(await _ink(tester, 'x=11'), settled);
        part['text'] += '\n```';
        await tester.pumpWidget(_reply(msg));
        expect(await _ink(tester, 'x=11'), settled);
        msg.state = 'done';
        await tester.pumpWidget(_reply(msg));
        expect(await _ink(tester, 'x=11'), settled);
        await tester.pumpAndSettle();
        expect(find.byType(AgentStreamTail), findsNothing);
      },
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'highlighted fence survives completion and history ($brightness)',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(285, 650);
        addTearDown(tester.view.reset);
        String? copied;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final code = '  const int number = 42;\n\n  // ${'a' * 100}';
        final part = <String, dynamic>{'type': 'text', 'text': '```cpp\n$code'};
        final root = await tester.runAsync(
          () => Directory.systemTemp.createTemp('agent-fences-'),
        );
        addTearDown(() => root!.deleteSync(recursive: true));
        final store = (await tester.runAsync(
          () => AgentStore.open(root!.path),
        ))!;
        final conversation = store.createConversation();
        final message = AgentMessage(
          id: 'fenced',
          conversationId: conversation.id,
          role: 'assistant',
          createdAt: 1,
          parts: [part],
          state: 'running',
        );
        final rich = find.byWidgetPredicate(
          (widget) => widget is RichText && widget.text.toPlainText() == code,
        );
        RenderParagraph check() {
          expect(find.text('cpp'), findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(rich);
          expect(paragraph.text.style!.fontFamily, 'monospace');
          final colors = <Color>{};
          paragraph.text.visitChildren((span) {
            if (span.style?.color case final color?) colors.add(color);
            return true;
          });
          expect(colors.length, greaterThan(1));
          final theme = Theme.of(tester.element(rich));
          final decoration =
              tester
                      .widget<MarkdownBody>(find.bySubtype<MarkdownBody>())
                      .styleSheet!
                      .codeblockDecoration!
                  as BoxDecoration;
          expect(decoration.color, theme.colorScheme.surfaceContainerHigh);
          final horizontal = find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.right,
          );
          expect(
            find.ancestor(of: horizontal, matching: find.byType(Scrollbar)),
            findsNothing,
          );
          expect(
            find.ancestor(of: horizontal, matching: find.byType(RawScrollbar)),
            findsNothing,
          );
          expect(
            tester.state<ScrollableState>(horizontal).position.maxScrollExtent,
            greaterThan(100),
          );
          return paragraph;
        }

        await tester.pumpWidget(_reply(message, brightness: brightness));
        await tester.pumpAndSettle();
        final streaming = check();
        part['text'] += '\n```';
        message.state = 'done';
        await tester.pumpWidget(_reply(message, brightness: brightness));
        await tester.pumpAndSettle();
        expect(check(), same(streaming));
        store.saveMessage(message);
        store.close();

        await tester.pumpWidget(const SizedBox.shrink());
        final reopened = (await tester.runAsync(
          () => AgentStore.open(root!.path),
        ))!;
        final historical = reopened.messages(conversation.id).single;
        reopened.close();
        await tester.pumpWidget(_reply(historical, brightness: brightness));
        await tester.pumpAndSettle();
        check();
        await tester.tap(find.byIcon(Icons.copy_outlined));
        expect(copied, code);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('soft wrap continues the writing front on the next visual line', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(50, 480);
    addTearDown(tester.view.reset);
    final part = <String, dynamic>{'type': 'text', 'text': '旧'};
    final message = AgentMessage(
      id: 'wrap',
      conversationId: 'c',
      role: 'assistant',
      createdAt: 0,
      parts: [part],
      state: 'running',
    );
    await tester.pumpWidget(_reply(message));
    await tester.pumpAndSettle();
    final settled = (await _ink(tester, '旧')).single;
    const text = '旧甲乙丙丁';
    part['text'] = text;
    await tester.pumpWidget(_reply(message));
    final body = tester.widget<MarkdownBody>(find.bySubtype<MarkdownBody>());
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == text,
      ),
    );
    final lines = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 1, extentOffset: 5),
    );
    expect(lines.last.top, greaterThan(lines.first.top));
    expect(lines.last.left, lessThan(lines.first.left));
    final frames = <List<int>>[];
    for (var i = 0; i < 5; i++) {
      frames.add(await _ink(tester, text));
      expect(
        tester.widget<MarkdownBody>(find.bySubtype<MarkdownBody>()),
        same(body),
      );
      if (i < 4) await tester.pump(const Duration(milliseconds: 16));
    }
    expect(frames.first.first, settled);
    expect(frames.last, everyElement(settled));
    expect(frames[1][1], lessThan(frames[1][2]));
    expect(frames[2][2], lessThan(frames[2].last));
    for (var f = 1; f < frames.length; f++) {
      expect(frames[f].first, settled);
      for (var i = 1; i < text.length; i++) {
        expect(frames[f][i], lessThanOrEqualTo(frames[f - 1][i]));
      }
    }
  });

  testWidgets(
    'new output waits while a word is being selected and copied',
    (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      const original = 'Select a **word** from this message.';
      final part = <String, dynamic>{'type': 'text', 'text': original};
      final msg = AgentMessage(
        id: 'selection',
        conversationId: 'c',
        role: 'assistant',
        createdAt: 0,
        parts: [part],
        state: 'running',
      );
      await tester.pumpWidget(_reply(msg));
      await tester.pump(const Duration(milliseconds: 16));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().startsWith('Select a'),
        ),
      );
      final glyph = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 2, extentOffset: 3),
          )
          .single
          .toRect();
      final gesture = await tester.startGesture(
        paragraph.localToGlobal(glyph.center),
      );
      part['text'] += ' 后续段落。' * 12;
      await tester.pumpWidget(_reply(msg));
      await tester.pump(const Duration(milliseconds: 650));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<MarkdownBody>(find.bySubtype<MarkdownBody>()).data,
        original,
      );
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(copied, 'Select');
      tester
          .state<SelectableRegionState>(find.byType(SelectableRegion))
          .clearSelection();
      await tester.pumpAndSettle();
      expect(
        tester.widget<MarkdownBody>(find.bySubtype<MarkdownBody>()).data,
        part['text'],
      );
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('paragraph breaks carry the same paint front', (tester) async {
    final part = <String, dynamic>{'type': 'text', 'text': '旧'};
    final msg = AgentMessage(
      id: 'hard',
      conversationId: 'c',
      role: 'assistant',
      createdAt: 0,
      parts: [part],
      state: 'running',
    );
    await tester.pumpWidget(_reply(msg));
    await tester.pumpAndSettle();
    final old = (await _ink(tester, '旧')).single;
    part['text'] += '甲\n\n乙';
    await tester.pumpWidget(_reply(msg));
    await tester.pump(const Duration(milliseconds: 30));
    final first = await _ink(tester, '旧甲');
    final next = await _ink(tester, '乙');
    expect(first.first, old);
    expect(first.last, lessThan(next.first));
    await tester.pumpAndSettle();
    expect(await _ink(tester, '乙'), [old]);
  });

  testWidgets('burst slices stay ordered, accelerate and flush on completion', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 4500);
    addTearDown(tester.view.reset);
    final part = <String, dynamic>{'type': 'text', 'text': '起'};
    final message = AgentMessage(
      id: 'burst',
      conversationId: 'c',
      role: 'assistant',
      createdAt: 0,
      parts: [part],
      state: 'running',
    );
    await tester.pumpWidget(_reply(message));
    await tester.pumpAndSettle();
    String shown() => tester
        .widgetList<MarkdownBody>(find.bySubtype<MarkdownBody>())
        .map((b) => b.data)
        .join();
    part['text'] += '甲乙丙丁';
    await tester.pumpWidget(_reply(message));
    final short = shown();
    final target = short + List.generate(108, (i) => '第$i行。').join();
    part['text'] = target;
    await tester.pumpWidget(_reply(message));
    expect(shown(), short);
    final sizes = <int>[];
    var previous = short;
    for (var i = 0; i < 32 && shown() != target; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = shown();
      expect(target.startsWith(now), isTrue);
      expect(now.startsWith(previous), isTrue);
      if (now != previous) sizes.add(now.length - previous.length);
      previous = now;
    }
    expect(sizes.length, inInclusiveRange(2, 4));
    expect(sizes.first, greaterThan(short.length));
    expect(shown(), target);
    part['text'] += '收尾' * 2400;
    await tester.pumpWidget(_reply(message));
    expect(shown(), isNot(part['text']));
    expect(
      (part['text'] as String).length - shown().length,
      lessThanOrEqualTo(2048),
    );
    var last = shown().length;
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final batch = tester.widget<AgentStreamTail>(
        find.byType(AgentStreamTail),
      );
      expect(batch.suffix.length, lessThanOrEqualTo(256));
      expect(shown().length - last, inInclusiveRange(0, 256));
      last = shown().length;
    }
    final sweep = tester.widget<AgentStreamTail>(find.byType(AgentStreamTail));
    expect(sweep.duration, lessThan(const Duration(milliseconds: 64)));

    message.state = 'done';
    await tester.pumpWidget(_reply(message));
    for (
      var frame = 0;
      frame < 16 && find.byType(AgentStreamTail).evaluate().isNotEmpty;
      frame++
    ) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shown(), part['text']);
    expect(find.byType(AgentStreamTail), findsNothing);
  });

  testWidgets('new line, split Unicode, cancellation and reduced motion', (
    tester,
  ) async {
    final part = <String, dynamic>{'type': 'text', 'text': '**标题**\n\n正文'};
    final msg = AgentMessage(
      id: 'm',
      conversationId: 'c',
      role: 'assistant',
      createdAt: 1,
      parts: [part],
      state: 'running',
    );
    await tester.pumpWidget(_reply(msg));
    await tester.pumpAndSettle();
    part['text'] += '\n第二行\uD83D';
    await tester.pumpWidget(_reply(msg));
    part['text'] += '\uDE80';
    await tester.pumpWidget(_reply(msg));
    await tester.pumpAndSettle();
    expect(find.textContaining('第二行🚀', findRichText: true), findsOneWidget);
    await tester.pumpWidget(_reply(msg, reduceMotion: true));
    expect(find.byType(AgentStreamTail), findsNothing);
    part['text'] += '继续';
    await tester.pumpWidget(_reply(msg, reduceMotion: true));
    expect(find.textContaining('🚀继续', findRichText: true), findsOneWidget);
    part['text'] += '\uD83D';
    msg.state = 'interrupted';
    await tester.pumpWidget(_reply(msg));
    expect(find.byType(AgentStreamTail), findsNothing);
    expect(find.textContaining('继续\uFFFD', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
