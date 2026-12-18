import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/navigation_dock.dart' as prism;
import 'package:prism_ui/popup.dart' as prism show PopupMenuItem;
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/foundation/app_page_route.dart';
import 'package:venera_next/foundation/consts.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/edge_back_gesture.dart';
import 'package:venera_next/foundation/widget_utils.dart';

import 'consts.dart';
import 'gesture.dart';
import 'mobile_dock_inset.dart';
import 'mobile_search_route.dart';
import 'mobile_ui.dart';
import 'tv_navigation.dart';

/// Lets deferred destinations paint a lightweight shell during the dock fade.
/// Only the transition boundary notifies dependents, not every opacity tick.
class MobileTabTransition extends InheritedWidget {
  const MobileTabTransition({
    super.key,
    required this.entering,
    required super.child,
  });
  final bool entering;
  static bool enteringOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MobileTabTransition>()
          ?.entering ??
      false;
  @override
  bool updateShouldNotify(MobileTabTransition oldWidget) =>
      entering != oldWidget.entering;
}

// Prism sizes destinations by title, but accepts only a glyph and a label.
// Locate the resting glyph during layout, ignoring transient lens transforms.
class _MobileDockStack extends Stack {
  const _MobileDockStack({required super.children})
    : super(alignment: Alignment.center);

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderMobileDock();
}

class _RenderMobileDock extends RenderStack {
  _RenderMobileDock() : super(alignment: Alignment.center);

  double? _agentCenter(RenderObject node) {
    final data = node.parentData;
    final left = data is BoxParentData ? data.offset.dx : 0.0;
    if (node is RenderCustomPaint && node.painter is prism.GlyphPainter) {
      final painter = node.painter! as prism.GlyphPainter;
      if (painter.glyph == MobileNavGlyphs.agent) {
        return left + node.preferredSize.width / 2;
      }
    }
    double? center;
    node.visitChildren((child) => center ??= _agentCenter(child));
    return center == null ? null : left + center!;
  }

  @override
  void performLayout() {
    super.performLayout();
    if (childCount < 2) return;
    final badge = lastChild!;
    final x = _agentCenter(firstChild!);
    if (x == null) return;
    final data = badge.parentData! as StackParentData;
    data.offset = Offset(x - badge.size.width / 2, data.offset.dy);
  }
}

class PaneItemEntry {
  String label;

  IconData icon;

  IconData activeIcon;
  final prism.Glyph? mobileGlyph;

  /// This destination draws its own toolbar and consumes its own top inset.
  final bool ownsAppBar;

  /// Expensive destinations can wait for the first non-transparent frame.
  /// The dock acknowledges selection before mounting their content.
  final bool deferMobileLayout;
  final bool keepBottomBarWithKeyboard;
  final Widget Function(BuildContext context, Widget icon)? iconBuilder;
  Widget buildIcon(BuildContext context, bool enabled) {
    final child = Icon(enabled ? activeIcon : icon);
    return iconBuilder?.call(context, child) ?? child;
  }

  PaneItemEntry({
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.mobileGlyph,
    this.ownsAppBar = false,
    this.deferMobileLayout = false,
    this.keepBottomBarWithKeyboard = false,
    this.iconBuilder,
  });
}

class PaneActionEntry {
  String label;

  IconData icon;

  VoidCallback onTap;
  final bool inMobileMenu;

  /// Compact shortcut actions can navigate from their actual rendered button.
  final ValueChanged<BuildContext>? onMobileTapFrom;

  PaneActionEntry({
    required this.label,
    required this.icon,
    required this.onTap,
    this.inMobileMenu = false,
    this.onMobileTapFrom,
  });
}

class NaviPane extends StatefulWidget {
  const NaviPane({
    required this.paneItems,
    required this.paneActions,
    required this.pageBuilder,
    this.initialPage = 0,
    this.onPageChanged,
    this.mobileTitleAccessory,
    this.mobileDockBadge,
    required this.observer,
    required this.navigatorKey,
    this.additionalObservers = const [],
    super.key,
  });

  final List<PaneItemEntry> paneItems;

  final List<PaneActionEntry> paneActions;

