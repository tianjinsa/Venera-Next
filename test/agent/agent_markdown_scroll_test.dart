import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_message_view.dart';
import 'package:venera_next/features/agent/agent_models.dart';

import 'agent_test_support.dart' show useFrameSynchronousMarkdown;

const _phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

Future<ScrollController> _pumpMessage(
  WidgetTester tester,
  String markdown, {
  String role = 'assistant',
  bool streaming = false,
  List<AgentJson>? reasoning,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 700);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, child) =>
          streaming ? MobileUiTheme(glass: 'off', child: child!) : child!,
      home: Scaffold(
        body: ListView(
          controller: scroll,
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 180),
            if (role == 'user')
              AgentUserMessageView(
                message: AgentMessage(
                  id: 'user',
                  conversationId: 'conversation',
                  role: 'user',
                  createdAt: 1,
                  parts: [
                    {'type': 'text', 'text': markdown},
                  ],
                ),
                busy: false,
              )
            else
              AgentMessageParts(
                message: AgentMessage(
                  id: 'markdown',
                  state: streaming ? 'running' : 'done',
                  conversationId: 'conversation',
                  role: 'assistant',
                  createdAt: 1,
                  parts: [
                    ...?reasoning,
                    {'type': 'text', 'text': markdown},
                  ],
                ),
                indices: [
                  for (var i = 0; i <= (reasoning?.length ?? 0); i++) i,
                ],
                busy: streaming,
                canRetry: (_) => false,
                onRetry: (_) {},
                onShowcase: (_) {},
                hasUndo: (_) => false,
                onUndo: (_) {},
              ),
            const SizedBox(height: 700),
          ],
        ),
      ),
    ),
  );
  if (streaming) {
    await tester.pump(const Duration(milliseconds: 16));
  } else {
    await tester.pumpAndSettle();
  }
  return scroll;
}

// Hit an actual glyph, not Markdown padding or the space between paragraphs.
// Support both regular and editable text renderers.
Offset _glyphCenter(WidgetTester tester, String prefix, {int offset = 3}) {
  final editable = find.byWidgetPredicate(
    (widget) =>
        widget is EditableText && widget.controller.text.startsWith(prefix),
  );
  if (editable.evaluate().isNotEmpty) {
    final render = tester
        .state<EditableTextState>(editable.first)
        .renderEditable;
    return render.localToGlobal(
      render.getLocalRectForCaret(TextPosition(offset: offset)).center,
    );
  }
  final paragraph = find.byWidgetPredicate(
    (widget) =>
        widget is RichText && widget.text.toPlainText().startsWith(prefix),
  );
  final render = tester.renderObject<RenderParagraph>(paragraph.first);
  final box = render.getBoxesForSelection(
    TextSelection(baseOffset: offset, extentOffset: offset + 1),
  );
  return render.localToGlobal(box.first.toRect().center);
}

