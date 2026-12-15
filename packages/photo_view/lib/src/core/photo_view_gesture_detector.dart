import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'photo_view_hit_corners.dart';

class PhotoViewGestureDetector extends StatelessWidget {
  PhotoViewGestureDetector({
    Key? key,
    this.hitDetector,
    this.onScaleStart,
    this.onScaleUpdate,
    this.onScaleEnd,
    this.onDoubleTap,
    this.child,
    this.onTapUp,
    this.onTapDown,
    this.behavior,
  }) : super(key: key);

  static bool get _isCtrlPressed => HardwareKeyboard.instance.isControlPressed;

  final GestureDoubleTapCallback? onDoubleTap;
  final HitCornersDetector? hitDetector;

  final GestureScaleStartCallback? onScaleStart;
  final GestureScaleUpdateCallback? onScaleUpdate;
  final GestureScaleEndCallback? onScaleEnd;

  final GestureTapUpCallback? onTapUp;
  final GestureTapDownCallback? onTapDown;

  final Widget? child;

  final HitTestBehavior? behavior;

  @override
  Widget build(BuildContext context) {
    final scope = PhotoViewGestureDetectorScope.of(context);

    final Axis? axis = scope?.axis;
    final childIsScrollable = scope?.childIsScrollable ?? false;

    final Map<Type, GestureRecognizerFactory> gestures =
        <Type, GestureRecognizerFactory>{};

    if (onTapDown != null || onTapUp != null) {
      gestures[TapGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
        () => TapGestureRecognizer(debugOwner: this),
        (TapGestureRecognizer instance) {
          instance
            ..onTapDown = onTapDown
            ..onTapUp = onTapUp;
        },
      );
    }

    gestures[PhotoViewGestureRecognizer] =
        GestureRecognizerFactoryWithHandlers<PhotoViewGestureRecognizer>(
      () => PhotoViewGestureRecognizer(
          hitDetector: hitDetector, debugOwner: this, validateAxis: axis),
      (PhotoViewGestureRecognizer instance) {
        instance
          ..validateAxis = axis
          ..childIsScrollable = childIsScrollable
          ..dragStartBehavior = DragStartBehavior.start
          ..onStart = onScaleStart
          ..onUpdate = onScaleUpdate
          ..onEnd = onScaleEnd;
      },
    );

    return Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent && _isCtrlPressed) {
            onScaleStart?.call(
                ScaleStartDetails(focalPoint: event.position, pointerCount: 2));

            final double scaleDelta = event.scrollDelta.dy / 800.0;

            final ScaleUpdateDetails scaleUpdateDetails = ScaleUpdateDetails(
              focalPoint: event.position,
              localFocalPoint: event.position,
              scale: 1.0 - scaleDelta,
              horizontalScale: 1.0 + scaleDelta,
              verticalScale: 1.0 + scaleDelta,
              rotation: 0.0,
              pointerCount: 2,
            );

            onScaleUpdate?.call(scaleUpdateDetails);

            onScaleEnd?.call(
                ScaleEndDetails(pointerCount: 2, velocity: Velocity.zero));
          }
        },
        // A scrollable normally receives a large first drag before its
        // parent. Give zoom a chance to claim pans inside the image first.
        // A translucent, childless detector leaves the strip in the hit path.
        child: childIsScrollable
            ? Stack(children: [
                child!,
                Positioned.fill(
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.translucent,
                    gestures: gestures,
                  ),
                ),
              ])
            : RawGestureDetector(
                behavior: behavior, child: child, gestures: gestures));
  }
}

class PhotoViewGestureRecognizer extends ScaleGestureRecognizer {
  PhotoViewGestureRecognizer({
    this.hitDetector,
    Object? debugOwner,
    this.validateAxis,
    PointerDeviceKind? kind,
  }) : super(debugOwner: debugOwner);
  final HitCornersDetector? hitDetector;
  Axis? validateAxis;
  bool childIsScrollable = false;
  bool _claimed = false;

  Map<int, Offset> _pointerLocations = <int, Offset>{};

  Offset? _initialFocalPoint;
  Offset? _currentFocalPoint;

  bool ready = true;