  final Widget Function(int page) pageBuilder;

  final void Function(int index)? onPageChanged;

  final int initialPage;
  final Widget? mobileTitleAccessory;
  final Widget? mobileDockBadge;

  final NaviObserver observer;

  final GlobalKey<NavigatorState> navigatorKey;

  final List<NavigatorObserver> additionalObservers;

  @override
  State<NaviPane> createState() => NaviPaneState();

  static NaviPaneState of(BuildContext context) {
    return context.findAncestorStateOfType<NaviPaneState>()!;
  }
}

typedef NaviItemTapListener = void Function(int);

class NaviPaneState extends State<NaviPane>
    with SingleTickerProviderStateMixin {
  bool _canPop = true;

  late int _currentPage = widget.initialPage;

  int get currentPage => _currentPage;

  set currentPage(int value) {
    if (value == _currentPage) return;
    _currentPage = value;
    widget.onPageChanged?.call(value);
  }

  // The nested Navigator and the rail have separate traversal boundaries.
  // Let Flutter own each scope's focus history, including detached controls.
  FocusScopeNode? _railScope;
  FocusScopeNode? _pageScope;

  Widget _tvFocusRegion(Widget child, {int? page}) {
    if (!TvNavigation.enabledOf(context)) return child;
    final rail = page == null;
    return FocusScope(
      key: ValueKey(page),
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent ||
            event.logicalKey !=
                (rail
                    ? LogicalKeyboardKey.arrowRight
                    : LogicalKeyboardKey.arrowLeft) ||
            widget.observer.routes.length != 1 ||
            !widget.observer.routes.first.isCurrent ||
            ModalRoute.isCurrentOf(context) == false) {
          return KeyEventResult.ignored;
        }
        if (!rail &&
            (primaryFocus?.focusInDirection(TraversalDirection.left) ??
                false)) {
          return KeyEventResult.handled;
        }
        final target = rail ? _pageScope : _railScope;
        if (target != null && target.parent != null) {
          final last = target.focusedChild;
          if (last != null && last.canRequestFocus && !last.skipTraversal) {
            last.requestFocus();
          } else {
            target.traversalDescendants.firstOrNull?.requestFocus();
          }
        }
        return KeyEventResult.handled;
      },
      child: Builder(
        builder: (context) {
          final scope = FocusScope.of(context, createDependency: false);
          if (rail) {
            _railScope = scope;
          } else if (page == currentPage) {
            // A fading-out tab may still be mounted when Right is pressed.
            _pageScope = scope;
          }
          return child;
        },
      ),
    );
  }

  void Function()? mainViewUpdateHandler;

  late AnimationController controller;

  final _naviItemTapListeners = <NaviItemTapListener>[];

  void addNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.add(listener);
  }

  void removeNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.remove(listener);
  }

  static const _kBottomBarHeight = 58.0;

  static const _kFoldedSideBarWidth = 72.0;

  static const _kSideBarWidth = 224.0;

  static const _kTopBarHeight = 48.0;

  void onNavigatorStateChange() {
    onRebuild(context);
  }

  void updatePage(int index) {
    for (var listener in _naviItemTapListeners) {
      listener(index);
    }
    if (widget.observer.routes.length > 1) {
      widget.navigatorKey.currentState!.popUntil((route) => route.isFirst);
    }
    if (currentPage == index) {
      return;
    }
    setState(() {
      currentPage = index;
    });
    mainViewUpdateHandler?.call();
  }

  @override
  void initState() {
    controller = AnimationController(
      duration: const Duration(milliseconds: 250),
      lowerBound: 0,
      upperBound: 3,
      vsync: this,
    );
    widget.observer.addListener(onNavigatorStateChange);
    super.initState();
  }

  @override
  void didUpdateWidget(covariant NaviPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.observer, widget.observer)) {
      oldWidget.observer.removeListener(onNavigatorStateChange);
      if (oldWidget.navigatorKey == widget.navigatorKey) {
        widget.observer._adoptRoutes(
          oldWidget.observer,
          widget.navigatorKey.currentState,
        );
      }
      widget.observer.addListener(onNavigatorStateChange);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    widget.observer.removeListener(onNavigatorStateChange);
    widget.observer._releaseDetachedNavigator();
    mainViewUpdateHandler = null;
    _naviItemTapListeners.clear();
    super.dispose();
  }

  double targetFormContext(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (TvNavigation.enabledOf(context)) return width >= 960 ? 3 : 2;
    double target = 0;
    if (width > changePoint) {
      target = 2;
    }
    if (width > changePoint2) {
      target = 3;
    }
    return target;
  }

  double? animationTarget;

  void onRebuild(BuildContext context) {
    double target = targetFormContext(context);
    if (controller.value != target || animationTarget != target) {
      if (controller.isAnimating) {
        if (animationTarget == target) {
          return;
        } else {
          controller.stop();
        }
      }
      controller.animateTo(target);
      animationTarget = target;
    }
  }

  @override
  Widget build(BuildContext context) {
    onRebuild(context);
    var sideInsets = EdgeInsets.zero;
    if (App.isMobile &&
        MediaQuery.orientationOf(context) == Orientation.landscape) {
      final padding = MediaQuery.viewPaddingOf(context);
      final gestures = MediaQuery.systemGestureInsetsOf(context);
      sideInsets = EdgeInsets.only(
        left: math.max(padding.left, gestures.left),
        right: math.max(padding.right, gestures.right),
      );
    }
    return _NaviPopScope(
      action: () {
        if (appNavigation.mainNavigatorKey!.currentState!.canPop()) {
          appNavigation.mainNavigatorKey!.currentState!.maybePop();
        } else {
          SystemNavigator.pop();
        }
      },
      popGesture: App.isIOS && context.width >= changePoint,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) {
          final value = controller.value;
          Widget content = Stack(
            children: [
              Positioned(
                left: _kFoldedSideBarWidth * ((value - 2.0).clamp(-1.0, 0.0)),
                top: 0,
                bottom: 0,
                child: _tvFocusRegion(buildLeft()),
              ),
              Positioned.fill(
                left:
                    _kFoldedSideBarWidth * ((value - 1).clamp(0, 1)) +
                    (_kSideBarWidth - _kFoldedSideBarWidth) *
                        ((value - 2).clamp(0, 1)),
                child: buildMainView(),
              ),
            ],
          );
          if (sideInsets != EdgeInsets.zero) {
            content = Padding(padding: sideInsets, child: content);
          }
          return content;
        },
      ),
    );
  }

  Widget buildMainView() {
    return _NaviHeroScope(
      key: ValueKey(widget.navigatorKey),
      child: PopScope(
        canPop: _canPop,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) {
            return;
          }
          widget.navigatorKey.currentState?.maybePop(result);
        },
        child: NotificationListener<NavigationNotification>(
          onNotification: (NavigationNotification notification) {
            final bool nextCanPop = !notification.canHandlePop;
            if (nextCanPop != _canPop) {
              setState(() {
                _canPop = nextCanPop;
              });
            }
            return false;
          },
          child: Navigator(
            observers: [widget.observer, ...widget.additionalObservers],
            key: widget.navigatorKey,
            onGenerateRoute: (settings) => AppPageRoute(
              preventRebuild: false,
              mobile: AppPageRoute.mobileOf(context),
              builder: (context) {
                return _NaviMainView(state: this);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget buildMainViewContent() {
    return _tvFocusRegion(widget.pageBuilder(currentPage), page: currentPage);
  }

  Widget buildTop() {
    if (MobileUi.enabledOf(context)) {
      final label = widget.paneItems[currentPage].label;
      final accessory = widget.mobileTitleAccessory;
      final menu = widget.paneActions.where((action) => action.inMobileMenu);
      return MobileToolbar(
        title: accessory == null
            ? Text(label)
            : Row(
                spacing: 8,
                children: [
                  Text(label),
                  Expanded(child: accessory),
                ],
              ),
        shortcuts: [
          for (final action in widget.paneActions)
            if (!action.inMobileMenu)
              MobileSearchAnchor(
                builder: (origin) => MobileToolbarButton(
                  label: action.label,
                  icon: Icon(action.icon),
                  onPressed: action.onMobileTapFrom == null
                      ? action.onTap
                      : () => action.onMobileTapFrom!(origin),
                ),
              ),
        ],
        more: switch (menu.toList()) {
          [] => null,
          [final only] => MobileToolbarButton(
            label: only.label,
            icon: Icon(only.icon),
            onPressed: only.onTap,
          ),
          final actions => MobileMenuButton(
            items: [
              for (final action in actions)
                prism.PopupMenuItem(
                  label: action.label,
                  onPressed: action.onTap,
                ),
            ],
          ),
        },
      );
    }
    return Material(
      child: Container(
        padding: const EdgeInsets.only(left: 16, right: 16),
        height: _kTopBarHeight,
        width: double.infinity,
        child: Row(
          children: [
            Text(
              widget.paneItems[currentPage].label,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            if (widget.mobileTitleAccessory != null) ...[
              const SizedBox(width: 8),
              Expanded(child: widget.mobileTitleAccessory!),
              const SizedBox(width: 4),
            ] else
              const Spacer(),
            for (var action in widget.paneActions)
              Tooltip(
                message: action.label,
                child: IconButton(
                  icon: Icon(action.icon),
                  onPressed: action.onTap,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget buildBottom() {
    return Material(
      textStyle: Theme.of(context).textTheme.labelSmall,
      elevation: 0,
      child: Container(
        height: _kBottomBarHeight,
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: 1,
            ),
          ),
        ),
        child: Row(
          children: List<Widget>.generate(widget.paneItems.length, (index) {
            return Expanded(
              child: _SingleBottomNaviWidget(
                enabled: currentPage == index,
                entry: widget.paneItems[index],
                onTap: () {
                  updatePage(index);
                },
                key: ValueKey(index),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget buildMobileDock(BuildContext context) {
    final badge = widget.mobileDockBadge;
    return _MobileDockStack(
      children: [
        prism.NavigationDock(
          destinations: [
            for (final entry in widget.paneItems)
              prism.NavigationDockDestination(
                glyph: entry.mobileGlyph!,
                label: entry.label,
              ),
          ],
          selectedIndex: currentPage,
          onSelected: updatePage,
        ),
        if (badge != null)
          Positioned(
            bottom: prism.NavigationDock.insetOf(context) - 26,
            child: IgnorePointer(child: badge),
          ),
      ],
    );
  }

  Widget buildLeft() {
    final value = controller.value;
    final topPadding = MediaQuery.paddingOf(context).top;
    final bottomPadding = MediaQuery.viewPaddingOf(context).bottom;
    final dividerColor = Theme.of(context).colorScheme.outlineVariant;
    const paddingHorizontal = 12.0;
    return Material(
      child: SizedBox(
        width:
            _kFoldedSideBarWidth +
            (_kSideBarWidth - _kFoldedSideBarWidth) * ((value - 2).clamp(0, 1)),
        height: double.infinity,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                paddingHorizontal,
                topPadding + 16,
                paddingHorizontal,
                bottomPadding + 16,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  primary: false,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: List<Widget>.generate(
                            widget.paneItems.length,
                            (index) => _SideNaviWidget(
                              autofocus:
                                  TvNavigation.enabledOf(context) && index == 0,
                              enabled: currentPage == index,
                              entry: widget.paneItems[index],
                              showTitle: value == 3,
                              onTap: () {
                                updatePage(index);
                              },
                              key: ValueKey(index),
                            ),
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: List<Widget>.generate(
                            widget.paneActions.length,
                            (index) => _PaneActionWidget(
                              entry: widget.paneActions[index],
                              showTitle: value == 3,
                              key: ValueKey(index + widget.paneItems.length),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: topPadding,
              right: 0,
              bottom: 0,
              child: ColoredBox(
                color: dividerColor,
                child: const SizedBox(width: 1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SideNaviWidget extends StatelessWidget {
  const _SideNaviWidget({
    required this.enabled,
    required this.entry,
    required this.onTap,
    required this.showTitle,
    this.autofocus = false,
    super.key,
  });

  final bool enabled;

  final PaneItemEntry entry;

  final VoidCallback onTap;

  final bool showTitle;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = entry.buildIcon(context, enabled);
    return Tooltip(
      message: entry.label,
      excludeFromSemantics: showTitle,
      child: ClickInkWell(
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            color: enabled ? colorScheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: showTitle
              ? Row(
                  children: [
                    icon,
                    const SizedBox(width: 12),
                    Expanded(child: Text(entry.label)),
                  ],
                )
              : Align(alignment: Alignment.centerLeft, child: icon),
        ),
      ),
    ).paddingVertical(4);
  }
}

class _PaneActionWidget extends StatelessWidget {
  const _PaneActionWidget({
    required this.entry,
    required this.showTitle,
    super.key,
  });

  final PaneActionEntry entry;

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(entry.icon);
    return Tooltip(
      message: entry.label,
      excludeFromSemantics: showTitle,
      child: ClickInkWell(
        onTap: entry.onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: const BoxConstraints(minHeight: 48),
          child: showTitle
              ? Row(
                  children: [
                    icon,
                    const SizedBox(width: 12),
                    Expanded(child: Text(entry.label)),
                  ],
                )
              : Align(alignment: Alignment.centerLeft, child: icon),
        ),
      ),
    ).paddingVertical(4);
  }
}

class _SingleBottomNaviWidget extends StatefulWidget {
  const _SingleBottomNaviWidget({
    required this.enabled,
    required this.entry,
    required this.onTap,
    super.key,
  });

  final bool enabled;

  final PaneItemEntry entry;

  final VoidCallback onTap;

  @override
  State<_SingleBottomNaviWidget> createState() =>
      _SingleBottomNaviWidgetState();
}

class _SingleBottomNaviWidgetState extends State<_SingleBottomNaviWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController controller;

  bool isHovering = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _SingleBottomNaviWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      if (widget.enabled) {
        controller.forward(from: 0);
      } else {
        controller.reverse(from: 1);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      value: widget.enabled ? 1 : 0,
      vsync: this,
      duration: fastAnimationDuration,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (details) => setState(() => isHovering = true),
          onExit: (details) => setState(() => isHovering = false),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onTap,
            child: buildContent(),
          ),
        );
      },
    );
  }

  Widget buildContent() {
    final value = controller.value;
    final colorScheme = Theme.of(context).colorScheme;
    final icon = widget.entry.buildIcon(context, widget.enabled);
    return Center(
      child: Container(
        width: 64,
        height: 28,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(32)),
          color: isHovering ? colorScheme.surfaceContainer : Colors.transparent,
        ),
        child: Center(
          child: Container(
            width: 32 + value * 32,
            height: 28,
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.all(Radius.circular(32)),
              color: value != 0
                  ? colorScheme.secondaryContainer
                  : Colors.transparent,
            ),
            child: Center(child: icon),
          ),
        ),
      ),
    );
  }
}

class NaviObserver extends NavigatorObserver implements Listenable {
  var routes = Queue<Route>();
  NavigatorState? _owner;

  void _adoptRoutes(NaviObserver previous, NavigatorState? owner) {
    _owner = owner;
    routes
      ..clear()
      ..addAll(previous.routes.where((route) => route.navigator == owner));
    previous._owner = null;
    previous.routes.clear();
  }

  void _releaseDetachedNavigator() {
    if (navigator == null) {
      _owner = null;
      routes.clear();
    }
  }

  void _bindNavigator() {
    if (!identical(_owner, navigator)) {
      _owner = navigator;
      routes.clear();
    }
  }

  int get pageCount {
    int count = 0;
    for (var route in routes) {
      if (route is AppPageRoute) {
        count++;
      }
    }
    return count;
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    _bindNavigator();
    routes.remove(route);
    notifyListeners();
  }

  @override
  void didPush(Route route, Route? previousRoute) {
    _bindNavigator();
    routes.addLast(route);
    notifyListeners();
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    _bindNavigator();
    routes.remove(route);
    notifyListeners();
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    _bindNavigator();
    final stack = routes.toList();
    final index = oldRoute == null ? -1 : stack.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute == null) {
        stack.removeAt(index);
      } else {
        stack[index] = newRoute;
      }
      routes
        ..clear()
        ..addAll(stack);
    } else if (newRoute != null) {
      routes.addLast(newRoute);
    }
    notifyListeners();
  }

  List<VoidCallback> listeners = [];

  @override
  void addListener(VoidCallback listener) {
    listeners.add(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners.remove(listener);
  }

  void notifyListeners() {
    for (final listener in List<VoidCallback>.of(listeners)) {
      if (listeners.contains(listener)) listener();
    }
  }
}

class _NaviPopScope extends StatefulWidget {
  const _NaviPopScope({
    required this.child,
    this.popGesture = false,
    required this.action,
  });

  final Widget child;
  final bool popGesture;
  final VoidCallback action;

  @override
  State<_NaviPopScope> createState() => _NaviPopScopeState();
}

class _NaviPopScopeState extends State<_NaviPopScope> {
  double _progress = 0;

  @override
  Widget build(BuildContext context) {
    return EdgeBackGestureDetector(
      enabled: () => widget.popGesture,
      onStart: () => _progress = 0,
      onUpdate: (delta) => _progress = (_progress + delta).clamp(0, 1),
      onEnd: (velocity) {
        final shouldPop = velocity.abs() >= 1
            ? velocity > 0 && _progress >= 0.1
            : _progress >= 0.5;
        _progress = 0;
        if (shouldPop) widget.action();
      },
      onCancel: () => _progress = 0,
      child: widget.child,
    );
  }
}

class _NaviHeroScope extends StatefulWidget {
  const _NaviHeroScope({required this.child, super.key});

  final Widget child;

  @override
  State<_NaviHeroScope> createState() => _NaviHeroScopeState();
}

class _NaviHeroScopeState extends State<_NaviHeroScope> {
  // A flight must keep its observer through rebuilds and finish with its navigator.
  late final _controller = MaterialApp.createMaterialHeroController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      HeroControllerScope(controller: _controller, child: widget.child);
}

class _NaviMainView extends StatefulWidget {
  const _NaviMainView({required this.state});

  final NaviPaneState state;

  @override
  State<_NaviMainView> createState() => _NaviMainViewState();
}

class _NaviMainViewState extends State<_NaviMainView> {
  NaviPaneState get state => widget.state;

  @override
  void initState() {
    state.mainViewUpdateHandler = _update;
    super.initState();
  }

  void _update() => setState(() {});

  void _detach(NaviPaneState previous) {
    if (previous.mainViewUpdateHandler == _update) {
      previous.mainViewUpdateHandler = null;
    }
  }

  @override
  void didUpdateWidget(covariant _NaviMainView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state, state)) {
      _detach(oldWidget.state);
      state.mainViewUpdateHandler = _update;
    }
  }

  @override
  void dispose() {
    _detach(state);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shouldShowAppBar = state.controller.value < 2;
    final mobile = MobileUi.enabledOf(context);
    final useMobileDock =
        mobile &&
        state.widget.paneItems.every((item) => item.mobileGlyph != null);
    final entry = state.widget.paneItems[state.currentPage];
    final keepBottomBar = entry.keepBottomBarWithKeyboard;
    final page = state.buildMainViewContent();
    final toolbar = !shouldShowAppBar || entry.ownsAppBar
        ? null
        : mobile
        ? state.buildTop()
        : state.buildTop().paddingTop(context.padding.top);
    final content = mobile
        ? _MobileTabSwitcher(
            index: state.currentPage,
            scene: _MobileTabScene(
              toolbar: toolbar,
              page: page,
              deferLayout: entry.deferMobileLayout,
            ),
          )
        : AnimatedSwitcher(duration: fastAnimationDuration, child: page);
    // The dock and descendants still get live insets. Building the current
    // tab, its transition and the toolbar does not depend on the IME.
    return Builder(
      builder: (context) => _buildViewport(
        context,
        content,
        mobile ? null : toolbar,
        useMobileDock: useMobileDock,
        showNavigation: shouldShowAppBar,
        keepBottomBar: keepBottomBar,
      ),
    );
  }

  Widget _buildViewport(
    BuildContext context,
    Widget content,
    Widget? toolbar, {
    required bool useMobileDock,
    required bool showNavigation,
    required bool keepBottomBar,
  }) {
    final media = MediaQuery.of(context);
    final showBottom =
        showNavigation && (keepBottomBar || media.viewInsets.bottom == 0);
    final page = MediaQuery.removePadding(
      context: context,
      removeTop: toolbar != null,
      child: content,
    );
    Widget body = page;
    if (useMobileDock) {
      final dockMedia = keepBottomBar
          ? media.copyWith(
              padding: media.padding.copyWith(bottom: media.viewPadding.bottom),
            )
          : media;
      // Only the capsule intercepts touches. The viewport and its
      // background reach the physical bottom, including below the capsule.
      body = MediaQuery(
        data: dockMedia,
        child: Builder(
          builder: (dockContext) => Stack(
            fit: StackFit.expand,
            children: [
              MobileDockInset(
                destinationCount: state.widget.paneItems.length,
                clearance: showBottom
                    ? prism.NavigationDock.insetOf(dockContext) + 8
                    : 0,
                child: page,
              ),
              if (showBottom)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: KeyedSubtree(
                    key: const ValueKey('navi-bottom-bar'),
                    child: state.buildMobileDock(dockContext),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        ?toolbar,
        Expanded(child: body),
        if (showBottom && !useMobileDock)
          Padding(
            key: const ValueKey('navi-bottom-bar'),
            padding: EdgeInsets.only(
              bottom: keepBottomBar
                  ? media.viewPadding.bottom
                  : media.padding.bottom,
            ),
            child: state.buildBottom(),
          ),
      ],
    );
  }
}

/// The dock belongs to the viewport. The toolbar and the constraints it
/// imposes belong to one destination, including while that destination fades.
class _MobileTabScene extends StatelessWidget {
  const _MobileTabScene({
    required this.toolbar,
    required this.page,
    required this.deferLayout,
  });
  final bool deferLayout;
  final Widget? toolbar;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    if (toolbar == null) return page;
    return Column(
      children: [
        toolbar!,
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: page,
          ),
        ),
      ],
    );
  }
}

/// Keep exactly one element per destination during interrupted transitions.
/// Re-selecting a leaving scene reverses its fade in place. Once invisible,
/// release its listeners/controllers and let PageStorage retain scroll state.
class _MobileTabSwitcher extends StatefulWidget {
  const _MobileTabSwitcher({required this.index, required this.scene});
  final int index;
  final _MobileTabScene scene;

  @override
  State<_MobileTabSwitcher> createState() => _MobileTabSwitcherState();
}

class _MobileTabSwitcherState extends State<_MobileTabSwitcher> {
  final _outgoing = <int, _MobileTabScene>{};
  bool _initial = true;

  @override
  void didUpdateWidget(_MobileTabSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    _initial = false;
    _outgoing.remove(widget.index);
    _outgoing[oldWidget.index] = oldWidget.scene;
  }

  Widget _layer(int index, _MobileTabScene scene) {
    final selected = widget.index == index;
    return TweenAnimationBuilder<double>(
      key: ValueKey(index),
      tween: Tween(begin: _initial ? 1.0 : 0.0, end: selected ? 1.0 : 0.0),
      duration: fastAnimationDuration,
      onEnd: () {
        if (index != widget.index) setState(() => _outgoing.remove(index));
      },
      builder: (_, opacity, child) => scene.deferLayout && opacity == 0
          ? const SizedBox.expand()
          : Opacity(
              opacity: opacity,
              child: scene.deferLayout
                  ? MobileTabTransition(entering: opacity < 1, child: child!)
                  : child,
            ),
      child: IgnorePointer(
        ignoring: !selected,
        child: ExcludeSemantics(
          excluding: !selected,
          child: ExcludeFocus(
            excluding: !selected,
            child: HeroMode(
              enabled: selected,
              child: TickerMode(enabled: selected, child: scene),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      for (final entry in _outgoing.entries) _layer(entry.key, entry.value),
      _layer(widget.index, widget.scene),
    ],
  );
}
