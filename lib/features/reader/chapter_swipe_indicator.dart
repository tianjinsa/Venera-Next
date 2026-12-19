import 'package:flutter/material.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

const double chapterSwipeThreshold = 160;

class ChapterSwipeIndicator extends StatelessWidget {
  const ChapterSwipeIndicator({
    super.key,
    this.controller,
    required this.isPrev,
  });

  final ScrollController? controller;

  final bool isPrev;

  @override
  Widget build(BuildContext context) {
    final msg = isPrev
        ? "Swipe down for previous chapter".tl
        : "Swipe up for next chapter".tl;

    return CustomPaint(
      painter: _ProgressPainter(
        controller: controller,
        isPrev: isPrev,
        backgroundColor: context.colorScheme.surfaceContainerLow,
        color: context.colorScheme.surfaceContainerHighest,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isPrev ? Icons.arrow_downward : Icons.arrow_upward,
            color: context.colorScheme.onSurface,
            size: 16,
          ),
          const SizedBox(width: 4),
          Flexible(child: Text(msg)),
        ],
      ).paddingVertical(6).paddingHorizontal(16),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  final ScrollController? controller;
  final bool isPrev;

  final Color backgroundColor;

  final Color color;

  const _ProgressPainter({
    required this.controller,
    required this.isPrev,
    required this.backgroundColor,
    required this.color,
  }) : super(repaint: controller);

  double get _progress {
    final positions = controller?.positions;
    if (positions == null || positions.length != 1) return 0;
    final position = positions.single;
    if (!position.hasPixels || !position.hasContentDimensions) return 0;
    final offset = isPrev
        ? position.minScrollExtent - position.pixels
        : position.pixels - position.maxScrollExtent;
    return offset.isFinite
        ? (offset / chapterSwipeThreshold).clamp(0.0, 1.0)
        : 0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, size.width, size.height, Radius.circular(16)),
      paint,
    );

    paint.color = color;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        size.width * _progress,
        size.height,
        Radius.circular(16),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ProgressPainter ||
        oldDelegate.controller != controller ||
        oldDelegate.isPrev != isPrev ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.color != color;
  }
}
