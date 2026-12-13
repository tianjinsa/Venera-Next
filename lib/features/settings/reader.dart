import 'package:prism_ui/metrics.dart' as prism;
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/mobile_choice.dart';

import 'mobile_setting_row.dart';
import 'reader_appearance.dart';

import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/preferences.dart';
import 'package:venera_next/foundation/reader_preferences.dart';
import 'package:venera_next/foundation/reader_border_crop.dart';
import 'package:venera_next/foundation/reader_preference_store.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/features/settings/reader_image_save.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/code.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/features/reader/brightness.dart';
import 'package:venera_next/features/reader/reader_appearance.dart';
import 'package:venera_next/features/settings/setting_components.dart';
import 'package:venera_next/features/settings/reader_mode.dart';
import 'package:venera_next/features/settings/reader_brightness.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/app_profile.dart';
import 'package:venera_next/foundation/tv_reader_policy.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

List<Widget> _readerGroup(BuildContext context, List<Widget> rows) =>
    settingGroup(
      context,
      rows,
      isVisible: (row) => row is! Visibility || row.visible,
    );

// Build long groups only when they approach the viewport. Once visited,
// keep each field and its save/retry state until the settings route closes.
Widget _readerScrollView({
  required bool mobile,
  required List<Widget> header,
  required List<Widget> rows,
}) => SmoothCustomScrollView(
  slivers: [
    ...header,
    if (mobile)
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) => KeepAlive(
            keepAlive: true,
            child: RepaintBoundary(child: rows[index]),
          ),
          childCount: rows.length,
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: false,
          addSemanticIndexes: false,
        ),
      )
    else
      for (final row in rows) row.toSliver(),
  ],
);

class ReaderSettings extends StatefulWidget {
  const ReaderSettings({
    super.key,
    this.onChanged,
    this.showAppBar = true,
    this.comicId,
    this.comicSource,
    this.currentReaderMode,
    this.isDetectingLayout,
    this.onDetectLayout,
    this.brightnessPreview,
    this.colorPreview,
    this.editManualCrop,
    this.isCropTargetCurrent,
    this.onConfigureMenuLock,
  });

  final void Function(String key)? onChanged;
  final String? comicId;
  final String? comicSource;
  final String Function()? currentReaderMode;
  final bool Function()? isDetectingLayout;
  final Future<void> Function()? onDetectLayout;
  final ReaderBrightnessPreview? brightnessPreview;
  final ReaderColorPreview? colorPreview;
  final Future<ReaderBorderCrop?> Function(BuildContext, ReaderBorderCrop)?
  editManualCrop;
  final bool Function()? isCropTargetCurrent;
  final VoidCallback? onConfigureMenuLock;
  final bool showAppBar;

  @override
  State<ReaderSettings> createState() => _ReaderSettingsState();
}

class _ReaderSettingsState extends SettingsSaveState<ReaderSettings> {
  @override
  void initState() {
    super.initState();
    _scope = _readScope();
    appdata.settings.addListener(_refresh);
  }

  @override
  void dispose() {
    appdata.settings.removeListener(_refresh);
    super.dispose();
  }

  Object? _scope;
  Object _readScope() => (
    widget.comicId != null &&
        appdata.settings.isComicSpecificSettingsEnabled(
          widget.comicId!,
          widget.comicSource,
        ),
    appdata.settings.isDeviceSpecificSettingsEnabled(),
    appdata.settings.tvLowMemoryEnabled,
  );

  void _refresh() {
    if (!mounted) return;
    final scope = _readScope();
    if (_scope == scope) return;
    setState(() => _scope = scope);
  }

  ReaderPreferenceStore get _store => ReaderPreferenceStore(
    settings: appdata.settings,
    comicId: widget.comicId,
    sourceKey: widget.comicSource,
  );

  T _value<T extends Object>(Preference<T> preference) {
    if (widget.comicId != null &&
        widget.comicSource != null &&
        identical(preference, ReaderPreferences.readerMode) &&
        widget.currentReaderMode != null) {
      return preference.normalize(widget.currentReaderMode!());
    }
    return _store.read(preference);
  }

