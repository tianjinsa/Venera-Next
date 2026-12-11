import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Paints only over the newest visible glyph boxes on the chat surface.
/// Markdown keeps ownership of layout, links, scrolling and selection.
class AgentStreamTail extends StatefulWidget {
  const AgentStreamTail({
    super.key,
    required this.suffix,
    required this.end,
    required this.onSettled,
    required this.duration,
    required this.child,
  });

  final String suffix;
  final int end;
  final VoidCallback onSettled;
  final Duration duration;
  final Widget child;

  @override
  State<AgentStreamTail> createState() => _AgentStreamTailState();
}

typedef _ParagraphEnd = ({Offset origin, int length});

class _AgentStreamTailState extends State<AgentStreamTail>
    with SingleTickerProviderStateMixin {
  late final _progress =
      AnimationController(vsync: this, duration: widget.duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onSettled();
        });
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
    // Equal slices ("哈" + "哈") still advance the source offset.
    if (widget.suffix.isEmpty) {
      _progress.stop();
    } else if (oldWidget.end != widget.end) {
      _previous = _current;
      _progress.duration = widget.duration;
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
  List<({Rect box, Color surface})>? _boxes;
  double _width = 0;
  Size? _size;

  // Walk backwards from the end of the active Markdown chunk only until the
  // source slice is exhausted. Rich/spatially ambiguous markup stays visible.
  void _measure(RenderBox root) {
    final reversed = <({Rect box, Color surface})>[];
    var raw = suffix.trimRight();
    var budget = 256;
    var lastParagraph = true;
    _width = 0;

    void visit(RenderObject node, Color background) {
      if (raw.isEmpty || --budget < 0) return;
      if (node is RenderDecoratedBox) {
        if (node.decoration case BoxDecoration(:final color?)) {
          background = color;
        }
      }
      if (node is! RenderParagraph) {
        if (node is ContainerRenderObjectMixin) {
          var child = node.lastChild;
          while (child != null && raw.isNotEmpty && budget > 0) {
            visit(child, background);
            child = node.childBefore(child);
          }
        } else {
          RenderObject? last;
          node.visitChildren((child) => last = child);
          if (last != null) visit(last!, background);
        }
        return;
      }
      if (!node.hasSize) return;
      var end = 0;
      String leaf = '';
      Color? spanBackground;
      final complete = node.text.visitChildren((span) {
        if (--budget < 0) return false;
        if (span is! TextSpan) {
          end++;
        } else if (span.text case final String value when value.isNotEmpty) {
          end += value.length;
          leaf = value;
          spanBackground = span.style?.backgroundColor;
        }
        return true;
      });
      if (!complete) return;
      // Highlighted code uses several token spans on the same surface. The
      // streamed slice can start before the last token.
      if (node.text.style?.fontFamily == 'monospace' &&
          spanBackground == null) {
        leaf = node.text.toPlainText(includeSemanticsLabels: false);
      }
      final transform = node.getTransformTo(root);
      final origin = MatrixUtils.transformPoint(transform, Offset.zero);
      if (lastParagraph) {
        onMeasured((origin: origin, length: end));
        lastParagraph = false;
      }
      final growth = previous?.origin == origin ? end - previous!.length : end;
      final count = math.min(growth, math.min(raw.length, leaf.length));
      final tail = count > 0 ? raw.substring(raw.length - count) : '';
      if (tail.isEmpty ||
          !(leaf.endsWith(tail) || leaf.endsWith(tail.replaceAll('\n', ' ')))) {
        raw = '';
        return;
      }
      final selection = TextSelection(
        baseOffset: end - count,
        extentOffset: end,
      );
      for (final run in node.getBoxesForSelection(selection).reversed) {
        final box = MatrixUtils.transformRect(transform, run.toRect());
        reversed.add((box: box, surface: spanBackground ?? background));
        _width += box.width;
      }
      // Cross a paragraph boundary only after accounting for the whole
      // paragraph. Never apply leftover markup to an earlier visible span.
      raw = count == end
          ? raw.substring(0, raw.length - count).trimRight()
          : '';
    }

    visit(root, surface);
    _boxes = reversed.reversed.toList(growable: false);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (progress.isCompleted) return;
    if (_boxes == null || size != _size) {
      final root = content.currentContext?.findRenderObject();
      if (root is! RenderBox || !root.hasSize) return;
      _size = size;
      _measure(root);
    }
    if (_width <= 0) return;
    final feather = math.min(36.0, _width);
    final front = (_width + feather) * progress.value;
    var distance = 0.0;
    final paint = Paint();
    // Selection boxes are already split at visual line boundaries. Carry
    // distance across lines so the next line starts at its own left edge.
    for (final run in _boxes!) {
      final box = run.box;
      final ink = run.surface;
      final start = distance;
      distance += box.width;
      if (box.isEmpty || distance <= front - feather) continue;
      if (start >= front) {
        paint
          ..shader = null
          ..color = ink;
      } else {
        final x = box.left + front - start;
        paint
          ..color = const Color(0xffffffff)
          ..shader = ui.Gradient.linear(
            Offset(x - feather, box.top),
            Offset(x, box.top),
            [ink.withValues(alpha: 0), ink],
          );
      }
      canvas.drawRect(box, paint);
    }
  }

  @override
  bool shouldRepaint(_TailPainter oldDelegate) => true;
}
