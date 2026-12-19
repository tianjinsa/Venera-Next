import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// Observes the list through public Flutter positions and published item bounds.
/// The sole live list is available before its first item bounds are published.
/// A distant item animation mounts two lists; published geometry then selects
/// the owner of pixel scrolling and reader image visibility.
class ContinuousScrollController extends ScrollController {
  ContinuousScrollController(
    this.items, {
    required this.onPositionChanged,
    this.onItemsChanged,
    this.canAnchor,
  }) : super(keepScrollOffset: false) {
    items.addListener(_itemsChanged);
  }

  final ValueListenable<Iterable<ItemPosition>> items;
  final VoidCallback onPositionChanged;
  final VoidCallback? onItemsChanged;
  final bool Function(int index)? canAnchor;
  final _anchors = <_ContinuousScrollAnchorState>{};
  bool _scheduled = false;
  bool _disposed = false;
  bool _layoutChanged = false;
  ({
    _ContinuousScrollAnchorState anchor,
    ScrollPosition position,
    RenderBox viewport,
    double leading,
    double pixels,
    double extent,
  })?
  _layoutAnchor;

  void resetLayoutAnchor() {
    _layoutAnchor = null;
    _layoutChanged = false;
  }

  void _onExtentChanged() {
    final anchor = _layoutAnchor;
    if (_disposed || anchor == null || !anchor.position.hasPixels) return;
    _layoutChanged = true;
    // Request dimension reconciliation even if two size changes cancel out
    // in the list's total extent. This runs during child layout.
    anchor.position.correctBy(0);
  }