void main() {
  setUp(useFrameSynchronousMarkdown);
  testWidgets('touch dragging a user message bubble scrolls the conversation', (
    tester,
  ) async {
    final scroll = await _pumpMessage(
      tester,
      'Drag my own message to read the conversation.\n'
      '${List.filled(12, 'A multi-line user request.').join('\n')}',
      role: 'user',
    );
    for (final delta in const [Offset(0, -140), Offset(30, -140)]) {
      final before = scroll.offset;
      await tester.dragFrom(
        _glyphCenter(tester, 'Drag my own'),
        delta,
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(before + 60));
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
    }
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    // SelectableText hosts its own vertical Scrollable. With some real font
    // metrics it has a sub-pixel extent and wins every drag on the bubble.
    expect(
      find.descendant(
        of: find.byType(AgentUserMessageView),
        matching: find.byType(Scrollable),
      ),
      findsNothing,
    );
    expect(find.byType(EditableText), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: _phones);

  testWidgets('user message text still supports long press copying', (
    tester,
  ) async {
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });
    await _pumpMessage(tester, 'Select this request', role: 'user');
    await tester.longPressAt(_glyphCenter(tester, 'Select this'));
    await tester.pumpAndSettle();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copiedText, 'Select');
    expect(tester.takeException(), isNull);
  }, variant: _phones);

  testWidgets(
    'touch dragging rendered Markdown scrolls the surrounding conversation',
    (tester) async {
      final scroll = await _pumpMessage(
        tester,
        'Drag this **formatted paragraph** to read the conversation. '
        '${List.filled(60, 'More text continues in the same paragraph.').join(' ')}',
      );
      await tester.dragFrom(
        _glyphCenter(tester, 'Drag this'),
        const Offset(0, -140),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();

      expect(scroll.offset, greaterThan(100));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
      expect(tester.takeException(), isNull);
    },
    variant: _phones,
  );

  testWidgets('diagonal touch dragging on Markdown scrolls the conversation', (
    tester,
  ) async {
    final scroll = await _pumpMessage(
      tester,
      'Drag this **formatted paragraph** to read the conversation. '
      '${List.filled(60, 'More text continues in the same paragraph.').join(' ')}',
    );
    await tester.dragFrom(
      _glyphCenter(tester, 'Drag this'),
      const Offset(35, -140),
      kind: PointerDeviceKind.touch,
    );
    await tester.pumpAndSettle();

    expect(scroll.offset, greaterThan(100));
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: _phones);

  testWidgets(
    'long code keeps one horizontal viewport and copies line breaks',
    (tester) async {
      String? copiedText;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final code = List.generate(
        24,
        (i) => i > 0 && i % 5 == 0
            ? ''
            : '  line ${i.toString().padLeft(2, '0')}: ${'x' * 85}',
      ).join('\n');
      final source = '```text\n$code\n```';
      final vertical = await _pumpMessage(tester, source);
      final style = tester
          .widget<MarkdownBody>(find.bySubtype<MarkdownBody>())
          .styleSheet;
      final horizontal = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.right,
      );
      expect(
        find.ancestor(of: horizontal, matching: find.byType(Scrollbar)),
        findsNothing,
      );
      expect(
        find.ancestor(of: horizontal, matching: find.byType(RawScrollbar)),
        findsNothing,
      );
      expect(horizontal, findsOneWidget);
      final horizontalPosition = tester
          .state<ScrollableState>(horizontal)
          .position;
      final height = tester.getSize(horizontal).height;
      final width = horizontalPosition.maxScrollExtent;
      await tester.dragFrom(
        _glyphCenter(tester, '  line 00'),
        const Offset(-140, 0),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(horizontalPosition.pixels, greaterThan(60));
      expect(vertical.offset, 0);
      horizontalPosition.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.longPressAt(_glyphCenter(tester, '  line 00'));
      await tester.pumpAndSettle();
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      final selection = tester.state<SelectableRegionState>(
        find.byType(SelectableRegion),
      );
      selection.selectAll(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      selection.contextMenuButtonItems
          .singleWhere((button) => button.type == ContextMenuButtonType.copy)
          .onPressed!();
      await tester.pumpAndSettle();
      expect(copiedText, code);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: MarkdownBody(data: source, styleSheet: style),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(horizontal).height, closeTo(height, 1));
      expect(
        tester.state<ScrollableState>(horizontal).position.maxScrollExtent,
        closeTo(width, 1),
      );
    },
    variant: _phones,
  );

  for (final streaming in [false, true]) {
    testWidgets(
      'Markdown still supports long press selection and copying (streaming=$streaming)',
      (tester) async {
        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });
        final scroll = await _pumpMessage(
          tester,
          'Select a **word** in this paragraph.\n\nAnother paragraph.',
          streaming: streaming,
        );
        await tester.longPressAt(_glyphCenter(tester, 'Select a'));
        await tester.pumpAndSettle();

        expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(copiedText, 'Select');
        expect(scroll.offset, 0);
        expect(tester.takeException(), isNull);
      },
      variant: _phones,
    );

    testWidgets(
      'Markdown links remain tappable after a touch scroll (streaming=$streaming)',
      (tester) async {
        const channel = MethodChannel('plugins.flutter.io/url_launcher');
        final launched = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            if (call.method == 'launch') {
              launched.add((call.arguments as Map)['url'] as String);
            }
            return true;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            null,
          );
        });
        final scroll = await _pumpMessage(
          tester,
          '[Read the source](https://example.invalid/comic)',
          streaming: streaming,
        );
        await tester.dragFrom(
          _glyphCenter(tester, 'Read the source'),
          const Offset(0, -100),
          kind: PointerDeviceKind.touch,
        );
        await tester.pumpAndSettle();
        expect(scroll.offset, greaterThan(60));
        expect(launched, isEmpty);

        await tester.tapAt(_glyphCenter(tester, 'Read the source'));
        await tester.pumpAndSettle();
        expect(launched, ['https://example.invalid/comic']);
        expect(tester.takeException(), isNull);
      },
      variant: _phones,
    );
  }
}
