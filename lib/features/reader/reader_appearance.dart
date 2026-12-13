import 'package:venera_next/foundation/reader_preferences.dart';
import 'package:venera_next/foundation/reader_preference_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:venera_next/foundation/appdata.dart';

double _effectStrength(Object? value, double fallback, double max) =>
    (value is num && value.isFinite ? value.toDouble() : fallback).clamp(
      0,
      max,
    );

/// Darken ink relative to paper, then dim and attenuate cooler channels.
/// No positive offsets: black ink stays black even in warm/red night modes.
List<double>? readerColorMatrix({
  bool enhanceLines = false,
  double lineStrength = 0.5,
  String nightMode = 'none',
  double nightIntensity = 0.25,
}) {
  final strength = enhanceLines ? _effectStrength(lineStrength, 0.5, 1) : 0.0;
  final intensity = switch (nightMode) {
    'dark' || 'warm' || 'red' => _effectStrength(nightIntensity, 0.25, 0.8),
    _ => 0.0,
  };
  if (strength == 0 && intensity == 0) return null;

  final dim = 1 - intensity;
  final (greenAttenuation, blueAttenuation) = switch (nightMode) {
    'warm' => (0.22, 0.65),
    'red' => (0.70, 0.85),
    // A slight warm bias also reduces the cold cast in dark mode.
    _ => (0.10, 0.25),
  };
  final channels = [
    dim,
    dim * (1 - greenAttenuation * intensity),
    dim * (1 - blueAttenuation * intensity),
  ];
  // Anchor contrast at paper white so enhancement never brightens the page.
  final contrast = 1 + 0.8 * strength;
  final bias = -255 * (contrast - 1);
  return [
    for (var row = 0; row < 3; row++) ...[
      for (var column = 0; column < 3; column++)
        row == column ? channels[row] * contrast : 0.0,
      0.0,
      channels[row] * bias,
    ],
    0.0,
    0.0,
    0.0,
    1.0,
    0.0,
  ];
}

enum ReaderColorAdjustment { lineStrength, nightIntensity }

/// Paint-only numeric drafts for the picture sheet. They never enter the
/// preference queue until the corresponding control commits its value.
class ReaderColorPreview extends ChangeNotifier {
  final _values = <ReaderColorAdjustment, (Object, double)>{};
  bool _disposed = false;

  bool get active => _values.isNotEmpty;
  double? valueOf(ReaderColorAdjustment adjustment) => _values[adjustment]?.$2;

  VoidCallback show(ReaderColorAdjustment adjustment, double value) {
    if (_disposed) return () {};
    final token = Object();
    _values[adjustment] = (token, value);
    notifyListeners();
    return () {
      if (_disposed || !identical(_values[adjustment]?.$1, token)) return;
      _values.remove(adjustment);
      notifyListeners();
    };
  }

  @override
  void dispose() {
    _disposed = true;
    _values.clear();
    super.dispose();
  }
}

/// Keep the reading subtree mounted while appearance settings change live.
/// Controls and sidebars sit outside this widget and retain their normal colors.
class ReaderColorEffects extends StatelessWidget {
  const ReaderColorEffects({
    required this.comicId,
    required this.sourceKey,
    required this.child,
    this.preview,
    this.enhanceLines = true,
    this.pageScoped = false,
    super.key,
  });

  final String comicId;
  final String sourceKey;
  final Widget child;
  final bool enhanceLines;
  final bool pageScoped;
  final ReaderColorPreview? preview;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appdata.settings,
      child: child,
      builder: (context, child) {
        final settings = ReaderPreferenceStore(
          settings: appdata.settings,
          comicId: comicId,
          sourceKey: sourceKey,
        );
        final lines =
            enhanceLines &&
            settings.read(ReaderPreferences.readerLineEnhancement);
        final strength = settings
            .read(ReaderPreferences.readerLineEnhancementStrength)
            .toDouble();
        final mode = settings.read(ReaderPreferences.readerNightMode);
        final intensity = settings
            .read(ReaderPreferences.readerNightModeIntensity)
            .toDouble();
        final draft = preview;
        Widget filter(BuildContext context, Widget? child) {
          final matrix = readerColorMatrix(
            enhanceLines: lines,
            lineStrength:
                draft?.valueOf(ReaderColorAdjustment.lineStrength) ?? strength,
            nightMode: mode,
            nightIntensity:
                draft?.valueOf(ReaderColorAdjustment.nightIntensity) ??
                intensity,
          );
          // During a drag keep the original paint-only preview. The gallery
          // leaves its prepared frames alone until the settings are committed.
          final live = draft?.active ?? false;
          final defer = pageScoped && !live;
          return _OptionalColorFilter(
            colorFilter: defer || matrix == null
                ? null
                : ColorFilter.matrix(matrix),
            child: ReaderPageColors(
              matrix: defer ? matrix : null,
              previewing: live,
              child: child!,
            ),
          );
        }

        // Keep committed reads off the pointer path. This builder swaps only
        // the render object's paint filter, never the image/zoom subtree.
        return draft == null
            ? filter(context, child)
            : ListenableBuilder(
                listenable: draft,
                builder: filter,
                child: child,
              );
      },
    );
  }
}

/// Gallery pages may bake the committed matrix into the display image.
/// Whole-page fallback surfaces still receive exactly one color filter.
class ReaderPageColors extends InheritedWidget {
  ReaderPageColors({
    super.key,
    required List<double>? matrix,
    required this.previewing,
    required super.child,
  }) : _matrix = matrix,
       filter = matrix == null ? null : ColorFilter.matrix(matrix);

  final List<double>? _matrix;
  final ColorFilter? filter;
  final bool previewing;

  static ReaderPageColors? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReaderPageColors>();

  @override
  bool updateShouldNotify(ReaderPageColors oldWidget) =>
      previewing != oldWidget.previewing || filter != oldWidget.filter;

  static Widget apply(BuildContext context, Widget child) =>
      _OptionalColorFilter(colorFilter: maybeOf(context)?.filter, child: child);

  // Match the solid paper around a fitted image to the same diagonal matrix.
  Color background(Color color) {
    final matrix = _matrix;
    if (matrix == null) return color;
    double channel(double value, int row) =>
        (value * matrix[6 * row] + matrix[5 * row + 4] / 255).clamp(0.0, 1.0);
    return color.withValues(
      red: channel(color.r, 0),
      green: channel(color.g, 1),
      blue: channel(color.b, 2),
    );
  }
}

class _OptionalColorFilter extends SingleChildRenderObjectWidget {
  const _OptionalColorFilter({required this.colorFilter, required super.child});

  final ColorFilter? colorFilter;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderOptionalColorFilter(colorFilter);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderOptionalColorFilter renderObject,
  ) {
    renderObject.colorFilter = colorFilter;
  }
}

class _RenderOptionalColorFilter extends RenderProxyBox {
  _RenderOptionalColorFilter(this._colorFilter);

  ColorFilter? _colorFilter;

  set colorFilter(ColorFilter? value) {
    if (_colorFilter == value) return;
    final wasEnabled = _colorFilter != null;
    _colorFilter = value;
    if (wasEnabled != (value != null)) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _colorFilter != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || _colorFilter == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushColorFilter(
      offset,
      _colorFilter!,
      super.paint,
      oldLayer: layer as ColorFilterLayer?,
    );
  }
}
