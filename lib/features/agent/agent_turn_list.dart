import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A turn can load above or below the reader on either side of the timeline's
/// center. Keep its edge next to existing content fixed while Markdown arrives.
class AgentTurnList extends SliverList {
  AgentTurnList({
    super.key,
    required super.itemBuilder,
    required super.itemCount,
    required this.reading,
  }) : super.builder(addSemanticIndexes: false);

  final bool Function() reading;

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderTurnList(context as SliverMultiBoxAdaptorElement, reading);

  @override
  void updateRenderObject(BuildContext context, RenderSliverList renderObject) {
    (renderObject as _RenderTurnList).reading = reading;
  }

  /// Called before replacing a placeholder or inserting another set of chunks.
  /// Return the edge to show first. Outside a browsing timeline (including
  /// initial entry and following a reply), keep the bottom-first presentation.
  static AxisDirection prepareMarkdown(BuildContext context) {
    var row = context.findRenderObject();
    while (row != null && row.parent is RenderBox) {
      row = row.parent;
    }
    final list = row?.parent;
    if (row is! RenderBox || list is! _RenderTurnList || !list.reading()) {
      return AxisDirection.up;
    }
    final leading = list._leading[row] == true;
    if (leading) list._resizing.add(row);
    final reversed =
        list.constraints.growthDirection == GrowthDirection.reverse;
    return leading == reversed ? AxisDirection.down : AxisDirection.up;
  }
}

class _RenderTurnList extends RenderSliverList {
  _RenderTurnList(SliverMultiBoxAdaptorElement element, this.reading)
    : super(childManager: element);

  bool Function() reading;
  final _leading = Expando<bool>();
  final _resizing = <RenderBox>{};
  double _originGap = 0;

  @override
  RenderBox? insertAndLayoutLeadingChild(
    BoxConstraints childConstraints, {
    bool parentUsesSize = false,
  }) {
    final next = childScrollOffset(firstChild!);
    final child = super.insertAndLayoutLeadingChild(
      childConstraints,
      parentUsesSize: parentUsesSize,
    );
    // At the top of the recent list or the bottom of the reverse history list.
    // Do not retain recycled rows or infer their entry side from a later drag.
    if (child != null) {
      _leading[child] = true;
      if (next != null && indexOf(child) == 0 && reading()) {
        _originGap = next - paintExtentOf(child);
      }
    }
    return child;
  }

  double _adjustLeadingTurns() {
    final first = firstChild;
    if (first == null || !reading() || constraints.remainingPaintExtent == 0) {
      return 0;
    }
    final start = childScrollOffset(first);
    if (start == null) return 0;

    // Measure before SliverList can evict the old visible rows. A single
    // reply can grow by more than an entire viewport in one frame.
    final boxes = constraints.asBoxConstraints();
    var growth = 0.0;
    for (final row in _resizing) {
      if (row.parent != this ||
          !paintsChild(row) ||
          !row.hasSize ||
          row.constraints != boxes) {
        continue;
      }
      final before = paintExtentOf(row);
      row.layout(boxes, parentUsesSize: true);
      growth += paintExtentOf(row) - before;
    }
    if (growth.abs() < .01) return 0;

    // Flutter laid out the placeholder immediately before the existing
    // turns. Grow back into that gap, keeping their offsets unchanged.
    // At the origin only the viewport can absorb the remaining delta.
    final desired = start - growth;
    final adjusted = indexOf(first) == 0 ? 0.0 : math.max(desired, 0.0);
    (first.parentData! as SliverMultiBoxAdaptorParentData).layoutOffset =
        adjusted;
    return adjusted - desired;
  }

  @override
  void performLayout() {
    if (_resizing.isNotEmpty) {
      final correction = _adjustLeadingTurns();
      _resizing.clear();
      if (correction.abs() > .01) {
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
        return;
      }
    }
    _originGap = 0;
    super.performLayout();
    // If the first placeholder is shorter than the old first turn, there is
    // no preceding child to fill the gap. Close it before it reaches the cache
    // boundary, where SliverList would reset the offset without moving pixels.
    final first = firstChild;
    if (_originGap > .01 &&
        constraints.scrollOffset > 0 &&
        first != null &&
        indexOf(first) == 0) {
      (first.parentData! as SliverMultiBoxAdaptorParentData).layoutOffset = 0;
      geometry = SliverGeometry(scrollOffsetCorrection: -_originGap);
    }
  }
}
