import 'reader_appearance.dart';

import 'dart:async';

import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/components/tv_navigation.dart';

import 'tv_input.dart';

import 'package:venera_next/features/reader/status_info.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/foundation/image_directory_save.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:venera_next/features/reader/progress_bar.dart';
import 'package:venera_next/features/reader/bottom_actions.dart';
import 'package:venera_next/features/reader/top_bar.dart';
import 'package:venera_next/components/message.dart';
import 'package:venera_next/features/reader/sidebar_binding.dart';
import 'package:venera_next/features/history/history_api.dart'
    show ImageFavoriteResult;
import 'package:venera_next/features/reader/image_favorite_controller.dart';
import 'package:venera_next/features/reader/brightness.dart';
import 'package:venera_next/features/reader/auto_reading.dart';
import 'package:venera_next/features/reader/chapter_comments.dart';
import 'package:venera_next/features/reader/comments_controller.dart';
import 'package:venera_next/features/reader/chapter_navigation.dart';
import 'package:venera_next/features/reader/chapter_navigation_button.dart';
import 'package:venera_next/features/reader/chapters.dart';
import 'package:venera_next/features/reader/chapter_menu.dart';
import 'package:venera_next/features/reader/eink_refresh.dart';
import 'package:venera_next/features/reader/eink_refresh_controller.dart';
import 'package:venera_next/features/reader/gesture_port.dart';
import 'package:venera_next/features/reader/menu_lock_control.dart';
import 'package:venera_next/features/reader/image_favorite_swipe.dart';
import 'package:venera_next/features/reader/platform_effects_controller.dart';

import 'shell_data.dart';
import 'chrome_action.dart';
import 'progress_navigation.dart';

import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/reader_preferences.dart';
import 'package:venera_next/foundation/preferences.dart';
import 'package:venera_next/foundation/reader_preference_store.dart';
import 'package:venera_next/features/reader/image_export.dart';
import 'package:venera_next/features/reader/image_export_binding.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/foundation/reader_diagnostics.dart';
import 'package:venera_next/features/reader/settings_effects.dart';
import 'package:venera_next/features/reader/settings_panel.dart';
import 'package:venera_next/features/reader/image_selection.dart';
import 'package:venera_next/features/reader/image_picker.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/reader_menu_lock.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/routing/settings.dart' show ReaderBrightnessSetting;

class ReaderScaffold extends StatefulWidget {
  const ReaderScaffold({
    super.key,
    required this.data,
    required this.progress,
    required this.onExit,
    required this.onFullscreen,
    required this.onToggleAutomaticReading,
    required this.acquireSidebarPause,
    required this.readImagePickContext,
    required this.imageWork,
    required this.orientation,
    required this.onRotate,
    required this.onSystemUiChanged,
    required this.createChapterMenu,
    required this.favoriteChanges,
    required this.createFavoriteQuery,
    required this.createImageFavorite,
    required this.createImageExport,
    required this.createSettings,
    required this.createChapterComments,
    required this.chapterNavigation,
    required this.child,
    this.brightnessSettings,
    this.brightnessChanges,
    this.onDiagnostics,
    this.onRemoteKey,
    this.onCancelRemoteKeys,
    this.readMenuLockPreferences,
    this.saveMenuLockPosition,
    this.markMenuLockHintShown,
  });

  final ReaderShellData data;
  // The application host supplies live values after persistence. Standalone
  // shells keep using their explicit presentation input.
  final ReaderPreferenceStore? brightnessSettings;
  final Listenable? brightnessChanges;
  final ReaderProgressRequest progress;
  final Future<void> Function() onExit;
  final VoidCallback? onFullscreen;
  final bool Function() onToggleAutomaticReading;
  final VoidCallback Function() acquireSidebarPause;
  final ReaderImagePickContext? Function() readImagePickContext;
  final ImageWork imageWork;
  final ReaderOrientation orientation;
  final VoidCallback? onRotate;
  final void Function(bool menuOpen) onSystemUiChanged;
  final ReaderChapterMenuRequest? Function() createChapterMenu;
  final Listenable favoriteChanges;
  final ReaderImageFavoriteQuery? Function() createFavoriteQuery;
  final ReaderImageFavoriteRequest? Function() createImageFavorite;
  final ReaderImageExportRequest? Function() createImageExport;
  final ReaderSettingsRequest? Function() createSettings;
  final ReaderChapterCommentsRequest? Function() createChapterComments;
  final ReaderChapterNavigationAction? chapterNavigation;
  final Widget child;
  final VoidCallback? onDiagnostics;
  final ValueChanged<KeyEvent>? onRemoteKey;
  final VoidCallback? onCancelRemoteKeys;
  final ReaderMenuLockPreferences Function()? readMenuLockPreferences;
  final ReaderMenuLockPositionWriter? saveMenuLockPosition;
  final Future<void> Function()? markMenuLockHintShown;

