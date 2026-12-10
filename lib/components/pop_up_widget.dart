import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:prism_ui/color.dart' as prism;
import 'package:prism_ui/theme_data.dart' as prism;
import 'app_dialog.dart';
import 'package:venera_next/foundation/app.dart';

import 'mobile_ui.dart';

import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/foundation/app_page_route.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';

class PopUpWidget<T> extends PopupRoute<T> {
  PopUpWidget(
    this.widget, {
    this.onDispose,
    this.canDismiss,
    BuildContext? sourceContext,
  }) : _mobile = sourceContext != null && MobileUi.enabledOf(sourceContext),
       _reducedMotion =
           sourceContext != null &&
           MediaQuery.disableAnimationsOf(sourceContext),
       _mobileScrim = sourceContext != null && MobileUi.enabledOf(sourceContext)
           ? prism.Theme.of(sourceContext).colorScheme.modalScrim
           : null;

  final Widget widget;
  final VoidCallback? onDispose;
  final bool Function()? canDismiss;
  final bool _mobile;
  final bool _reducedMotion;
  final Color? _mobileScrim;

  @override
  void dispose() {
    try {
      onDispose?.call();
    } finally {
      super.dispose();
    }
  }

  @override
  Color? get barrierColor => _mobileScrim ?? Colors.black54;

  @override
  bool get barrierDismissible => canDismiss?.call() ?? true;

  @override
  RoutePopDisposition get popDisposition => canDismiss?.call() == false
      ? RoutePopDisposition.doNotPop
      : super.popDisposition;

  @override
  String? get barrierLabel => _mobile ? "Close".tl : "exit";

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    var height = MediaQuery.of(context).size.height * 0.9;
    bool showPopUp = MediaQuery.of(context).size.width > 500;
    final contents = Navigator(
      onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => widget),
    );
    final mobilePanel = _mobile && showPopUp;
    Widget body = PopupIndicatorWidget(
      route: this,
      child: mobilePanel
          ? SizedBox(
              width: 500,
              height: height,
              child: MobileFloatingSurface(child: contents),
            )
          : Container(
              decoration: showPopUp
                  ? BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                      boxShadow: context.brightness == ui.Brightness.dark
                          ? [
                              BoxShadow(
                                color: Colors.white.withAlpha(50),
                                blurRadius: 10,
                                offset: Offset(0, 2),
                              ),
                            ]
                          : null,
                    )
                  : null,
              clipBehavior: showPopUp ? Clip.antiAlias : Clip.none,
              width: showPopUp ? 500 : double.infinity,
              height: showPopUp ? height : double.infinity,
              child: ClipRect(child: contents),
            ),
    );
    if (App.isIOS) {
      body = IOSBackGestureDetector(
        enabledCallback: () => popDisposition != RoutePopDisposition.doNotPop,
        gestureWidth: 20.0,
        onStartPopGesture: () =>
            IOSBackGestureController(controller!, navigator!, route: this),
        child: body,
      );
    }
    if (showPopUp) {
      return MediaQuery.removePadding(
        removeTop: true,
        context: context,
        child: Center(child: body),
      );
    }
    return body;
  }

  @override
  Duration get transitionDuration => _mobile && _reducedMotion
      ? Duration.zero
      : const Duration(milliseconds: 350);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FadeTransition(
      opacity: animation.drive(
        Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.ease)),
      ),
      child: child,
    );
  }
}

class PopupIndicatorWidget extends InheritedWidget {
  const PopupIndicatorWidget({super.key, required super.child, this.route});

  final ModalRoute<dynamic>? route;

  @override
  bool updateShouldNotify(covariant PopupIndicatorWidget oldWidget) =>
      !identical(route, oldWidget.route);

  static PopupIndicatorWidget? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<PopupIndicatorWidget>();
  }
}

Future<T> showPopUpWidget<T>(BuildContext context, Widget widget) async {
  return await Navigator.of(
    context,
    rootNavigator: true,
  ).push(PopUpWidget(widget, sourceContext: context));
}

class PopUpWidgetScaffold extends StatefulWidget {
  const PopUpWidgetScaffold({
    required this.title,
    required this.body,
    this.tailing,
    this.onBack,
    super.key,
  });

  final Widget body;
  final List<Widget>? tailing;
  final String title;
  final VoidCallback? onBack;

  @override
  State<PopUpWidgetScaffold> createState() => _PopUpWidgetScaffoldState();
}

class _PopUpWidgetScaffoldState extends State<PopUpWidgetScaffold> {
  bool top = true;

  @override
  Widget build(BuildContext context) {
    if (MobileUi.enabledOf(context)) {
      final colors = prism.Theme.of(context).colorScheme;
      final centered =
          MediaQuery.sizeOf(context).width > 500 &&
          PopupIndicatorWidget.maybeOf(context) != null;
      return Material(
        color: centered ? Colors.transparent : colors.surface,
        child: Column(
          children: [
            MobileToolbar(
              backgroundColor: Colors.transparent,
              title: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              leading: MobileToolbarButton(
                label: 'Back'.tl,
                icon: const Icon(Icons.arrow_back),
                onPressed:
                    widget.onBack ??
                    () =>
                        context.canPop() ? context.pop() : appNavigation.pop(),
              ),
              shortcuts: widget.tailing ?? const [],
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: widget.body,
              ),
            ),
            // This owned popup route does not have a resizing Scaffold.
            // Clear the IME; 500+ logical pixels uses a centered 90% panel.
            SizedBox(
              height:
                  (MediaQuery.viewInsetsOf(context).bottom -
                          (MediaQuery.sizeOf(context).width > 500
                              ? MediaQuery.sizeOf(context).height * .05
                              : 0))
                      .clamp(0.0, double.infinity)
                      .toDouble(),
            ),
          ],
        ),
      );
    }
    return Material(
      child: Column(
        children: [
          Container(
            height: 56 + context.padding.top,
            padding: EdgeInsets.only(top: context.padding.top),
            width: double.infinity,
            decoration: BoxDecoration(
              color: top
                  ? null
                  : Theme.of(context).colorScheme.surfaceTint.withAlpha(20),
            ),
            child: Row(
              children: [
                const SizedBox(width: 8),
                Tooltip(
                  message: "Back".tl,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back_sharp),
                    onPressed:
                        widget.onBack ??
                        () => context.canPop()
                            ? context.pop()
                            : appNavigation.pop(),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (widget.tailing != null) ...widget.tailing!,
                const SizedBox(width: 8),
              ],
            ),
          ),
          NotificationListener<ScrollNotification>(
            onNotification: (notifications) {
              if (notifications.metrics.axisDirection != AxisDirection.down) {
                return false;
              }
              if (notifications.metrics.pixels ==
                      notifications.metrics.minScrollExtent &&
                  !top) {
                setState(() {
                  top = true;
                });
              } else if (notifications.metrics.pixels !=
                      notifications.metrics.minScrollExtent &&
                  top) {
                setState(() {
                  top = false;
                });
              }
              return false;
            },
            child: MediaQuery.removePadding(
              removeTop: true,
              context: context,
              child: Expanded(child: widget.body),
            ),
          ),
          SizedBox(
            height:
                MediaQuery.of(context).viewInsets.bottom -
                        0.05 * MediaQuery.of(context).size.height >
                    0
                ? MediaQuery.of(context).viewInsets.bottom -
                      0.05 * MediaQuery.of(context).size.height
                : 0,
          ),
        ],
      ),
    );
  }
}