  @override
  void addAllowedPointer(event) {
    if (ready) {
      ready = false;
      _pointerLocations = <int, Offset>{};
    }
    super.addAllowedPointer(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    ready = true;
    _claimed = false;
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (validateAxis != null) {
      _computeEvent(event);
      _updateDistances();
      if (!_shouldHandleEvent(event)) {
        return;
      }
    }
    super.handleEvent(event);
  }

  void _computeEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      if (!event.synthesized) {
        _pointerLocations[event.pointer] = event.position;
      }
    } else if (event is PointerDownEvent) {
      _pointerLocations[event.pointer] = event.position;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointerLocations.remove(event.pointer);
    } else if (childIsScrollable && event is PointerPanZoomStartEvent) {
      _pointerLocations[event.pointer] = event.position;
    } else if (event is PointerPanZoomUpdateEvent &&
        event.kind == PointerDeviceKind.trackpad) {
      _pointerLocations[event.pointer] = event.position + event.pan;
    } else if (event is PointerPanZoomEndEvent) {
      _pointerLocations.remove(event.pointer);
    }

    _initialFocalPoint = _currentFocalPoint;
  }

  void _updateDistances() {
    final int count = _pointerLocations.keys.length;
    Offset focalPoint = Offset.zero;
    for (int pointer in _pointerLocations.keys)
      focalPoint += _pointerLocations[pointer]!;
    _currentFocalPoint =
        count > 0 ? focalPoint / count.toDouble() : Offset.zero;
  }

  bool _shouldHandleEvent(PointerEvent event) {
    if (event is! PointerMoveEvent &&
        !(event is PointerPanZoomUpdateEvent &&
            event.kind == PointerDeviceKind.trackpad)) {
      return true;
    }
    if (childIsScrollable && _claimed) {
      return true;
    }
    final move = _initialFocalPoint! - _currentFocalPoint!;
    final pinch = event.kind == PointerDeviceKind.trackpad
        ? childIsScrollable &&
            event is PointerPanZoomUpdateEvent &&
            event.scale != 1
        : _pointerLocations.length > 1;
    // Ignore small diagonal drift when swiping out of a zoomed image.
    final axis = childIsScrollable
        ? (move.dx.abs() >= move.dy.abs() ? Axis.horizontal : Axis.vertical)
        : validateAxis!;
    if (pinch || hitDetector!.shouldMove(move, axis)) {
      _claimed = true;
      acceptGesture(event.pointer);
    } else if (childIsScrollable) {
      // ScaleGestureRecognizer also accepts large single-pointer movements.
      // At an image edge allow the strip to scroll, even on a fast swipe.
      return false;
    }
    return true;
  }
}

/// An [InheritedWidget] responsible to give a axis aware scope to [PhotoViewGestureRecognizer].
///
/// When using this, PhotoView will test if the content zoomed has hit edge every time user pinches,
/// if so, it will let parent gesture detectors win the gesture arena
///
/// Useful when placing PhotoView inside a gesture sensitive context,
/// such as [PageView], [Dismissible], [BottomSheet].
///
/// Usage example:
/// ```
/// PhotoViewGestureDetectorScope(
///   axis: Axis.vertical,
///   child: PhotoView(
///     imageProvider: AssetImage("assets/pudim.jpg"),
///   ),
/// );
/// ```
class PhotoViewGestureDetectorScope extends InheritedWidget {
  PhotoViewGestureDetectorScope({
    this.axis,
    this.childIsScrollable = false,
    required Widget child,
  }) : super(child: child);

  static PhotoViewGestureDetectorScope? of(BuildContext context) {
    final PhotoViewGestureDetectorScope? scope = context
        .dependOnInheritedWidgetOfExactType<PhotoViewGestureDetectorScope>();
    return scope;
  }

  final Axis? axis;

  /// Set when the scrollable is inside the zoom surface. The gesture layer
  /// then lets the child take a swipe when the image has reached its edge.
  final bool childIsScrollable;

  @override
  bool updateShouldNotify(PhotoViewGestureDetectorScope oldWidget) {
    return axis != oldWidget.axis ||
        childIsScrollable != oldWidget.childIsScrollable;
  }
}
