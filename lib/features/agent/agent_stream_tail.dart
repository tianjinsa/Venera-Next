import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Paints only over the newest visible glyph boxes on the chat surface.
/// Markdown keeps ownership of layout, links, scrolling and selection.
class AgentStreamTail extends StatefulWidget {
  const AgentStreamTail({
    super.key,
    required this.suffix,
    required this.end,
    required this.child,
  });

  final String suffix;
  final int end;
  final Widget child;

  @override
  State<AgentStreamTail> createState() => _AgentStreamTailState();
}

typedef _ParagraphEnd = ({Offset origin, int length});

class _AgentStreamTailState extends State<AgentStreamTail>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
  );
  final _content = GlobalKey();
  _ParagraphEnd? _previous, _current;

  @override
  void initState() {
    super.initState();
    if (widget.suffix.isNotEmpty) _progress.forward(from: 0);
  }

  @override
  void didUpdateWidget(AgentStreamTail oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new packet finishes the previous range immediately. Equal packets
    // ("哈" + "哈") are distinct appends too.
    if (widget.suffix.isEmpty) {
      _progress.stop();
    } else if (oldWidget.end != widget.end) {
      _previous = _current;
      _progress.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      KeyedSubtree(key: _content, child: widget.child),
      if (widget.suffix.isNotEmpty)
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _TailPainter(
                  _content,
                  widget.suffix,
                  Theme.of(context).scaffoldBackgroundColor,
                  _progress,
                  _previous,
                  (end) => _current = end,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _TailPainter extends CustomPainter {
  _TailPainter(
    this.content,
    this.suffix,
    this.surface,
    this.progress,
    this.previous,
    this.onMeasured,
  ) : super(repaint: progress);

  final _ParagraphEnd? previous;
  final ValueChanged<_ParagraphEnd> onMeasured;
  final GlobalKey content;
  final String suffix;
  final Color surface;
  final Animation<double> progress;
  List<Rect>? _boxes;
  Color? _background;
  Size? _size;

  // Follow the last child in document order. This skips all preceding blocks
  // even in an unusually long unbroken list or fenced reply.
  void _measure(RenderBox root) {
    _boxes = [];
    RenderObject? node = root;
    while (node != null && node is! RenderParagraph) {
      final current = node;
      if (current is RenderDecoratedBox) {
        final decoration = current.decoration;
        if (decoration is BoxDecoration && decoration.color != null) {
          _background = decoration.color;
        }
      }
      if (current is ContainerRenderObjectMixin) {
        node = current.lastChild;
      } else {
        RenderObject? last;
        current.visitChildren((child) => last = child);
        node = last;
      }
    }
    if (node is! RenderParagraph || !node.hasSize) return;
    final paragraph = node;
    var end = 0;
    String leaf = '';
    Color? spanBackground;
    var spans = 0;
    final complete = paragraph.text.visitChildren((span) {
      if (++spans > 96) return false;
      if (span is! TextSpan) {
        end++;
      } else if (span.text case final String value when value.isNotEmpty) {
        end += value.length;
        leaf = value;
        spanBackground = span.style?.backgroundColor;
      }
      return true;
    });
    // Compare at most the trailing window. Soft Markdown line breaks render
    // as spaces. Unmatched markup has no new glyph to animate.
    if (!complete) return;
    final raw = suffix.trimRight();
    final transform = paragraph.getTransformTo(root);
    final origin = MatrixUtils.transformPoint(transform, Offset.zero);
    onMeasured((origin: origin, length: end));
    // A reference definition or closing delimiter can add source characters
    // without adding visible glyphs to the last paragraph.
    final growth = previous?.origin == origin ? end - previous!.length : end;
    final count = math.min(growth, math.min(raw.length, leaf.length));
    if (count <= 0) return;
    final tail = raw.substring(raw.length - count);
    if (!leaf.endsWith(tail) && !leaf.endsWith(tail.replaceAll('\n', ' '))) {
      return;
    }
    _background = spanBackground ?? _background;
    final selection = TextSelection(baseOffset: end - count, extentOffset: end);
    _boxes = [
      for (final box in paragraph.getBoxesForSelection(selection))
        MatrixUtils.transformRect(transform, box.toRect()),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (progress.isCompleted) return;
    if (_boxes == null || size != _size) {
      final root = content.currentContext?.findRenderObject();
      if (root is! RenderBox || !root.hasSize) return;
      _size = size;
      _background = null;
      _measure(root);
    }
    final paint = Paint()
      ..color = (_background ?? surface).withValues(
        alpha: .65 * (1 - progress.value),
      );
    for (final box in _boxes!) {
      canvas.drawRect(box.intersect(Offset.zero & size), paint);
    }
  }

  @override
  bool shouldRepaint(_TailPainter oldDelegate) => true;
}
