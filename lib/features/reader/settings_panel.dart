import 'package:flutter/material.dart';
import 'package:prism_ui/color.dart' as prism;
import 'package:prism_ui/theme_data.dart' as prism;
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/routing/settings.dart';

import 'brightness.dart';
import 'border_crop_dialog.dart';
import 'reader_appearance.dart';
import 'settings_effects.dart';

/// Presentation adapter; the request owns target checks and effect ordering.
class ReaderSettingsPanel extends StatelessWidget {
  const ReaderSettingsPanel({
    super.key,
    required this.request,
    required this.work,
    required this.brightnessPreview,
    required this.colorPreview,
    required this.onChanged,
    required this.isCurrent,
    this.useMobileSurface = true,
    this.configureMenuLock,
  });

  static const background = Color(0xff1c1c20);

  final ReaderSettingsRequest request;
  final ImageWork work;
  final ReaderBrightnessPreview brightnessPreview;
  final ReaderColorPreview colorPreview;
  final void Function(String) onChanged;
  final bool Function() isCurrent;
  final bool useMobileSurface;
  final VoidCallback? configureMenuLock;

  @override
  Widget build(BuildContext context) {
    final mobile = useMobileSurface && MobileUi.enabledOf(context);
    final form = SettingsSaveScope(
      work: work,
      child: ReaderSettings(
        showAppBar: !mobile,
        comicId: request.comicId,
        comicSource: request.sourceKey,
        currentReaderMode: () => request.currentMode,
        isDetectingLayout: () => isCurrent() && request.isDetectingLayout,
        onDetectLayout: () =>
            isCurrent() ? request.detectLayout() : Future.value(),
        onChanged: onChanged,
        brightnessPreview: brightnessPreview,
        colorPreview: colorPreview,
        onConfigureMenuLock: configureMenuLock,
        isCropTargetCurrent: isCurrent,
        editManualCrop: (context, crop) => showReaderBorderCropDialog(
          context,
          crop,
          request.cropPreview,
          useMobileSurface: useMobileSurface,
        ),
      ),
    );
    if (!mobile) return form;
    final page = Column(
      children: [
        const _SettingsHeader(),
        Expanded(child: form),
      ],
    );
    final animation = ModalRoute.of(context)?.animation;
    final content = animation == null
        ? page
        : _ReaderSettingsGlass(animation: animation, child: page);
    final ambient = Theme.of(context);
    final seed = ambient.colorScheme.primary;
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    ).copyWith(surface: background);
    return Theme(
      data: ThemeData.from(colorScheme: scheme).copyWith(
        platform: ambient.platform,
        textTheme: ambient.textTheme.apply(
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
        ),
        scaffoldBackgroundColor: background,
      ),
      child: prism.Theme(
        data: prism.Theme.of(context).copyWith(
          colorScheme: prism.ColorScheme.fromSeed(
            seedColor: seed,
            brightness: Brightness.dark,
            style: prism.ColorStyle.soft,
          ),
          scaffoldBackgroundColor: background,
        ),
        child: Material(color: background, child: content),
      ),
    );
  }
}

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader();

  @override
  Widget build(BuildContext context) {
    final bar = MobileToolbar(
      title: Text('Reading'.tl),
      showBack: true,
      height: 52,
    );
    // The pinned bar is opaque. Limit its glass backdrop to this small,
    // static strip instead of recapturing the list and live artwork below.
    return RepaintBoundary(
      child: ClipRect(
        clipBehavior: prism.LiquidGlassScope.of(context)
            ? Clip.antiAliasWithSaveLayer
            : Clip.hardEdge,
        child: bar,
      ),
    );
  }
}

class _ReaderSettingsGlass extends StatefulWidget {
  const _ReaderSettingsGlass({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_ReaderSettingsGlass> createState() => _ReaderSettingsGlassState();
}

class _ReaderSettingsGlassState extends State<_ReaderSettingsGlass> {
  final _pointers = <int>{};
  late bool _settled;

  @override
  void initState() {
    super.initState();
    _settled = widget.animation.isCompleted;
    widget.animation.addStatusListener(_animationChanged);
  }

  @override
  void didUpdateWidget(covariant _ReaderSettingsGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation == widget.animation) return;
    oldWidget.animation.removeStatusListener(_animationChanged);
    _settled = widget.animation.isCompleted && _pointers.isEmpty;
    widget.animation.addStatusListener(_animationChanged);
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_animationChanged);
    super.dispose();
  }

  void _animationChanged(AnimationStatus status) {
    final settled = status.isCompleted;
    if (settled == _settled || (settled && _pointers.isNotEmpty)) return;
    setState(() => _settled = settled);
  }

  void _endPointer(PointerEvent event) {
    if (_pointers.remove(event.pointer) && _pointers.isEmpty) {
      _animationChanged(widget.animation.status);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    // A material change can replace the pressed Prism button's recognizer.
    onPointerDown: (event) => _pointers.add(event.pointer),
    onPointerUp: _endPointer,
    onPointerCancel: _endPointer,
    child: prism.LiquidGlassScope(
      // A sliding toolbar would sample a different background on every frame.
      // The same buttons use a tonal fill until the route and press settle.
      enabled: _settled && prism.LiquidGlassScope.of(context),
      quality: prism.LiquidGlassScope.qualityOf(context),
      child: widget.child,
    ),
  );
}
