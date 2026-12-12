import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/features/agent/agent_markdown.dart';

/// Never let storage tests discover a real user's application directory.
void configureAgentTestPaths(String path) {
  TestWidgetsFlutterBinding.ensureInitialized();
  App.dataPath = path;
  App.cachePath = path;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => path,
      );
}

/// Exercise navigation at real phone sizes, including lazy settings lists.
Future<void> tapAgentSetting(
  WidgetTester tester,
  String key, {
  bool settle = true,
}) async {
  final target = find.byKey(ValueKey(key));
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      250,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first,
    );
  } else {
    await tester.ensureVisible(target);
  }
  await tester.pump();
  await tester.tap(target);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// Darkest red-channel sample in each laid-out glyph box on the composited frame.
Future<List<int>> agentGlyphInk(
  WidgetTester tester,
  RenderRepaintBoundary scene,
  RenderParagraph paragraph, {
  int? limit,
  int inset = 0,
}) async {
  final transform = paragraph.getTransformTo(scene);
  final count = limit ?? paragraph.text.toPlainText().length;
  final bounds = [
    for (var i = 0; i < count; i++)
      MatrixUtils.transformRect(
        transform,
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
            for (
              var y = r.top.ceil() + inset;
              y < r.bottom.floor() - inset;
              y++
            ) {
              for (
                var x = r.left.ceil() + inset;
                x < r.right.floor() - inset;
                x++
              ) {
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

/// Virtual time cannot advance isolate ports. Keep the real Markdown parser,
/// AST renderer, highlight tokens and frame-by-frame gesture assertions.
/// agent_markdown_worker_test and agent_tab_bench exercise real delivery.
void useFrameSynchronousMarkdown() {
  AgentMarkdownQueue.factoryForTesting = _FrameQueue.new;
  addTearDown(() => AgentMarkdownQueue.factoryForTesting = null);
}

class _FrameQueue extends AgentMarkdownQueue {
  _FrameQueue(super.cache);

  final _parser = AgentMarkdownParser();

  @override
  AgentDocument request(
    Object owner,
    AgentPartKey key,
    String text,
    void Function(AgentDocument) ready, {
    required bool live,
  }) {
    return _parser.parse(text);
  }
}