  T _deviceValue<T extends Object>(Preference<T> preference) =>
      ReaderPreferenceStore(
        settings: appdata.settings,
        scope: ReaderPreferenceScope.device,
      ).read(preference);

  String get _activeReaderMode => _value(ReaderPreferences.readerMode);

  bool _usesMode(bool Function(String mode) matches) {
    if (matches(_activeReaderMode)) return true;
    if (widget.comicId != null ||
        _deviceValue(ReaderPreferences.autoReaderMode) != true) {
      return false;
    }
    return matches(_deviceValue(ReaderPreferences.pagedReaderMode)) ||
        matches(_deviceValue(ReaderPreferences.longStripReaderMode));
  }

  bool get _isVerticalFlowMode => _usesMode(
    (mode) => mode == 'waterfallTopToBottom' || mode == 'continuousTopToBottom',
  );

  bool _isChapterCommentsAtEndSupported() =>
      _value(ReaderPreferences.showChapterComments) == true &&
      _usesMode(
        (mode) => mode == 'galleryLeftToRight' || mode == 'galleryRightToLeft',
      );

  void _onShowChapterCommentsChanged() {
    setState(() {});
    widget.onChanged?.call('showChapterComments');
  }

  Future<bool> _saveScope(Object key, void Function(Settings) edit) {
    final target = (widget.comicId, widget.comicSource);
    return saveSetting(
      key,
      () => appdata.updateSettings(edit),
      onSaved: () => widget.onChanged?.call('readerMode'),
      isCurrent: () => target == (widget.comicId, widget.comicSource),
    );
  }

  Widget _comicCropSetting(String comicId, String sourceKey) {
    final crop = appdata.settings.readerSettings(comicId, sourceKey).borderCrop;
    final editor = widget.editManualCrop!;
    String label(ReaderBorderCropMode mode) => switch (mode) {
      ReaderBorderCropMode.off => 'Off'.tl,
      ReaderBorderCropMode.manual => 'Manual'.tl,
    };
    bool isCurrent() =>
        mounted &&
        widget.comicId == comicId &&
        widget.comicSource == sourceKey &&
        _isVerticalFlowMode &&
        (widget.isCropTargetCurrent?.call() ?? true);
    Future<void> select(ReaderBorderCropMode mode) async {
      if (!isCurrent() || !acceptsSettingsChanges) return;
      final edited = mode == ReaderBorderCropMode.manual
          ? await editor(context, crop)
          : crop.withMode(mode);
      if (edited == null || !isCurrent()) return;
      await saveSetting(
        (comicId, sourceKey, ReaderBorderCrop.overrideKey),
        () => appdata.updateSettings(
          (draft) => draft.setComicReaderBorderCrop(comicId, sourceKey, edited),
        ),
        onSaved: () => widget.onChanged?.call(ReaderBorderCrop.overrideKey),
        isCurrent: isCurrent,
      );
    }

    final enabled = !savingSettings && acceptsSettingsChanges && isCurrent();
    final title = 'Crop white side borders'.tl;
    if (MobileUi.enabledOf(context)) {
      return SettingChoiceRow(
        title: Text(title),
        enabled: enabled,
        choice: MobileChoice<ReaderBorderCropMode>(
          label: title,
          setting: true,
          value: crop.mode,
          onChanged: enabled ? select : null,
          options: [
            for (final mode in ReaderBorderCropMode.values)
              MobileChoiceOption(mode, label(mode)),
          ],
        ),
      );
    }
    return PopupMenuButton<ReaderBorderCropMode>(
      enabled: enabled,
      initialValue: crop.mode,
      onSelected: select,
      itemBuilder: (_) => [
        for (final mode in ReaderBorderCropMode.values)
          PopupMenuItem(value: mode, child: Text(label(mode))),
      ],
      child: ListTile(
        title: Text(title),
        subtitle: Text(label(crop.mode)),
        trailing: const Icon(Icons.arrow_drop_down),
      ),
    );
  }

