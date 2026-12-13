import 'package:flutter/material.dart';
import 'package:prism_ui/color.dart' as prism;
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/dialog.dart' as prism;
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:prism_ui/shape.dart' as prism;
import 'package:prism_ui/surface.dart' as prism;
import 'package:prism_ui/theme_data.dart' as prism;
import 'package:prism_ui/typography.dart' as prism;

import 'mobile_ui.dart';

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  bool mobile = true,
}) {
  if (!mobile || !MobileUi.enabledOf(context)) {
    return showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
    );
  }
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push(
    ResourceDialogRoute<T>(
      context: context,
      builder: builder,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierDismissible: barrierDismissible,
    ),
  );
}

/// The route can be removed by its owner even while another window covers it.
/// Disposal also runs when the navigator disappears before the first build.
class ResourceDialogRoute<T> extends DialogRoute<T> {
  factory ResourceDialogRoute({
    required BuildContext context,
    required WidgetBuilder builder,
    CapturedThemes? themes,
    Color? barrierColor,
    bool barrierDismissible = true,
    VoidCallback? onDispose,
    AnimationStyle? animationStyle,
    bool mobile = true,
  }) {
    if (mobile && MobileUi.enabledOf(context)) {
      final colors = prism.Theme.of(context).colorScheme;
      Widget scopedBuilder(BuildContext context) => prism.SurfaceScope(
        level: prism.SurfaceLevel.floatingOf(colors),
        child: Builder(builder: builder),
      );
      if (!MediaQuery.disableAnimationsOf(context) &&
          animationStyle != AnimationStyle.noAnimation) {
        return _MobileDialogRoute<T>(
          context: context,
          builder: scopedBuilder,
          themes: themes,
          barrierColor: colors.alertScrim,
          barrierDismissible: barrierDismissible,
          onDispose: onDispose,
        );
      }
      return ResourceDialogRoute<T>._(
        context: context,
        builder: scopedBuilder,
        themes: themes,
        barrierColor: colors.alertScrim,
        barrierDismissible: barrierDismissible,
        onDispose: onDispose,
        animationStyle: AnimationStyle.noAnimation,
      );
    }
    return ResourceDialogRoute<T>._(
      context: context,
      builder: builder,
      themes: themes,
      barrierColor: barrierColor ?? Colors.black54,
      animationStyle: animationStyle,
      barrierDismissible: barrierDismissible,
      onDispose: onDispose,
    );
  }

  ResourceDialogRoute._({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierColor,
    super.barrierDismissible,
    super.animationStyle,
    this.onDispose,
  });

  final VoidCallback? onDispose;

  @override
  void dispose() {
    try {
      onDispose?.call();
    } finally {
      super.dispose();
    }
  }
}

class _MobileDialogRoute<T> extends ResourceDialogRoute<T>
    with prism.AlertMotionRouteMixin<T>, prism.AlertHostRoute<T> {
  _MobileDialogRoute({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierColor,
    super.barrierDismissible,
    super.onDispose,
  }) : super._();
}

/// A Prism floating surface for bounded forms and previews with their own
/// layout or scroll controller. Dialog still supplies IME insets and semantics.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.child,
    this.insetPadding,
    this.clipBehavior,
    this.useMobileSurface = true,
  });

  final Widget child;
  final EdgeInsets? insetPadding;
  final Clip? clipBehavior;
  final bool useMobileSurface;

  @override
  Widget build(BuildContext context) {
    if (!useMobileSurface || !MobileUi.enabledOf(context)) {
      return Dialog(
        insetPadding: insetPadding,
        clipBehavior: clipBehavior,
        child: child,
      );
    }
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetAnimationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 100),
      insetPadding:
          insetPadding ??
          const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: MobileFloatingSurface(child: child),
    );
  }
}

/// A single Prism pane for a popup with application-owned contents. The
/// opaque Prism surface uses the same shape when glass is turned off.
class MobileFloatingSurface extends StatelessWidget {
  const MobileFloatingSurface({
    super.key,
    required this.child,
    this.menu = false,
    this.allowGlass = true,
    this.opaqueColor,
    this.shape,
  });