  ({RenderBox viewport, double leading, double trailing, double extent})?
  _geometry(_ContinuousScrollAnchorState anchor, ScrollPosition position) {
    if (!anchor.mounted) return null;
    final box = anchor.context.findRenderObject();
    if (box is! _RenderAnchorLayout ||
        !box.attached ||
        box._previousSize == null) {
      return null;
    }
    final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport is! RenderBox || !viewport.hasSize) return null;
    // The list wraps each item in equal-sized repaint/semantics proxies.
    // Read its sliver layout offset instead of a box paint transform: flipped
    // slivers' transforms read child.size, which is invalid during layout.
    RenderBox item = box;
    while (item.parent is RenderBox) {
      item = item.parent! as RenderBox;
    }
    final sliver = item.parent;
    if (sliver is! RenderSliverMultiBoxAdaptor || sliver.geometry == null) {
      return null;
    }
    final layoutOffset = sliver.childScrollOffset(item);
    if (layoutOffset == null) return null;
    final size = box._previousSize!;
    final vertical = sliver.constraints.axis == Axis.vertical;
    var main = layoutOffset - sliver.constraints.scrollOffset;
    if (axisDirectionIsReversed(
      applyGrowthDirectionToAxisDirection(
        sliver.constraints.axisDirection,
        sliver.constraints.growthDirection,
      ),
    )) {
      main =
          sliver.geometry!.paintExtent -
          main -
          (vertical ? size.height : size.width);
    }
    // Positioned-list items fill their sliver's cross axis.
    const cross = 0.0;
    final bounds = MatrixUtils.transformRect(
      sliver.getTransformTo(viewport),
      (vertical ? Offset(cross, main) : Offset(main, cross)) & size,
    );
    if (!bounds.isFinite) return null;
    final extent = vertical ? viewport.size.height : viewport.size.width;
    final reversed = axisDirectionIsReversed(position.axisDirection);
    return (
      viewport: viewport,
      extent: extent,
      leading: reversed
          ? extent - (vertical ? bounds.bottom : bounds.right)
          : (vertical ? bounds.top : bounds.left),
      trailing: reversed
          ? extent - (vertical ? bounds.top : bounds.left)
          : (vertical ? bounds.bottom : bounds.right),
    );
  }

  void _captureLayoutAnchor(ScrollPosition? position) {
    resetLayoutAnchor();
    if (position == null) return;
    for (final anchor in _anchors) {
      if (anchor.widget.index <= 0 ||
          !anchor.mounted ||
          canAnchor?.call(anchor.widget.index) == false ||
          !identical(Scrollable.maybeOf(anchor.context)?.position, position)) {
        continue;
      }
      final geometry = _geometry(anchor, position);
      if (geometry == null ||
          geometry.trailing <= 0 ||
          geometry.leading >= geometry.extent) {
        continue;
      }
      if (_layoutAnchor != null &&
          _layoutAnchor!.anchor.widget.index < anchor.widget.index) {
        continue;
      }
      _layoutAnchor = (
        anchor: anchor,
        position: position,
        viewport: geometry.viewport,
        leading: geometry.leading,
        pixels: position.pixels,
        extent: geometry.extent,
      );
    }
  }

  double? _correctLayout(ScrollMetrics metrics) {
    if (!_layoutChanged) return null;
    _layoutChanged = false;
    final anchor = _layoutAnchor;
    if (anchor == null ||
        !hasClients ||
        !identical(position, anchor.position) ||
        metrics.viewportDimension != anchor.extent) {
      return null;
    }
    final geometry = _geometry(anchor.anchor, anchor.position);
    if (geometry == null || !identical(geometry.viewport, anchor.viewport)) {
      return null;
    }
    // Account for actual drag/ballistic travel since the previous layout.
    // Reconcile geometry inside Flutter's layout retry, without jumpTo (which
    // cancels the active gesture and paints an intermediate displaced frame).
    final correction =
        geometry.leading - anchor.leading + metrics.pixels - anchor.pixels;
    if (!correction.isFinite || correction.abs() < 0.01) return null;
    return (metrics.pixels + correction).clamp(
      metrics.minScrollExtent,
      metrics.maxScrollExtent,
    );
  }

  void _register(_ContinuousScrollAnchorState anchor) {
    _anchors.add(anchor);
    _scheduleSync();
  }

  void _unregister(_ContinuousScrollAnchorState anchor) {
    _anchors.remove(anchor);
    _scheduleSync();
  }

  void _scheduleSync() {
    if (_disposed || _scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      syncPosition();
    }, debugLabel: 'reader continuous scroll position');
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _itemsChanged() {
    syncPosition();
    if (!_disposed) onItemsChanged?.call();
  }

  void syncPosition() {
    if (_disposed) return;
    final current = hasClients ? position : null;
    final selected = _selectPosition(current);
    _captureLayoutAnchor(selected);
    if (identical(selected, current)) return;
    if (current != null) detach(current);
    if (selected != null) attach(selected);
    onPositionChanged();
    notifyListeners();
  }

  ScrollPosition? _selectPosition(ScrollPosition? current) {
    // Most frames have just one live list, including the frame before the
    // first bounds arrive. Avoid computing every row's transform to pick it.
    ScrollPosition? sole;
    for (final anchor in _anchors) {
      if (!anchor.mounted) continue;
      final scroll = Scrollable.maybeOf(anchor.context)?.position;
      if (scroll == null) continue;
      if (sole != null && !identical(sole, scroll)) {
        return _matchPublishedBounds(current);
      }
      sole = scroll;
    }
    return sole;
  }

  // A long jump temporarily mounts two lists. Only the list matching the
  // published geometry can take ownership. Keep the current one on a tie.
  ScrollPosition? _matchPublishedBounds(ScrollPosition? current) {
    final expected = {for (final item in items.value) item.index: item};
    final matches = <ScrollPosition, int>{};
    final live = <ScrollPosition>{};
    for (final anchor in _anchors) {
      if (!anchor.mounted) continue;
      final scroll = Scrollable.maybeOf(anchor.context)?.position;
      if (scroll == null) continue;
      live.add(scroll);
      final item = expected[anchor.widget.index];
      if (item == null || !scroll.hasContentDimensions) continue;
      final box = anchor.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final RenderObject? viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport is! RenderBox || !viewport.hasSize) continue;
      final bounds = MatrixUtils.transformRect(
        box.getTransformTo(viewport),
        Offset.zero & box.size,
      );
      final vertical =
          axisDirectionToAxis(scroll.axisDirection) == Axis.vertical;
      final extent = vertical ? viewport.size.height : viewport.size.width;
      if (!bounds.isFinite || extent <= 0) continue;
      var leading = (vertical ? bounds.top : bounds.left) / extent;
      var trailing = (vertical ? bounds.bottom : bounds.right) / extent;
      if (axisDirectionIsReversed(scroll.axisDirection)) {
        (leading, trailing) = (1 - trailing, 1 - leading);
      }
      if ((leading - item.itemLeadingEdge).abs() < 0.0001 &&
          (trailing - item.itemTrailingEdge).abs() < 0.0001) {
        matches.update(scroll, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    var selected = current;
    var best = matches[current] ?? 0;
    for (final entry in matches.entries) {
      if (entry.value > best) {
        selected = entry.key;
        best = entry.value;
      }
    }
    return live.contains(selected) ? selected : null;
  }

  @override
  void dispose() {
    _disposed = true;
    resetLayoutAnchor();
    items.removeListener(_itemsChanged);
    _anchors.clear();
    for (final position in positions.toList()) {
      detach(position);
    }
    // The official list owns the positions. Retire only our subscriptions.
    super.dispose();
  }
}

/// Keep a visible item fixed when an asynchronously decoded image changes size.
class ContinuousLayoutPhysics extends ScrollPhysics {
  const ContinuousLayoutPhysics({required this.controller, super.parent});
  final ContinuousScrollController controller;

  @override
  ContinuousLayoutPhysics applyTo(ScrollPhysics? ancestor) =>
      ContinuousLayoutPhysics(
        controller: controller,
        parent: buildParent(ancestor),
      );

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) =>
      controller._correctLayout(newPosition) ??
      super.adjustPositionForNewDimensions(
        oldPosition: oldPosition,
        newPosition: newPosition,
        isScrolling: isScrolling,
        velocity: velocity,
      );
}

class ContinuousScrollAnchor extends StatefulWidget {
  const ContinuousScrollAnchor({
    super.key,
    required this.controller,
    required this.index,
    required this.child,
  });

  final ContinuousScrollController controller;
  final int index;
  final Widget child;

  @override
  State<ContinuousScrollAnchor> createState() => _ContinuousScrollAnchorState();
}

class _ContinuousScrollAnchorState extends State<ContinuousScrollAnchor> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Scrollable.maybeOf(context);
    widget.controller._register(this);
  }

  @override
  void didUpdateWidget(ContinuousScrollAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller._unregister(this);
    }
    widget.controller._register(this);
  }

  @override
  void dispose() {
    widget.controller._unregister(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _AnchorLayout(controller: widget.controller, child: widget.child);
}

class _AnchorLayout extends SingleChildRenderObjectWidget {
  const _AnchorLayout({required this.controller, required super.child});
  final ContinuousScrollController controller;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAnchorLayout(controller);
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAnchorLayout renderObject,
  ) {
    renderObject.controller = controller;
  }
}

class _RenderAnchorLayout extends RenderProxyBox {
  _RenderAnchorLayout(this.controller);
  ContinuousScrollController controller;
  Size? _previousSize;

  @override
  void performLayout() {
    super.performLayout();
    if (_previousSize != null && _previousSize != size) {
      controller._onExtentChanged();
    }
    _previousSize = size;
  }
}
