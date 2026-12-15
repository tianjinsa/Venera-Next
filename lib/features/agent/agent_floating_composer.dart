import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:prism_ui/theme_data.dart' as prism show ColorScheme;
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:venera_next/components/mobile_dock_inset.dart';

/// Keeps its layout slot fixed while painting and hit-testing above the IME.
class AgentFloatingComposer extends StatelessWidget {
  const AgentFloatingComposer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: MediaQuery.viewInsetsOf(context).bottom),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      child: RepaintBoundary(child: child),
      builder: (context, inset, child) => _ComposerTranslation(
        inset: inset,
        viewHeight: MediaQuery.sizeOf(context).height,
        child: child!,
      ),
    );
  }
}

class _ComposerTranslation extends SingleChildRenderObjectWidget {
  const _ComposerTranslation({
    required this.inset,
    required this.viewHeight,
    required super.child,
  });

  final double inset;
  final double viewHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderComposerTranslation(inset, viewHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderComposerTranslation renderObject,
  ) {
    renderObject.update(inset, viewHeight);
  }
}

class _RenderComposerTranslation extends RenderProxyBox {
  _RenderComposerTranslation(this._inset, this._viewHeight);

  double _inset;
  double _viewHeight;

  void update(double inset, double viewHeight) {
    if (_inset == inset && _viewHeight == viewHeight) return;
    _inset = inset;
    _viewHeight = viewHeight;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  Offset get _translation {
    // Account for navigation and safe-area space below the original slot.
    final bottom = localToGlobal(Offset(0, size.height)).dy;
    final covered = math.max(0.0, _inset - (_viewHeight - bottom));
    return Offset(0, -covered);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final translation = _translation;
    layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(translation.dx, translation.dy, 0),
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    return result.addWithPaintOffset(
      offset: _translation,
      position: position,
      hitTest: (result, position) =>
          child?.hitTest(result, position: position) ?? false,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final translation = _translation;
    transform.translateByDouble(translation.dx, translation.dy, 0, 1);
  }
}

/// Scaffold measures the controls first and publishes their actual height as
/// body padding. The viewport stays full height; only its trailing space grows.
class AgentChatOverlay extends StatelessWidget {
  const AgentChatOverlay({
    super.key,
    required this.body,
    required this.controls,
  });

  final Widget Function(double bottomClearance) body;
  final Widget controls;

  @override
  Widget build(BuildContext context) {
    final view = View.of(context);
    final media = MediaQuery.of(context);
    // SafeArea may have already consumed the physical bottom inset.
    final consumed =
        view.viewPadding.bottom / view.devicePixelRatio -
        media.viewPadding.bottom;
    final gap = math.max(
      math.max(media.padding.bottom, MobileDockInset.of(context)),
      media.viewInsets.bottom - consumed,
    );
    const radius = BorderRadius.all(Radius.circular(22));
    const panelKey = ValueKey('agent-composer-panel');
    final pane = prism.LiquidGlassScope.of(context)
        ? prism.LiquidGlass(
            key: panelKey,
            style: prism.LiquidGlassStyle.regular(
              prism.ColorScheme.of(context),
            ),
            borderRadius: radius,
            child: controls,
          )
        : Material(
            key: panelKey,
            color: Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: radius,
            child: controls,
          );
    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: Builder(
        builder: (inner) => body(MediaQuery.paddingOf(inner).bottom),
      ),
      bottomNavigationBar: LayoutBuilder(
        builder: (context, constraints) {
          final side =
              MobileDockInset.horizontalOf(context, constraints.maxWidth) ?? 8;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              side,
              0,
              side,
              math.min(gap + 4, math.max(0, constraints.maxHeight - 48)),
            ),
            child: SingleChildScrollView(
              reverse: true,
              primary: false,
              hitTestBehavior: HitTestBehavior.deferToChild,
              child: pane,
            ),
          );
        },
      ),
    );
  }
}
