import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_message_view.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_stream_tail.dart';

const _scene = ValueKey('reply-scene');

Widget _reply(AgentMessage message, {bool reduceMotion = false}) => MaterialApp(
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
  theme: ThemeData(scaffoldBackgroundColor: Colors.white),
);

/// Use the darkest pixel in each actual glyph box, independent of the font.
Future<List<int>> _ink(WidgetTester tester, String text) async {
  final scene = tester.renderObject<RenderRepaintBoundary>(find.byKey(_scene));
  final paragraph = tester.renderObject<RenderParagraph>(
    find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == text,
    ),
  );
  final bounds = [
    for (var i = 0; i < text.length; i++)
      MatrixUtils.transformRect(
        paragraph.getTransformTo(scene),
        paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1),
            )
            .single
            .toRect(),
      ),
  ];
  return (await tester.runAsync(() async {
    final image = await scene.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return [
        for (final r in bounds)
          () {
            var darkest = 255;
            for (var y = r.top.ceil(); y < r.bottom.floor(); y++) {
              for (var x = r.left.ceil(); x < r.right.floor(); x++) {
                final red = bytes.getUint8(4 * (y * image.width + x));
                if (red < darkest) darkest = red;
              }
            }
            return darkest;
          }(),
      ];
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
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
      final second = await _ink(tester, '旧字甲甲');
      expect(second.take(2), old);
      expect(second[2], lessThanOrEqualTo(partial.last));
      expect(second.last, greaterThan(second[2] + 25));
      final markdown = tester.widget<MarkdownBody>(find.byType(MarkdownBody));
      await tester.pump(const Duration(milliseconds: 40));
      expect(
        tester.widget<MarkdownBody>(find.byType(MarkdownBody)),
        same(markdown),
      );
      final beforeRebuild = await _ink(tester, '旧字甲甲');
      await tester.pumpWidget(_reply(message));
      expect(await _ink(tester, '旧字甲甲'), beforeRebuild);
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

  testWidgets(
    'an open code fence streams in place and remounting does not replay it',
    (tester) async {
      final part = <String, dynamic>{
        'type': 'text',
        'text': '示例\n\n```dart\nx=1',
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
      final before = await _ink(tester, 'x=1');
      part['text'] += '1';
      await tester.pumpWidget(_reply(msg));
      final early = await _ink(tester, 'x=11');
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
      expect(find.byType(AgentStreamTail), findsNothing);
    },
  );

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