  @override
  State<ReaderScaffold> createState() => ReaderScaffoldState();
}

class ReaderScaffoldState extends State<ReaderScaffold>
    with SingleTickerProviderStateMixin {
  static const _menuDuration = Duration(milliseconds: 180);
  late final AnimationController _menuMotion;
  late final _topSlide = _menuMotion.drive(
    Tween(begin: const Offset(0, -1), end: Offset.zero),
  );
  late final _bottomSlide = _menuMotion.drive(
    Tween(begin: const Offset(0, 1), end: Offset.zero),
  );

  void _moveMenu() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _menuMotion.value = _isOpen ? 1 : 0;
    } else if (_isOpen) {
      _menuMotion.forward();
    } else {
      _menuMotion.reverse();
    }
    _scheduleChromeGlassUpdate();
  }

  var _brightnessPreview = ReaderBrightnessPreview();
  var _colorPreview = ReaderColorPreview();
  final _reduceChromeGlass = ValueNotifier(false);
  final _chromePointers = <int>{};
  Object? _chromeCover;
  Timer? _restoreChromeGlass;
  bool _scrollingArtwork = false;
  bool _glassUpdateScheduled = false;
  final _bottomChanges = ValueNotifier(0);

  T _readBrightness<T extends Object>(Preference<T> field) =>
      widget.brightnessSettings?.read<T>(field) ??
      widget.data.preferences.read(field);

  bool _isOpen = false;

  bool _isMenuLocked = false;

  final _menuLockKey = GlobalKey<ReaderMenuLockControlState>();

  bool _brightnessPanelOpen = false;

  Widget? _topBar, _brightnessPanel;
  bool? _brightnessPanelUsesPrism;
  Object? _topBarInputs, _bottomActionInputs;
  List<Widget>? _bottomActions;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scrollingArtwork &&
        (!_usesMobileChrome || !prism.LiquidGlassScope.of(context))) {
      _restoreChromeGlass?.cancel();
      _setArtworkScrolling(false);
    }
    if (_sidebarBinding.hasMobileSheet && !_usesMobileChrome) {
      _sidebarBinding.close();
    }
    // Theme, locale and accessibility changes still rebuild the controls.
    _topBar = _brightnessPanel = null;
    _bottomActionInputs = null;
  }

  final EInkRefreshController _eInkRefreshController = EInkRefreshController();

  static const kTopBarHeight = 56.0;

  bool get isOpen => _isOpen;

  bool get _usesMobileChrome =>
      MobileUi.enabledOf(context) &&
      !widget.data.preferences.eInkRefreshEnabled;

  bool get isMenuLocked => _isMenuLocked;

  ReaderGesturePort? _gesturePort;
  ReaderGesturePort? get gestureDetectorState => _gesturePort;
  void onGesturePortChanged(ReaderGesturePort port, bool attached) {
    if (!attached && !identical(_gesturePort, port)) return;
    _gesturePort = attached ? port : null;
    _imageFavoriteSwipe.attach(_gesturePort);
    if (attached && mounted) addDragListener();
  }

  late final _imageFavoriteSwipe = ImageFavoriteSwipeBinding(
    isVertical: () => widget.data.vertical,
    collect: addImageFavorite,
  );

  void addDragListener() {
    if (!mounted) return;
    _imageFavoriteSwipe.setEnabled(widget.data.swipeToCollect);
  }

  @override
  void initState() {
    super.initState();
    _menuMotion = AnimationController(vsync: this, duration: _menuDuration)
      ..addStatusListener((_) => _scheduleChromeGlassUpdate());
    widget.favoriteChanges.addListener(_imageFavoritesChanged);
  }

  @override
  void dispose() {
    _brightnessPreview.dispose();
    _colorPreview.dispose();
    _restoreChromeGlass?.cancel();
    _menuMotion.dispose();
    _reduceChromeGlass.dispose();
    _bottomChanges.dispose();
    widget.favoriteChanges.removeListener(_imageFavoritesChanged);
    unawaited(_favorites.dispose());
    _sidebarBinding.dispose();
    _imageFavoriteSwipe.dispose();
    _gesturePort = null;
    unawaited(_exporter?.dispose());
    _imagePicker.dispose();
    _selectionOverlay.dispose();
    _eInkRefreshController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ReaderScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.favoriteChanges, widget.favoriteChanges)) {
      oldWidget.favoriteChanges.removeListener(_imageFavoritesChanged);
      widget.favoriteChanges.addListener(_imageFavoritesChanged);
      _favorites.invalidate();
    }
    if (oldWidget.data.comicId != widget.data.comicId ||
        oldWidget.data.sourceKey != widget.data.sourceKey ||
        !identical(oldWidget.imageWork, widget.imageWork)) {
      _replaceBrightnessPreview();
      _isMenuLocked = false;
      _gesturePort?.cancelMenuRequests();
    }
    if (_scrollingArtwork &&
        (!widget.data.gallery ||
            oldWidget.progress.identity != widget.progress.identity)) {
      _restoreChromeGlass?.cancel();
      _setArtworkScrolling(false);
    }
    if (_sidebarBinding.hasMobileSheet &&
        widget.data.preferences.eInkRefreshEnabled) {
      _sidebarBinding.close();
    }
    if (oldWidget.data.swipeToCollect != widget.data.swipeToCollect) {
      addDragListener();
    }
    if (!identical(oldWidget.imageWork, widget.imageWork)) {
      unawaited(_favorites.dispose());
      _favorites = _createFavorites();
      unawaited(_exporter?.dispose());
      _exporter = null;
    }
  }

  void _replaceBrightnessPreview() {
    _sidebarBinding.close();
    _brightnessPreview.dispose();
    _brightnessPreview = ReaderBrightnessPreview();
    _colorPreview.dispose();
    _colorPreview = ReaderColorPreview();
    _brightnessPanel = null;
    _topBar = null;
    _bottomActionInputs = null;
  }

  void _applySystemUiMode() {
    widget.onSystemUiChanged(_isOpen);
  }

  void openOrClose() {
    if (!mounted || _isMenuLocked) return;
    setState(() {
      _isOpen = !_isOpen;
      if (!_isOpen) {
        _brightnessPanelOpen = false;
      }
    });
    _moveMenu();
    _applySystemUiMode();
  }

  void lockMenu() {
    if (!mounted || _isMenuLocked) return;
    setState(() {
      _isMenuLocked = true;
      _isOpen = false;
      _brightnessPanelOpen = false;
    });
    _moveMenu();
    _gesturePort?.cancelMenuRequests();
    _sidebarBinding.close();
    _applySystemUiMode();
  }

  void unlockMenu() {
    if (!mounted || !_isMenuLocked) return;
    // A tap accepted while locked must not open a menu after unlocking.
    _gesturePort?.cancelMenuRequests();
    setState(() => _isMenuLocked = false);
  }

  void _toggleMenuFromRemote() {
    if (_isMenuLocked) {
      unlockMenu();
    } else {
      openOrClose();
    }
  }

  void update() {
    if (mounted) setState(() {});
  }

  void requestEInkRefresh() {
    if (!mounted || !widget.data.gallery) {
      return;
    }

    final settings = widget.data.preferences;
    if (!settings.eInkRefreshEnabled) {
      _eInkRefreshController.reset();
      return;
    }
    _eInkRefreshController.onPageChanged(
      interval: settings.eInkRefreshInterval,
      durationMilliseconds: settings.eInkRefreshDuration,
      style: EInkRefreshStyle.fromKey(settings.eInkRefreshStyle),
    );
  }

  void resetEInkRefreshCounter() {
    _eInkRefreshController.reset();
  }

  @override
  Widget build(BuildContext context) {
    final usePrism = _usesMobileChrome;
    final trackGlass = usePrism && prism.LiquidGlassScope.of(context);
    final isOnChapterCommentsPage = widget.data.onCommentsPage;
    final preparing = widget.progress.maxPage == 0;
    final brightnessPanelVisible = _isOpen && _brightnessPanelOpen;
    final menuDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _menuDuration;
    final scaler = MediaQuery.textScalerOf(context);
    final titleScale = [12.0, 16.0, 18.0]
        .map((size) => scaler.scale(size) / size)
        .fold(1.0, (largest, scale) => scale > largest ? scale : largest);
    final topBarHeight = kTopBarHeight * titleScale;
    final showPageInformation =
        !isOnChapterCommentsPage &&
        widget.data.preferences.showPageNumberInReader &&
        widget.progress.maxPage > 0;
    final showStatusInformation =
        !isOnChapterCommentsPage &&
        widget.data.preferences.enableClockAndBatteryInfoInReader;
    // Chapter title/page can wrap into two rows, with status on a third row.
    final informationRows = showPageInformation
        ? (showStatusInformation ? 3 : 2)
        : (showStatusInformation ? 1 : 0);
    var menuLockBottomClearance = informationRows > 0
        ? 25 +
              scaler.scale(14).clamp(14.0, double.infinity) *
                  1.75 *
                  informationRows
        : 0.0;
    if (widget.chapterNavigation?.isCurrent == true &&
        menuLockBottomClearance < 94) {
      menuLockBottomClearance = 94;
    }
    return TvReaderInput(
      menuOpen: !preparing && _isOpen,
      contentInteractive: isOnChapterCommentsPage,
      onToggleMenu: _toggleMenuFromRemote,
      onReadKey: widget.onRemoteKey ?? (_) {},
      onCancelReadKeys: widget.onCancelRemoteKeys ?? () {},
      onExit: widget.onExit,
      child: Stack(
        children: [
          Positioned.fill(
            child: NotificationListener<ScrollNotification>(
              onNotification: trackGlass ? _onArtworkScroll : null,
              child: AbsorbPointer(
                absorbing: widget.data.animating,
                child: ExcludeFocus(
                  excluding:
                      !preparing && _isOpen && TvNavigation.enabledOf(context),
                  child: ReaderColorEffects(
                    comicId: widget.data.comicId,
                    sourceKey: widget.data.sourceKey,
                    preview: _colorPreview,
                    enhanceLines: !isOnChapterCommentsPage,
                    // Record still artwork independently of the toolbar and
                    // the paint filter used by live appearance previews.
                    child: _ReaderArtworkBoundary(
                      isolate: usePrism && _isOpen,
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!isOnChapterCommentsPage)
            Positioned.fill(child: _buildBrightnessOverlay(context)),
          if (!preparing) ...[
            if (!isOnChapterCommentsPage) _buildInformation(),
            _coveredChrome(
              usePrism,
              ReaderChapterNavigationButton(
                action: widget.chapterNavigation,
                usePrism: usePrism,
              ),
              menuBar: false,
            ),
            // Move the already laid out bars as layers. Repositioning them in
            // the Stack would lay out the reader on every animation tick.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: RepaintBoundary(
                child: SlideTransition(
                  position: _topSlide,
                  child: SizedBox(
                    height: topBarHeight + context.padding.top,
                    child: _menuRegion(
                      visible: _isOpen,
                      child: _coveredChrome(
                        usePrism,
                        _buildTop(topBarHeight, usePrism),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: RepaintBoundary(
                child: SlideTransition(
                  position: _bottomSlide,
                  child: _menuRegion(
                    visible: _isOpen,
                    child: _coveredChrome(usePrism, _bindBottom(usePrism)),
                  ),
                ),
              ),
            ),
            if (!usePrism)
              AnimatedPositioned(
                duration: menuDuration,
                curve: Curves.easeOut,
                right: 16 + context.padding.right,
                bottom: brightnessPanelVisible
                    ? ReaderBottomBar.height + context.padding.bottom + 12
                    : -context.height,
                child: _menuRegion(
                  visible: brightnessPanelVisible,
                  child: _buildBrightnessPanel(usePrism),
                ),
              ),
            Positioned.fill(
              child: SettingsSaveScope(
                work: widget.imageWork,
                child: ReaderMenuLockControl(
                  key: _menuLockKey,
                  visible: _isMenuLocked,
                  identity: (
                    widget.data.comicId,
                    widget.data.sourceKey,
                    widget.imageWork,
                  ),
                  onUnlock: unlockMenu,
                  readPreferences: widget.readMenuLockPreferences,
                  savePosition: widget.saveMenuLockPosition,
                  markHintShown: widget.markMenuLockHintShown,
                  bottomClearance: menuLockBottomClearance,
                ),
              ),
            ),
          ],
          Positioned.fill(
            child: EInkRefreshOverlay(controller: _eInkRefreshController),
          ),
        ],
      ),
    );
  }

  Widget _menuRegion({required bool visible, required Widget child}) =>
      TickerMode(
        enabled: visible,
        child: ExcludeFocus(
          excluding: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: IgnorePointer(ignoring: !visible, child: child),
          ),
        ),
      );

  bool _onArtworkScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics is! PageMetrics) {
      return false;
    }
    switch (notification) {
      case ScrollStartNotification():
        _restoreChromeGlass?.cancel();
        _setArtworkScrolling(true);
      case ScrollEndNotification() when _scrollingArtwork && _isOpen:
        _restoreChromeGlass?.cancel();
        // Repeated volume turns can stop and start the viewport between
        // inputs. Restore the glass once instead of swapping at every stop.
        _restoreChromeGlass = Timer(
          const Duration(milliseconds: 80),
          () => _setArtworkScrolling(false),
        );
      case ScrollEndNotification():
        _setArtworkScrolling(false);
    }
    return false;
  }

  void _setArtworkScrolling(bool scrolling) {
    if (_scrollingArtwork == scrolling) return;
    _scrollingArtwork = scrolling;
    _scheduleChromeGlassUpdate();
  }

  bool get _wantsReducedChromeGlass =>
      _chromeCover != null ||
      _menuMotion.isAnimating ||
      (_isOpen && _scrollingArtwork);

  void _scheduleChromeGlassUpdate() {
    if (_glassUpdateScheduled ||
        _chromePointers.isNotEmpty ||
        _reduceChromeGlass.value == _wantsReducedChromeGlass) {
      return;
    }
    _glassUpdateScheduled = true;
    // Scroll notifications can arrive during layout. Resolve the material
    // after the current synchronous input or frame has finished.
    scheduleMicrotask(() {
      _glassUpdateScheduled = false;
      if (mounted && _chromePointers.isEmpty) _updateChromeGlass();
    });
  }

  void _updateChromeGlass() {
    _reduceChromeGlass.value = _wantsReducedChromeGlass;
  }

  void _endChromePointer(PointerEvent event) {
    _chromePointers.remove(event.pointer);
    if (_chromePointers.isEmpty) _scheduleChromeGlassUpdate();
  }

  Widget _coveredChrome(bool usePrism, Widget child, {bool menuBar = true}) {
    if (!usePrism) return child;
    final scoped = ValueListenableBuilder(
      valueListenable: _reduceChromeGlass,
      child: child,
      builder: (context, reduce, child) => prism.LiquidGlassScope(
        // The same controls keep their tonal fill while the artwork moves or
        // a modal covers them. A settled page resumes live refraction.
        enabled:
            !reduce &&
            (!menuBar || _isOpen) &&
            prism.LiquidGlassScope.of(context),
        quality: prism.LiquidGlassScope.qualityOf(context),
        child: child!,
      ),
    );
    if (!menuBar) return scoped;
    return Listener(
      // Changing Prism's material can replace its internal press recognizer.
      // Let any toolbar interaction finish before changing the material.
      onPointerDown: (event) => _chromePointers.add(event.pointer),
      onPointerUp: _endChromePointer,
      onPointerCancel: _endChromePointer,
      child: RepaintBoundary(child: scoped),
    );
  }

  Widget _buildBrightnessOverlay(BuildContext context) {
    Widget committed(BuildContext context, Widget? _) {
      final enabled = _readBrightness(
        ReaderPreferences.readerBrightnessEnabled,
      );
      final brightness = _readBrightness(ReaderPreferences.readerBrightness);
      final preview = _brightnessPreview;
      return ListenableBuilder(
        listenable: preview,
        builder: (_, _) => ReaderBrightnessOverlay(
          enabled: preview.enabled ?? enabled,
          brightness: preview.brightness ?? brightness,
        ),
      );
    }

    final changes = widget.brightnessChanges;
    return changes == null
        ? committed(context, null)
        : ListenableBuilder(listenable: changes, builder: committed);
  }

  Widget _buildTop(double toolbarHeight, bool usePrism) {
    final showComments = shouldShowChapterComments();
    final inputs = (
      widget.data.title,
      widget.data.chapterTitle,
      showComments,
      usePrism,
      toolbarHeight,
      widget.imageWork,
      widget.onDiagnostics != null,
    );
    if (_topBar != null && _topBarInputs == inputs) return _topBar!;
    _topBarInputs = inputs;
    final diagnostics = widget.onDiagnostics != null
        ? widget.imageWork.diagnostics
        : null;
    void openDiagnostics() {
      if (_isOpen) openOrClose();
      widget.onDiagnostics?.call();
    }

    Widget diagnosticAction() => ListenableBuilder(
      listenable: diagnostics!,
      builder: (_, _) => ReaderChromeAction(
        usePrism: usePrism,
        label: diagnostics.isRecording
            ? 'Stop and review'.tl
            : 'Reading diagnostics'.tl,
        icon: Icon(
          diagnostics.isRecording ? Icons.stop_circle_outlined : Icons.speed,
        ),
        onPressed: openDiagnostics,
      ),
    );
    Widget commentAction() => ReaderChromeAction(
      usePrism: usePrism,
      label: 'Chapter Comments'.tl,
      icon: const Icon(Icons.comment),
      onPressed: openChapterComments,
    );
    return _topBar = ReaderTopBar(
      key: ValueKey((
        widget.data.comicId,
        widget.data.sourceKey,
        widget.imageWork,
      )),
      usePrism: usePrism,
      toolbarHeight: toolbarHeight,
      title: widget.data.title,
      chapterTitle: widget.data.chapterTitle,
      onBack: () => unawaited(widget.onExit()),
      leadingActions: [if (usePrism && diagnostics != null) diagnosticAction()],
      trailingAccessory: usePrism && showComments ? commentAction() : null,
      actions: [
        if (!usePrism && diagnostics != null) diagnosticAction(),
        if (!usePrism && showComments) commentAction(),
        ReaderChromeAction(
          key: const ValueKey('reader-menu-lock'),
          usePrism: usePrism,
          label: 'Lock reader menu'.tl,
          icon: const Icon(Icons.lock_outline),
          onPressed: lockMenu,
        ),
        ReaderChromeAction(
          usePrism: usePrism,
          label: "Settings".tl,
          icon: const Icon(Icons.settings),
          onPressed: openSetting,
        ),
      ],
    );
  }

  late var _favorites = _createFavorites();

  ReaderImageFavoriteController
  _createFavorites() => ReaderImageFavoriteController(
    work: widget.imageWork,
    onChanged: () {
      if (!mounted) return;
      // Rebind invalidated reads on the next shell build, including while
      // closed. Results and collection activity only affect the bottom bar.
      if (_favorites.status == ReaderImageFavoriteStatus.unavailable) {
        update();
      } else if (isOpen) {
        _bottomChanges.value++;
      }
    },
    cancelSelection: _selectionOverlay.cancel,
    onUnsupported: () => showToast(
      message: 'Local comic collection is not supported at present'.tl,
      context: context,
    ),
    onResult: (result) => showToast(
      message: switch (result) {
        ImageFavoriteResult.protectedCover =>
          'The cover cannot be uncollected here'.tl,
        ImageFavoriteResult.chapterOrderChanged =>
          'The chapter order of the comic may have changed, temporarily not supported for collection'
              .tl,
        ImageFavoriteResult.collected => 'Successfully collected'.tl,
        ImageFavoriteResult.uncollected => 'Uncollected the image'.tl,
      },
      context: context,
      seconds: 1,
    ),
    onError: (error, stack) {
      Log.error('Image Favorite', error, stack);
      showToast(message: error.toString(), context: context, seconds: 1);
    },
  );

  void _imageFavoritesChanged() => _favorites.invalidate();

  void addImageFavorite() =>
      unawaited(_favorites.collect(widget.createImageFavorite(), _pickImage));

  Future<int?> _pickImage() async {
    final selection = await _imagePicker.pick();
    return selection != null &&
            selection.isCurrent(widget.readImagePickContext())
        ? selection.index
        : null;
  }

  Widget _bindBottom(bool usePrism) {
    _favorites.bind(widget.createFavoriteQuery());
    // ModalRoute lookups for the shortcut must not subscribe the whole reader
    // shell to the covering route. This anchor is above Prism's press panes.
    return ListenableBuilder(
      listenable: _bottomChanges,
      builder: (origin, _) =>
          _buildBottom(usePrism, usePrism ? origin : context),
    );
  }

  Widget _buildBottom(bool usePrism, BuildContext origin) {
    final progress = widget.progress;
    final toggleAutomaticReading = widget.onToggleAutomaticReading;
    final work = widget.imageWork;
    final displayPage = progress.maxPage > 0
        ? progress.page.clamp(1, progress.maxPage)
        : null;
    final text = displayPage == null
        ? null
        : widget.data.hasChapters
        ? 'E${progress.chapter} : P$displayPage'
        : 'P$displayPage';
    String edgeLabel(int direction) {
      final target = progress.chapter + direction;
      if (target >= 1 && target <= progress.maxChapter) {
        return direction < 0 ? 'Previous chapter'.tl : 'Next chapter'.tl;
      }
      return 'Page @page'.tlParams({
        'page': direction < 0 ? '1' : '${progress.maxPage}',
      });
    }

    final brightnessEnabled =
        _brightnessPreview.enabled ??
        _readBrightness(ReaderPreferences.readerBrightnessEnabled);
    final actionInputs = (
      usePrism,
      origin,
      widget.imageWork,
      Theme.of(context).colorScheme,
      Localizations.localeOf(context),
      _favorites.status,
      _favorites.collecting,
      _favorites.canCollect,
      widget.onFullscreen,
      widget.onRotate,
      widget.orientation,
      brightnessEnabled,
      widget.data.automaticReading,
      widget.data.hasChapters,
      widget.onToggleAutomaticReading,
    );
    if (_bottomActions == null || _bottomActionInputs != actionInputs) {
      _bottomActionInputs = actionInputs;
      _bottomActions = buildReaderBottomActions(
        context,
        usePrism: usePrism,
        imageFavoriteStatus: _favorites.status,
        imageCollecting: _favorites.collecting,
        onCollect: _favorites.canCollect ? addImageFavorite : null,
        onRetryImageStatus: _favorites.retry,
        onFullscreen: widget.onFullscreen,
        orientation: widget.orientation,
        onRotate: widget.onRotate,
        brightnessEnabled: brightnessEnabled,
        onBrightness: () => _openOrTogglePictureAdjustment(origin),
        automaticReading: ReaderAutomaticReadingAction(
          tooltip: switch (widget.data.automaticReading) {
            AutoReadingStatus.waiting =>
              'Automatic reading is waiting for content'.tl,
            AutoReadingStatus.paused => 'Automatic reading is paused'.tl,
            _ => 'Start or stop automatic reading'.tl,
          },
          active: widget.data.automaticReadingActive,
          playing: widget.data.automaticReadingActive,
          onPressed: () {
            if (!mounted || !identical(widget.imageWork, work)) return;
            final active = toggleAutomaticReading();
            if (mounted && active && isOpen) openOrClose();
            update();
          },
        ),
        onChapters: widget.data.hasChapters ? openChapterDrawer : null,
        onSave: saveCurrentImage,
        onSaveAs: ImageDirectorySaver.supported ? saveCurrentImageAs : null,
        onShare: share,
      );
    }

    return ReaderBottomBar(
      key: ValueKey((
        widget.data.comicId,
        widget.data.sourceKey,
        widget.imageWork,
      )),
      usePrism: usePrism,
      label: text,
      actions: _bottomActions!,
      page: progress.page,
      maxPage: progress.maxPage,
      reversed: progress.reversed,
      isOpen: isOpen,
      progressIdentity: progress.identity,
      onPageChanged: progress.selectPage,
      onPrevious: progress.previous,
      onNext: progress.next,
      previousTooltip: edgeLabel(progress.reversed ? 1 : -1),
      nextTooltip: edgeLabel(progress.reversed ? -1 : 1),
    );
  }

  void _openOrTogglePictureAdjustment(BuildContext origin) {
    if (!mounted || !origin.mounted || !_isOpen || _isMenuLocked) return;
    if (!_usesMobileChrome) {
      setState(() => _brightnessPanelOpen = !_brightnessPanelOpen);
      return;
    }
    final preview = _brightnessPreview;
    _sidebarBinding.show(
      origin,
      _buildBrightnessPanel(true),
      useMobileSheet: true,
      isRequestCurrent: () =>
          mounted &&
          _isOpen &&
          identical(_brightnessPreview, preview) &&
          _usesMobileChrome,
    );
  }

  Widget _buildBrightnessPanel(bool usePrism) {
    if (_brightnessPanelUsesPrism != usePrism) {
      _brightnessPanelUsesPrism = usePrism;
      _brightnessPanel = null;
    }
    final target = _brightnessPreview;
    return _brightnessPanel ??= SettingsSaveScope(
      work: widget.imageWork,
      child: ReaderBrightnessSetting(
        comicId: widget.data.comicId,
        sourceKey: widget.data.sourceKey,
        preview: _brightnessPreview,
        colorPreview: _colorPreview,
        panel: true,
        usePrism: usePrism,
        onChanged: (key) {
          if (mounted && identical(target, _brightnessPreview)) {
            _onSettingChanged(key);
          }
        },
      ),
    );
  }

  Widget _buildInformation() {
    final preferences = widget.data.preferences;
    final progress = widget.progress;
    final showPage = preferences.showPageNumberInReader && progress.maxPage > 0;
    final showStatus = preferences.enableClockAndBatteryInfoInReader;
    if (!showPage && !showStatus) return const SizedBox.shrink();
    final padding = context.padding;
    return Positioned(
      bottom: 13 + padding.bottom,
      left: 25 + padding.left,
      right: 25 + padding.right,
      child: IgnorePointer(
        child: OverflowBar(
          alignment: showPage
              ? MainAxisAlignment.spaceBetween
              : MainAxisAlignment.end,
          spacing: 12,
          overflowSpacing: 4,
          overflowAlignment: OverflowBarAlignment.end,
          children: [
            if (showPage)
              ReaderPageInfo(
                page: progress.page,
                maxPage: progress.maxPage,
                chapterTitle: widget.data.hasChapters
                    ? widget.data.chapterTitle ?? 'E${progress.chapter}'
                    : null,
              ),
            if (showStatus)
              const ReaderStatusInfo(
                key: ValueKey('reader-status-information'),
              ),
          ],
        ),
      ),
    );
  }

  void openChapterDrawer() {
    if (!mounted || _isMenuLocked) return;
    final request = widget.createChapterMenu();
    if (request == null) return;
    ReaderSidebarHandle? handle;
    handle = _sidebarBinding.show(
      context,
      ReaderChaptersView(
        data: request.data,
        usePrism: _usesMobileChrome,
        onSelect: (chapter) {
          if (handle?.isCurrent != true) return;
          request.select(chapter);
          handle?.close();
        },
        onClose: () => handle?.close(),
      ),
      styleMobilePanel: _usesMobileChrome,
    );
  }

  ReaderImageExportBinding? _exporter;
  ReaderImageExportBinding get _imageExporter =>
      _exporter ??= ReaderImageExportBinding(
        context: context,
        work: widget.imageWork,
        cancelSelection: _selectionOverlay.cancel,
        createRequest: () => widget.createImageExport(),
        pick: _pickImage,
      );

  void saveCurrentImage() => unawaited(_imageExporter.export(sharing: false));

  void saveCurrentImageAs() =>
      unawaited(_imageExporter.export(sharing: false, chooseLocation: true));
  void share() => unawaited(_imageExporter.export(sharing: true));

  void openSetting() {
    if (!mounted || _isMenuLocked) return;
    widget.imageWork.diagnostics?.stop(ReaderDiagnosticStop.interrupted);
    final request = widget.createSettings();
    if (request == null || !request.isCurrent()) return;
    final work = widget.imageWork;
    bool isCurrent() =>
        mounted && identical(widget.imageWork, work) && request.isCurrent();
    if (_brightnessPanelOpen) setState(() => _brightnessPanelOpen = false);
    _sidebarBinding.show(
      context,
      ReaderSettingsPanel(
        request: request,
        work: work,
        useMobileSurface: _usesMobileChrome,
        isCurrent: isCurrent,
        onChanged: (key) {
          if (isCurrent()) {
            request.apply(key, applyShellEffect: _applyShellEffect);
          }
        },
        brightnessPreview: _brightnessPreview,
        colorPreview: _colorPreview,
        configureMenuLock: () {
          if (isCurrent()) _menuLockKey.currentState?.openPositionPanel();
        },
      ),
      width: 400,
      styleMobilePanel: _usesMobileChrome,
      mobileBackgroundColor: ReaderSettingsPanel.background,
      presentBeforeNextFrame: true,
      coverChrome: _usesMobileChrome,
      isRequestCurrent: isCurrent,
    );
  }

  void _onSettingChanged(String key) {
    if (!mounted) return;
    widget.createSettings()?.apply(key, applyShellEffect: _applyShellEffect);
  }

  void _applyShellEffect(ReaderSettingEffect effect) {
    if (!mounted) return;
    switch (effect) {
      case ReaderSettingEffect.rebindImageGesture:
        addDragListener();
      case ReaderSettingEffect.resetEInk:
        resetEInkRefreshCounter();
      case ReaderSettingEffect.updateSystemUi:
        _applySystemUiMode();
      case ReaderSettingEffect.rebuildShell:
        update();
      default:
        throw ArgumentError.value(effect, 'effect', 'Not a shell effect');
    }
  }

  late final _sidebarBinding = ReaderSidebarBinding(
    canOpen: () => mounted && !_isMenuLocked,
    acquireInteraction: () {
      final releasePause = widget.acquireSidebarPause();
      final gesture = gestureDetectorState;
      gesture?.ignoreNextTap();
      return () {
        try {
          releasePause();
        } finally {
          gesture?.clearIgnoreNextTap();
        }
      };
    },
    coverReaderChrome: () {
      final token = _chromeCover = Object();
      _updateChromeGlass();
      return () {
        if (mounted && identical(_chromeCover, token)) {
          _chromeCover = null;
          _updateChromeGlass();
        }
      };
    },
    onError: (error, stack) {
      Log.error('Reader', 'Failed to open sidebar: $error', stack);
      if (mounted) context.showMessage(message: error.toString());
    },
  );

  bool shouldShowChapterComments() {
    return widget.createChapterComments() != null;
  }

  void openChapterComments() {
    if (!mounted || _isMenuLocked) return;
    final request = widget.createChapterComments();
    if (request == null || !request.isCurrent()) return;
    ReaderSidebarHandle? handle;
    handle = _sidebarBinding.show(
      context,
      ChapterCommentsPage(
        request: request,
        usePrism: _usesMobileChrome,
        work: widget.imageWork,
        onRetired: () => handle?.close(),
      ),
      width: 500,
      styleMobilePanel: _usesMobileChrome,
      isRequestCurrent: request.isCurrent,
    );
  }

  late final _imagePicker = ReaderImagePicker(
    current: () => mounted ? widget.readImagePickContext() : null,
    selectPosition: _showSelectImageOverlay,
  );

  final _selectionOverlay = ReaderImageSelectionOverlay();

  Future<Offset?> _showSelectImageOverlay() {
    if (_isOpen) openOrClose();
    return _selectionOverlay.show(context, useMobileSurface: _usesMobileChrome);
  }
}

/// Keep one render/element identity when crossing the compact breakpoint or
/// switching to e-ink; only compact Prism needs the extra compositing layer.
class _ReaderArtworkBoundary extends SingleChildRenderObjectWidget {
  const _ReaderArtworkBoundary({required this.isolate, required super.child});

  final bool isolate;

  @override
  _RenderReaderArtworkBoundary createRenderObject(BuildContext context) =>
      _RenderReaderArtworkBoundary(isolate);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReaderArtworkBoundary renderObject,
  ) => renderObject.isolate = isolate;
}

class _RenderReaderArtworkBoundary extends RenderProxyBox {
  _RenderReaderArtworkBoundary(this._isolate);
  bool _isolate;

  @override
  bool get isRepaintBoundary => _isolate;

  set isolate(bool value) {
    if (_isolate == value) return;
    _isolate = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }
}