  Widget _modeSettings() => appdata.settings.tvLowMemoryEnabled
      ? SettingRow(
          leading: const Icon(Icons.tv),
          title: Text('TV low-memory mode'.tl),
          subtitle: Text(
            'Single-page reading is active. Turn off TV low-memory mode to use other reading modes.'
                .tl,
          ),
        ).toSliver()
      : ReaderModeSettings(
          comicId: widget.comicId,
          sourceKey: widget.comicSource,
          currentMode: widget.currentReaderMode,
          isDetecting: widget.isDetectingLayout,
          onDetect: widget.onDetectLayout,
          onChanged: () {
            widget.onChanged?.call('readerMode');
            setState(() {});
          },
        ).toSliver();

  @override
  Widget build(BuildContext context) {
    final comicId = widget.comicId;
    final sourceKey = widget.comicSource;
    final key = "$comicId@$sourceKey";

    bool isEnabledSpecificSettings =
        comicId != null &&
        appdata.settings.isComicSpecificSettingsEnabled(comicId, sourceKey);
    bool useDeviceSpecificSettings =
        !isEnabledSpecificSettings &&
        appdata.settings.isDeviceSpecificSettingsEnabled();

    final gallery = _usesMode((mode) => mode.startsWith('gallery'));
    final verticalFlow = _isVerticalFlowMode;
    final scrollStyle = _value(ReaderPreferences.autoScrollStyle);

    final mobile = MobileUi.enabledOf(context);
    const groupGap = SizedBox(height: 12);
    final eInk = _value(ReaderPreferences.eInkRefreshEnabled);
    final sectionGap = mobile
        ? SizedBox(height: prism.listHeaderPaddingOf(context).top)
        : const SizedBox.shrink();
    return protectSettings(
      _readerScrollView(
        mobile: mobile,
        header: [
          if (widget.showAppBar) SliverAppbar(title: Text("Reading".tl)),
          if (mobile) const SizedBox(height: 8).toSliver(),
          ?settingsSaveError?.toSliver(),
          if (comicId == null) const ReaderImageSaveSetting().toSliver(),
          if (AppProfile.current.isTv)
            SwitchSetting.preference(
              title: 'TV low-memory mode'.tl,
              subtitle:
                  'Device-only: single page, one-page preloading, 64 MiB image cache and limited image decoding. Long strips and zoom may lose detail. Original files are not changed.'
                      .tl,
              preference: TvReaderPolicy.lowMemory,
              onChanged: () => widget.onChanged?.call('readerMode'),
            ).toSliver(),
          if (comicId != null) _modeSettings(),
          if (mobile && comicId != null) groupGap.toSliver(),
          if (widget.onConfigureMenuLock != null)
            SettingRow(
              key: const ValueKey('reader-menu-lock-position-setting'),
              leading: const Icon(Icons.lock_outline),
              trailing: mobile ? const SettingDisclosure() : null,
              title: Text('Menu lock position'.tl),
              subtitle: Text(
                'Hold the lock to move it. Release to snap to an edge.'.tl,
              ),
              onTap: acceptsSettingsChanges ? widget.onConfigureMenuLock : null,
            ).toSliver(),
          if (comicId != null && sourceKey != null)
            SliverMainAxisGroup(
              slivers: [
                SettingSwitchRow(
                  title: Text('Customize other settings for this comic'.tl),
                  value: isEnabledSpecificSettings,
                  onChanged: (b) {
                    _saveScope((comicId, sourceKey, 'scope'), (draft) {
                      draft.setEnabledComicSpecificSettings(
                        comicId,
                        sourceKey,
                        b,
                      );
                    });
                  },
                ).toSliver(),
                if (isEnabledSpecificSettings)
                  Center(
                    child: TextButton(
                      onPressed: () {
                        _saveScope((comicId, sourceKey, 'scope'), (draft) {
                          draft.resetComicReaderSettings(key);
                        });
                      },
                      child: Text('Reset all settings for this comic'.tl),
                    ),
                  ).toSliver(),
                if (!mobile) const Divider().toSliver(),
              ],
            ),
          if (comicId == null)
            SliverMainAxisGroup(
              slivers: [
                SettingSwitchRow(
                  title: Text("Enable device specific settings".tl),
                  value: useDeviceSpecificSettings,
                  onChanged: (b) {
                    _saveScope('deviceScope', (draft) {
                      draft.setEnabledDeviceSpecificSettings(b);
                    });
                  },
                ).toSliver(),
                if (useDeviceSpecificSettings)
                  Center(
                    child: TextButton(
                      onPressed: () {
                        _saveScope('deviceScope', (draft) {
                          draft.resetDeviceReaderSettings();
                        });
                      },
                      child: Text(
                        "Clear specific reader settings for this device".tl,
                      ),
                    ),
                  ).toSliver(),
                if (!mobile) const Divider().toSliver(),
              ],
            ),
          if (comicId == null) ...[
            if (mobile) groupGap.toSliver(),
            _modeSettings(),
          ],
          (mobile
                  ? SettingSectionLabel('Adjust picture'.tl)
                  : SettingRow(title: Text('Adjust picture'.tl)))
              .toSliver(),
          ReaderBrightnessSetting(
            key: ValueKey((
              comicId,
              sourceKey,
              isEnabledSpecificSettings,
              useDeviceSpecificSettings,
            )),
            comicId: widget.comicId,
            sourceKey: widget.comicSource,
            preview: widget.brightnessPreview,
            onChanged: widget.onChanged,
          ).toSliver(),
          if (mobile) groupGap.toSliver(),
          ReaderAppearanceSettings(
            comicId: isEnabledSpecificSettings ? widget.comicId : null,
            sourceKey: isEnabledSpecificSettings ? widget.comicSource : null,
            useDeviceSettings: useDeviceSpecificSettings,
            preview: widget.colorPreview,
            onChanged: widget.onChanged,
          ).toSliver(),
          if (mobile) sectionGap.toSliver() else const Divider().toSliver(),
        ],
        rows: [
          ..._readerGroup(context, [
            SwitchSetting.reader(
              title: "Tap to turn Pages".tl,
              preference: ReaderPreferences.enableTapToTurnPages,
              onChanged: () {
                widget.onChanged?.call("enableTapToTurnPages");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: "Reverse tap to turn Pages".tl,
              preference: ReaderPreferences.reverseTapToTurnPages,
              onChanged: () {
                widget.onChanged?.call("reverseTapToTurnPages");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: "Page animation".tl,
              preference: ReaderPreferences.enablePageAnimation,
              onChanged: () {
                widget.onChanged?.call("enablePageAnimation");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: "E-Ink display refresh".tl,
              subtitle:
                  "Flash the screen after page changes to reduce ghosting on E-Ink displays. Only applies to Gallery modes."
                      .tl,
              preference: ReaderPreferences.eInkRefreshEnabled,
              onChanged: () {
                setState(() {});
                widget.onChanged?.call("eInkRefreshEnabled");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            Visibility(
              visible: eInk,
              child: SliderSetting.reader(
                title: "Refresh flash duration".tl,
                preference: ReaderPreferences.eInkRefreshDuration,
                valueFormatter: (value) => '${value.toInt()} ms',
                onChanged: () {
                  widget.onChanged?.call("eInkRefreshDuration");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible: eInk,
              child: SliderSetting.reader(
                title: "Refresh interval".tl,
                preference: ReaderPreferences.eInkRefreshInterval,
                valueFormatter: (value) => value.toInt().toString(),
                onChanged: () {
                  widget.onChanged?.call("eInkRefreshInterval");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible: eInk,
              child: SelectSetting.reader(
                title: "Refresh flash style".tl,
                preference: ReaderPreferences.eInkRefreshStyle,
                optionTranslation: {
                  "black": "Black".tl,
                  "white": "White".tl,
                  "whiteThenBlack": "White then black".tl,
                },
                onChanged: () {
                  widget.onChanged?.call("eInkRefreshStyle");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
          ]),
          if (mobile) sectionGap,
          ..._readerGroup(context, [
            SliderSetting.reader(
              title: "Auto page turning interval (gallery)".tl,
              preference: ReaderPreferences.autoPageTurningInterval,
              valueFormatter: (value) => '${value.toInt()} s',
              onChanged: () =>
                  widget.onChanged?.call('autoPageTurningInterval'),
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SelectSetting.reader(
              title: 'Automatic scrolling (continuous and waterfall)'.tl,
              preference: ReaderPreferences.autoScrollStyle,
              optionTranslation: {
                'smooth': 'Smooth scrolling'.tl,
                'stepped': 'Step scrolling'.tl,
              },
              onChanged: () {
                setState(() {});
                widget.onChanged?.call('autoScrollStyle');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            Visibility(
              visible: scrollStyle == 'smooth',
              child: SliderSetting.reader(
                title: "Automatic scroll speed".tl,
                preference: ReaderPreferences.autoScrollSpeed,
                valueFormatter: (value) => '${value.toInt()} px/s',
                onChanged: () => widget.onChanged?.call('autoScrollSpeed'),
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible: scrollStyle == 'stepped',
              child: SliderSetting.reader(
                title: "Scroll steps per second".tl,
                preference: ReaderPreferences.autoScrollFrequency,
                valueFormatter: (value) => '${value.toInt()} /s',
                onChanged: () => widget.onChanged?.call('autoScrollFrequency'),
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible: scrollStyle == 'stepped',
              child: SliderSetting.reader(
                title: "Distance per scroll step".tl,
                preference: ReaderPreferences.autoScrollDistance,
                valueFormatter: (value) => '${value.toInt()} px',
                onChanged: () => widget.onChanged?.call('autoScrollDistance'),
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            SwitchSetting.reader(
              title: 'Continue automatically to the next chapter'.tl,
              preference: ReaderPreferences.autoReadingAcrossChapters,
              onChanged: () =>
                  widget.onChanged?.call('autoReadingAcrossChapters'),
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: 'Skip unavailable images during automatic reading'.tl,
              subtitle:
                  'Skip failed images at the normal pace; wait for loading images before continuing.'
                      .tl,
              preference: ReaderPreferences.autoReadingSkipUnavailableImages,
              onChanged: () {
                setState(() {});
                widget.onChanged?.call('autoReadingSkipUnavailableImages');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            Visibility(
              visible: _value(
                ReaderPreferences.autoReadingSkipUnavailableImages,
              ),
              child: SliderSetting.reader(
                title: 'Wait for loading images (seconds)'.tl,
                preference: ReaderPreferences.autoReadingImageWaitSeconds,
                valueFormatter: (value) => '${value.toInt()} s',
                onChanged: () =>
                    widget.onChanged?.call('autoReadingImageWaitSeconds'),
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            if (App.isMobile)
              SwitchSetting.reader(
                title: 'Keep screen on during automatic reading'.tl,
                preference: ReaderPreferences.autoReadingKeepScreenOn,
                onChanged: () =>
                    widget.onChanged?.call('autoReadingKeepScreenOn'),
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            Visibility(
              visible: gallery,
              child: SliderSetting.reader(
                title:
                    "The number of pic in screen for landscape (Only Gallery Mode)"
                        .tl,
                preference: ReaderPreferences.readerScreenPicNumberForLandscape,
                onChanged: () {
                  setState(() {});
                  widget.onChanged?.call("readerScreenPicNumberForLandscape");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible: gallery,
              child: SliderSetting.reader(
                title:
                    "The number of pic in screen for portrait (Only Gallery Mode)"
                        .tl,
                preference: ReaderPreferences.readerScreenPicNumberForPortrait,
                onChanged: () {
                  widget.onChanged?.call("readerScreenPicNumberForPortrait");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible:
                  gallery &&
                  (_value(ReaderPreferences.readerScreenPicNumberForLandscape) >
                          1 ||
                      _value(
                            ReaderPreferences.readerScreenPicNumberForPortrait,
                          ) >
                          1),
              child: SwitchSetting.reader(
                title: "Show single image on first page".tl,
                preference: ReaderPreferences.showSingleImageOnFirstPage,
                onChanged: () {
                  widget.onChanged?.call("showSingleImageOnFirstPage");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible: _usesMode(
                (mode) =>
                    mode.startsWith('continuous') ||
                    mode.startsWith('waterfall'),
              ),
              child: SliderSetting.reader(
                title: "Mouse scroll speed".tl,
                preference: ReaderPreferences.readerScrollSpeed,
                onChanged: () {
                  widget.onChanged?.call("readerScrollSpeed");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
          ]),
          if (mobile) sectionGap,
          ..._readerGroup(context, [
            SwitchSetting.reader(
              title: 'Double tap to zoom'.tl,
              preference: ReaderPreferences.enableDoubleTapToZoom,
              onChanged: () {
                setState(() {});
                widget.onChanged?.call('enableDoubleTapToZoom');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SelectSetting.reader(
              title: 'Long press action'.tl,
              preference: ReaderPreferences.longPressAction,
              optionTranslation: {
                'zoom': 'Zoom image'.tl,
                'autoReading': 'Start or stop automatic reading'.tl,
                'none': 'No action'.tl,
              },
              onChanged: () {
                setState(() {});
                widget.onChanged?.call('longPressAction');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            Visibility(
              visible: _value(ReaderPreferences.longPressAction) == 'zoom',
              child: SelectSetting.reader(
                title: "Long press zoom position".tl,
                preference: ReaderPreferences.longPressZoomPosition,
                optionTranslation: {
                  "press": "Press position".tl,
                  "center": "Screen center".tl,
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            SwitchSetting.reader(
              title: 'Limit image width'.tl,
              subtitle: 'When using Continuous(Top to Bottom) mode'.tl,
              preference: ReaderPreferences.limitImageWidth,
              onChanged: () {
                widget.onChanged?.call('limitImageWidth');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            Visibility(
              visible: verticalFlow,
              child: SliderSetting.reader(
                title: 'Shrink strip comics (margin per side)'.tl,
                preference: ReaderPreferences.readerSideMargin,
                valueFormatter: (value) => '${value.toInt()}%',
                onChanged: () => widget.onChanged?.call('readerSideMargin'),
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            if (comicId != null &&
                sourceKey != null &&
                widget.editManualCrop != null)
              Visibility(
                visible: verticalFlow,
                child: _comicCropSetting(comicId, sourceKey),
              ),
            Visibility(
              visible: verticalFlow,
              child: SwitchSetting.reader(
                title: 'Split dual pages'.tl,
                subtitle:
                    'Only applies to Continuous and Waterfall (Top to Bottom) modes'
                        .tl,
                preference: ReaderPreferences.splitDualPage,
                onChanged: () {
                  setState(() {});
                  widget.onChanged?.call('splitDualPage');
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            Visibility(
              visible:
                  verticalFlow &&
                  _value(ReaderPreferences.splitDualPage) == true,
              child: SwitchSetting.reader(
                title: 'Swap split dual page order'.tl,
                subtitle:
                    'Turn this on when the split page order does not match the reading direction'
                        .tl,
                preference: ReaderPreferences.splitDualPageInvert,
                onChanged: () {
                  widget.onChanged?.call('splitDualPageInvert');
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            if (App.isAndroid)
              SwitchSetting.reader(
                title: 'Turn page by volume keys'.tl,
                preference: ReaderPreferences.enableTurnPageByVolumeKey,
                onChanged: () {
                  widget.onChanged?.call('enableTurnPageByVolumeKey');
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
          ]),
          if (mobile) sectionGap,
          ..._readerGroup(context, [
            SwitchSetting.reader(
              title: "Display time & battery info in reader".tl,
              preference: ReaderPreferences.enableClockAndBatteryInfoInReader,
              onChanged: () {
                widget.onChanged?.call("enableClockAndBatteryInfoInReader");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: "Show system status bar".tl,
              preference: ReaderPreferences.showSystemStatusBar,
              onChanged: () {
                widget.onChanged?.call("showSystemStatusBar");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SelectSetting.reader(
              title: "Quick collect image".tl,
              preference: ReaderPreferences.quickCollectImage,
              optionTranslation: {
                "No": "Not enable".tl,
                "DoubleTap": "Double Tap".tl,
                "Swipe": "Swipe".tl,
              },
              onChanged: () {
                widget.onChanged?.call("quickCollectImage");
              },
              help:
                  "On the image browsing page, you can quickly collect images by sliding horizontally or vertically according to your reading mode"
                      .tl,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            CallbackSetting(
              title: "Custom Image Processing".tl,
              callback: () => context.to(() => _CustomImageProcessing()),
              actionTitle: "Edit".tl,
            ),
            SliderSetting.reader(
              title: "Number of images preloaded".tl,
              preference: ReaderPreferences.preloadImageCount,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: "Show Page Number".tl,
              preference: ReaderPreferences.showPageNumberInReader,
              onChanged: () {
                widget.onChanged?.call("showPageNumberInReader");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: 'Show image pixel dimensions'.tl,
              preference: ReaderPreferences.showImageDimensions,
              onChanged: () => widget.onChanged?.call('showImageDimensions'),
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SwitchSetting.reader(
              title: "Show Chapter Comments".tl,
              preference: ReaderPreferences.showChapterComments,
              onChanged: _onShowChapterCommentsChanged,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings
                  ? widget.comicSource
                  : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            Visibility(
              visible: _isChapterCommentsAtEndSupported(),
              child: SwitchSetting.reader(
                title: "Show Comments at Chapter End".tl,
                preference: ReaderPreferences.showChapterCommentsAtEnd,
                onChanged: () {
                  widget.onChanged?.call("showChapterCommentsAtEnd");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings
                    ? widget.comicSource
                    : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
          ]),
          if (mobile) sectionGap,
        ],
      ),
    );
  }
}

class _CustomImageProcessing extends StatefulWidget {
  const _CustomImageProcessing();

  @override
  State<_CustomImageProcessing> createState() => __CustomImageProcessingState();
}

class __CustomImageProcessingState
    extends SettingsSaveState<_CustomImageProcessing> {
  var current = '';

  @override
  void initState() {
    super.initState();
    current = GlobalPreferenceStore(
      appdata.settings,
    ).read(ImageProcessingPreferences.script);
  }

  void _saveCode(String value) {
    if (!acceptsSettingsChanges) return;
    current = value;
    saveSetting(
      ImageProcessingPreferences.script.key,
      () => appdata.updateSettings((draft) {
        GlobalPreferenceStore(
          draft,
        ).write(ImageProcessingPreferences.script, value);
      }),
    );
  }

  int resetKey = 0;

  @override
  Widget build(BuildContext context) {
    return protectSettings(
      Scaffold(
        appBar: Appbar(
          title: Text("Custom Image Processing".tl),
          actions: [
            ?settingsSaveError,
            TextButton(
              onPressed: () {
                if (!acceptsSettingsChanges) return;
                _saveCode(defaultCustomImageProcessing);
                resetKey++;
                setState(() {});
              },
              child: Text("Reset".tl),
            ),
          ],
        ),
        body: Column(
          children: [
            SwitchSetting(
              title: "Enable".tl,
              settingKey: ImageProcessingPreferences.enabled.key,
              preference: ImageProcessingPreferences.enabled,
            ),
            Expanded(
              child: Container(
                margin: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: context.colorScheme.outlineVariant),
                ),
                child: SizedBox.expand(
                  child: CodeEditor(
                    key: ValueKey(resetKey),
                    initialValue: current,
                    onChanged: _saveCode,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
