import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Clearance for the last scroll item or a fixed bottom action on a root tab.
/// It is NOT padding on the page: its viewport should paint behind the dock.
/// Pushed routes, sheets, wide layouts and TV have no dock in their subtree.
class MobileDockInset extends InheritedWidget {
  const MobileDockInset({
    super.key,
    required this.clearance,
    this.destinationCount,
    required super.child,
  });

  final double clearance;
  final int? destinationCount;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MobileDockInset>()
          ?.clearance ??
      0;

  /// Side inset of the visible capsule in the root tab's available width.
  /// Prism exposes only its vertical inset. Keep the horizontal rules from
  /// NavigationDock.build here and check against the real bar in widget tests.
  static double? horizontalOf(BuildContext context, double width) {
    final count = context
        .dependOnInheritedWidgetOfExactType<MobileDockInset>()
        ?.destinationCount;
    if (count == null) return null;
    const margin = 21.0;
    final maxWidth = count >= 5 ? 440 - 2 * margin : count * 86.0 + 16;
    return math.max(margin, (width - maxWidth) / 2);
  }

  @override
  bool updateShouldNotify(MobileDockInset oldWidget) =>
      oldWidget.clearance != clearance ||
      oldWidget.destinationCount != destinationCount;
}