  final Widget child;
  final bool menu;
  final bool allowGlass;
  final Color? opaqueColor;
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) {
    final colors = prism.Theme.of(context).colorScheme;
    final shape =
        this.shape ??
        prism.AppShape.all(menu ? prism.AppCorner.xxl : prism.AppCorner.alert);
    final glass =
        allowGlass &&
        shape is RoundedSuperellipseBorder &&
        prism.LiquidGlassScope.of(context);
    final content = prism.Surface(
      shape: shape,
      clipBehavior: Clip.antiAlias,
      color: glass
          ? Colors.transparent
          : opaqueColor ??
                prism.SurfaceLevel.floatingOf(colors).colorOf(colors),
      elevation: glass ? 0 : 3,
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (!glass) return content;
    return prism.LiquidGlass(
      style: menu
          ? prism.LiquidGlassStyle.menu(colors)
          : prism.LiquidGlassStyle.alert(colors),
      borderRadius: shape.borderRadius.resolve(Directionality.of(context)),
      steadyFrost: true,
      child: content,
    );
  }
}

/// Dialogs with custom content and several actions scroll as one unit, so
/// large labels and the keyboard cannot push the actions outside the viewport.
class AppAlertDialog extends StatelessWidget {
  const AppAlertDialog({
    super.key,
    this.title,
    this.content,
    this.actions = const [],
    this.scrollable = false,
    this.insetPadding = const EdgeInsets.symmetric(
      horizontal: 40,
      vertical: 24,
    ),
    this.useMobileSurface = true,
  });

  final Widget? title;
  final Widget? content;
  final List<Widget> actions;
  final bool scrollable;
  final EdgeInsets insetPadding;
  final bool useMobileSurface;

  @override
  Widget build(BuildContext context) {
    if (!useMobileSurface || !MobileUi.enabledOf(context)) {
      return AlertDialog(
        title: title,
        content: content,
        actions: actions,
        scrollable: scrollable,
        insetPadding: insetPadding,
      );
    }
    return AppDialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Semantics(
                  header: true,
                  child: DefaultTextStyle(
                    style: prism.AppTextStyle.headline.of(context),
                    child: title!,
                  ),
                ),
              if (title != null && content != null) const SizedBox(height: 12),
              ?content,
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AppDialogAction extends StatelessWidget {
  const AppDialogAction({
    super.key,
    required this.onPressed,
    required this.child,
    this.primary = false,
    this.style,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool primary;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    if (!MobileUi.enabledOf(context)) {
      return primary
          ? FilledButton(onPressed: onPressed, style: style, child: child)
          : TextButton(onPressed: onPressed, style: style, child: child);
    }
    final colors = prism.Theme.of(context).colorScheme;
    return prism.TextButton(
      key: ValueKey(onPressed != null),
      onPressed: onPressed,
      style: prism.ButtonStyle(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        minimumSize: const Size(0, 48),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              style?.foregroundColor?.resolve(states) ??
              (states.contains(WidgetState.disabled)
                  ? colors.onSurface.withValues(alpha: .38)
                  : primary
                  ? colors.onPrimary
                  : colors.onSurface),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              style?.backgroundColor?.resolve(states) ??
              (primary && !states.contains(WidgetState.disabled)
                  ? colors.primary
                  : prism.SurfaceLevel.floatingOf(colors).colorOf(colors)),
        ),
      ),
      child: child,
    );
  }
}

class AppSimpleDialog extends StatelessWidget {
  const AppSimpleDialog({
    super.key,
    required this.title,
    required this.children,
    this.alignment,
  });

  final Widget title;
  final List<Widget> children;
  final AlignmentGeometry? alignment;

  @override
  Widget build(BuildContext context) {
    if (!MobileUi.enabledOf(context)) {
      return SimpleDialog(
        alignment: alignment,
        title: title,
        children: children,
      );
    }
    return AppAlertDialog(
      title: title,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
