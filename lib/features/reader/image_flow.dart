import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';

/// One zoom surface for the whole image strip. Free scrolling supplies a
/// variable-extent list, paging supplies a snapping, viewport-sized sliver.
/// Neither moving the strip nor changing the selected page replaces the zoom
/// owner or the image stream of a visible item.
class ReaderImageFlow extends StatelessWidget {
  const ReaderImageFlow({
    super.key,
    required this.controller,
    this.size,
    required this.child,
    this.snapAxis,
    this.minScale = 1,
    this.maxScale = 2.5,
    this.containedImageSize,
    this.onScaleUpdate,
  });

  final PhotoViewController controller;
  final Size? size;
  final Widget child;
  final Axis? snapAxis;
  final double minScale;
  final double maxScale;
  final Size? Function()? containedImageSize;
  final bool Function()? onScaleUpdate;

  @override
  Widget build(BuildContext context) {
    final axis = snapAxis;
    final flow = PhotoView.customChild(
      backgroundDecoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
      ),
      childSize: size,
      containedImageSize: containedImageSize,
      minScale: minScale,
      maxScale: maxScale,
      strictScale: axis == null,
      controller: controller,
      onScaleUpdate: onScaleUpdate,
      child: ScrollConfiguration(
        behavior: const MaterialScrollBehavior().copyWith(
          scrollbars: false,
          dragDevices: {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.stylus,
            PointerDeviceKind.invertedStylus,
            PointerDeviceKind.unknown,
            if (axis != null) PointerDeviceKind.trackpad,
          },
        ),
        child: SizedBox.fromSize(size: size, child: child),
      ),
    );
    return axis == null
        ? flow
        : PhotoViewGestureDetectorScope(
            axis: axis,
            childIsScrollable: true,
            child: flow,
          );
  }
}
