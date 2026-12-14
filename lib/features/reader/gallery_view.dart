import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:venera_next/components/loading.dart';
import 'package:venera_next/features/reader/image_downloads.dart';
import 'package:venera_next/features/reader/image_precache.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/features/reader/comic_image.dart';
import 'package:venera_next/features/reader/auto_reading.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/image_provider/reader_image.dart';
import 'package:venera_next/foundation/reader_diagnostics.dart';

import 'gallery_data.dart';
import 'gallery_display_image.dart';
import 'page_raster_cache.dart';
import 'reader_appearance.dart';
import 'image_cache_policy.dart';
import 'display_image_provider.dart';
import 'image_dimensions.dart';
import 'image_position.dart';
import 'image_read.dart';
import 'reader_controller.dart';
import 'preparation_frame.dart';
import 'reader_viewport.dart';

class ReaderGalleryView extends StatefulWidget {
  const ReaderGalleryView({
    super.key,
    required this.data,
    required this.imageWork,
    required this.navigation,
    required this.onViewportChanged,
    required this.onReady,
    required this.onPageReported,
    required this.onChapterChanged,
    required this.onCollectImage,
    required this.readerSize,
    required this.readImage,
    this.commentsBuilder,
    this.onExit,
  });

  final ReaderGalleryData data;
  final ImageWork imageWork;
  final ReaderController navigation;
  final void Function(ReaderImageViewController viewport, bool attached)
  onViewportChanged;
  final VoidCallback onReady;
  final void Function(bool comments, bool refreshEInk) onPageReported;
  final VoidCallback onChapterChanged;
  final VoidCallback onCollectImage;
  final Size Function() readerSize;
  final Future<Uint8List?> Function(ReaderImageAddress image) readImage;
  final WidgetBuilder? commentsBuilder;
  final VoidCallback? onExit;

  @override
  State<ReaderGalleryView> createState() => GalleryModeState();
}

class GalleryModeState extends State<ReaderGalleryView>
    implements
        ReaderImageViewController,
        ReaderPreparedViewport,
        AutoReadingViewport,
        AutoReadingImageViewport {
  late var _imageDownloads = ReaderImageDownloads(work: widget.imageWork);
  late var _rasters = ReaderPageRasterCache(widget.imageWork);
  ColorFilter? _filter;
  bool _previewing = false;
  Size _viewport = Size.zero;
  double _pixelRatio = 1;

  ReaderPageRasterCache get pageRasters => _rasters;

  @override
  bool get displayingPreparedPage =>
      !_disposed &&
      controller.hasClients &&
      !controller.position.isScrollingNotifier.value &&
      controller.page == page &&
      _rasters.showing(page);

  void _prepareNeighbor(Object frame, ImageInfo info) {
    if (!mounted ||
        _disposed ||
        _previewing ||
        data.layout.imagesPerPage != 1 ||
        data.decodePixelBudget != null ||
        data.showImageDimensions) {
      return;
    }
    // Commands request the look-ahead window before the first animation
    // tick. Keep decoding, but don't submit a speculative offscreen raster
    // alongside that first displacement. The accepted selection revisits
    // cached frames. Visible misses prepare directly in GalleryDisplayImage.
    final target = navigation.state.pendingPage;
    if (target != null && target != page) return;
    final key = _rasters.keyFor(
      frame,
      info.image,
      _viewport,
      _pixelRatio,
      _filter,
    );
    if (key != null) _rasters.prepare(key, info.image);
  }

  late var _imagePrecache = ReaderImagePrecache(
    work: widget.imageWork,
    maximumConcurrent: 2,
  );
  VoidCallback? _removePrecacheResume;
  ImageConfiguration? _precacheConfiguration;
  late final _activePage = ValueNotifier(page);
  double? _lastScrollPage;
  int _precacheDirection = 1;

  late PageController controller;

  ReaderGalleryData get data => widget.data;
  ReaderController get navigation => widget.navigation;
  int get page => navigation.state.page;
  int get preCacheCount => data.preloadCount;
  final photoViewControllers = <int, PhotoViewController>{};
  int get totalPages => data.totalPages;
  bool isChapterCommentsPage(int pageIndex) => data.isCommentsPage(pageIndex);

  // Preserve the legacy gallery contract: image processing receives the current
  // display page, including for prefetch, rather than the source image index.
  ReaderImageProvider _imageProvider(String key) => ReaderImageProvider(
    key,
    data.sourceKey,
    data.comicId,
    data.chapterId,
    page,
    diagnostics: widget.imageWork.diagnostics,
    decodePixelBudget: data.decodePixelBudget,
  );

  ReaderDisplayImageProvider _displayImage(String key) =>
      ReaderDisplayImageProvider(_imageProvider(key), widget.imageWork);

  final imageStates = <State<ComicImage>, int>{};
  final _singleImageStates = <int, AutoReadingImageState>{};

  bool isLongPressing = false;
  bool _disposed = false;
  PhotoViewController? _longPressController;

  int fingers = 0;

  @override
  void initState() {
    super.initState();
    controller = PageController(initialPage: page);
    controller.addListener(_onScroll);
    _imagePrecache.onStaticFrame = _prepareNeighbor;
    _bindPrecacheResume();
    ReaderImageCachePolicy.precacheMode.addListener(_refreshPrecache);
    widget.onViewportChanged(this, true);
    Future.microtask(() {
      if (mounted) widget.onReady();
    });
  }

  void _bindPrecacheResume() {
    _removePrecacheResume?.call();
    _removePrecacheResume = widget.imageWork.addResumeListener(
      _refreshPrecache,
    );
  }

  void _refreshPrecache() {
    _lastPrecache = null;
    _imageDownloads.replaceWindow(const []);
    if (mounted && !_disposed) _schedulePrecache(page);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = ReaderPageColors.maybeOf(context);
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    if (_viewport != size ||
        _pixelRatio != dpr ||
        (colors?.previewing != true &&
            (colors?.filter != _filter || _previewing))) {
      _rasters.clear();
      _lastPrecache = null;
    }
    _viewport = size;
    _pixelRatio = dpr;
    _filter = colors?.filter;
    _previewing = colors?.previewing == true;
    _precacheConfiguration = createLocalImageConfiguration(context);
    _schedulePrecache(page);
  }

  @override
  void didUpdateWidget(covariant ReaderGalleryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data.content, data.content) ||
        !identical(oldWidget.imageWork, widget.imageWork)) {
      _singleImageStates.clear();
      _rasters.clear();
      _requestedPrecachePage = null;
    }
    if (!identical(oldWidget.imageWork, widget.imageWork)) {
      unawaited(_imageDownloads.dispose());
      unawaited(_imagePrecache.dispose());
      _rasters.dispose();
      _rasters = ReaderPageRasterCache(widget.imageWork);
      _imageDownloads = ReaderImageDownloads(work: widget.imageWork);
      _imagePrecache = ReaderImagePrecache(
        work: widget.imageWork,
        maximumConcurrent: 2,
      );
      _imagePrecache.onStaticFrame = _prepareNeighbor;
      _bindPrecacheResume();
    }
    if (oldWidget.onViewportChanged != widget.onViewportChanged) {
      oldWidget.onViewportChanged(this, false);
      widget.onViewportChanged(this, true);
    }
    _schedulePrecache(page);
  }

  @override
  void dispose() {
    _disposed = true;
    _removePrecacheResume?.call();
    ReaderImageCachePolicy.precacheMode.removeListener(_refreshPrecache);
    _longPressController = null;
    widget.onViewportChanged(this, false);
    keyRepeatTimer?.cancel();
    controller.dispose();
    _activePage.dispose();
    _rasters.dispose();
    unawaited(_imagePrecache.dispose());
    unawaited(_imageDownloads.dispose());
    super.dispose();
  }

  @override
  bool get autoReadingReady =>
      autoReadingImages.state == AutoReadingImageState.ready;

  @override
  AutoReadingImageReadiness get autoReadingImages {
    final identity = (data.content, widget.imageWork, page);
    AutoReadingImageReadiness result(AutoReadingImageState state) =>
        AutoReadingImageReadiness(state, identity);
    if (_disposed ||
        !mounted ||
        !controller.hasClients ||
        fingers > 0 ||
        isLongPressing ||
        controller.position.isScrollingNotifier.value) {
      return result(AutoReadingImageState.blocked);
    }
    if (data.isCommentsPage(page)) return result(AutoReadingImageState.ready);
    final photo = photoViewControllers[page];
    final initialScale = photo?.getInitialScale?.call();
    if (initialScale != null &&
        ((photo?.scale ?? initialScale) - initialScale).abs() > 0.01) {
      return result(AutoReadingImageState.blocked);
    }
    final (start, end) = getPageImagesRange(page);
    if (end - start == 1) {
      final observed = data.showImageDimensions || data.observeImageReadiness;
      return result(
        observed
            ? _singleImageStates[page] ?? AutoReadingImageState.loading
            : initialScale == null
            ? AutoReadingImageState.loading
            : AutoReadingImageState.ready,
      );
    }
    final visible = imageStates.entries
        .where((entry) => entry.value >= start && entry.value < end)
        .map((entry) => entry.key)
        .whereType<ComicImageState>()
        .where((image) => image.visibleInReader)
        .toList();
    return result(
      combineAutoReadingImageStates(
        visible.map((image) => image.autoReadingImageState),
      ),
    );
  }

  @override
  AutoReadingStep autoScroll(
    double distance, {
    required bool acrossChapters,
    bool skipUnavailableImages = false,
  }) => AutoReadingStep.finished;

  /// Get the range of images for the given page. [page] is 1-based.
  (int start, int end) getPageImagesRange(int page) =>
      data.layout.imageRange(page, data.images.length);

  /// Get the image indices for current page. Returns null if no images.
  /// Returns a single index if only one image, or a range if multiple images.
  @override
  (int, int)? get currentImageRange {
    if (data.images.isEmpty) {
      return null;
    }
    var (startIndex, endIndex) = getPageImagesRange(page);
    return (startIndex, endIndex);
  }

  Object? _lastPrecache;
  bool _precacheScheduled = false;
  int? _scheduledPrecachePage;

  void _schedulePrecache(int target) {
    if (_disposed || !mounted) return;
    _scheduledPrecachePage = target;
    if (!ReaderImageCachePolicy.allowActivePrecache) {
      // Memory pressure still cancels speculative work immediately.
      _scheduledPrecachePage = null;
      cache(target);
      return;
    }
    if (_precacheScheduled) return;
    _precacheScheduled = true;
    _recordNavigation(
      ReaderDiagnosticNavigationPhase.precacheScheduled,
      target,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _precacheScheduled = false;
      final requested = _scheduledPrecachePage;
      _scheduledPrecachePage = null;
      if (_disposed || !mounted || requested == null) return;
      // Intermediate PageView positions must not replace a command's target.
      cache(navigation.state.pendingPage ?? requested);
    });
    // Resume can arrive while the viewport is idle, without a scheduled frame.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onScroll() {
    if (_disposed || !mounted || !controller.hasClients) return;
    final position = controller.position;
    if (!position.hasContentDimensions) return;
    final value = controller.page;
    if (value == null) return;
    final delta = value - (_lastScrollPage ?? page.toDouble());
    _lastScrollPage = value;
    // A released drag can spring back towards the selected page. Reversing
    // the window here would evict the next fitted page just before another
    // forward drag. Keep both visible pages and the user's look-ahead until
    // the snap finishes. A finger, a command or a crossing still takes over.
    final offset = (value - page) * _precacheDirection;
    if (preCacheCount > 0 &&
        fingers == 0 &&
        navigation.state.pendingPage == null &&
        _requestedPrecachePage == page + _precacheDirection &&
        delta * _precacheDirection < 0 &&
        offset >= 0 &&
        offset < 1) {
      if (value == page) _notePageRequest(page, _precacheDirection);
      return;
    }
    if (delta.abs() < .0001) return;
    // Page coordinates already account for horizontal RTL and vertical mode.
    _notePageRequest(
      delta > 0 ? value.ceil() : value.floor(),
      delta.sign.toInt(),
    );
  }

  int? _requestedPrecachePage;

  void _recordNavigation(ReaderDiagnosticNavigationPhase phase, int target) {
    final diagnostics = widget.imageWork.diagnostics;
    if (diagnostics == null || !diagnostics.isRecording) return;
    diagnostics.recordNavigation(
      phase: phase,
      page: page,
      target: target,
      pendingPage: navigation.state.pendingPage,
      position: controller.hasClients ? controller.page : null,
    );
  }

  void _notePageRequest(int target, int direction) {
    if (target < 1 || target > totalPages) return;
    if (_precacheDirection == direction && target == _requestedPrecachePage) {
      return;
    }
    _requestedPrecachePage = target;
    _recordNavigation(ReaderDiagnosticNavigationPhase.requested, target);
    widget.imageWork.diagnostics?.recordPageTurn(
      phase: ReaderDiagnosticPagePhase.requested,
      direction: direction,
      distance: (target - _activePage.value).abs(),
    );
    _precacheDirection = direction;
    // Schedule from intent, before PageView crosses its selection threshold.
    // Only the frame-end callback constructs/replaces the look-ahead window.
    _schedulePrecache(target);
  }

  void cache(int startPage) {
    final configuration = _precacheConfiguration;
    if (_disposed || !mounted || configuration == null) return;
    final mode = ReaderImageCachePolicy.precacheMode.value;
    if (mode == ReaderPrecacheMode.off) {
      _lastPrecache = null;
      widget.imageWork.diagnostics?.recordPrecacheWindow(
        allowed: false,
        candidates: 0,
        concurrencyLimit: _imagePrecache.concurrencyLimit,
      );
      _imagePrecache.replace(const [], ImageConfiguration.empty);
      _imageDownloads.replaceWindow(const []);
      return;
    }
    final identity = (
      widget.imageWork,
      data.content,
      data.layout.imagesPerPage,
      data.layout.singleImageOnFirstPage,
      data.decodePixelBudget,
      totalPages,
      data.commentsAtEnd,
      data.sourceKey,
      data.comicId,
      data.chapterId,
      configuration,
      page,
      startPage,
      preCacheCount,
      _precacheDirection,
    );
    if (_lastPrecache == identity) return;
    _lastPrecache = identity;
    _recordNavigation(
      ReaderDiagnosticNavigationPhase.precacheStarted,
      startPage,
    );
    final decoded = <ReaderImageProvider>[];
    final retained = <ReaderImageProvider>[];
    void addPage(
      int target,
      List<ReaderImageProvider> images, {
      bool firstOnly = false,
    }) {
      if (target < 1 || target > totalPages || isChapterCommentsPage(target)) {
        return;
      }
      final (start, end) = getPageImagesRange(target);
      for (var i = start; i < end; i++) {
        images.add(_imageProvider(data.images[i]));
        if (firstOnly) break;
      }
    }

    // Keep a pending incoming/current image subscribed across the handoff.
    // Releasing it before PageView builds its consumer can cancel the decode.
    addPage(page, retained);
    addPage(startPage, retained);
    final limited = mode == ReaderPrecacheMode.limited;
    final approachingPage = preCacheCount > 0 && startPage != page;
    // A zero preload setting retains the legacy previous-page-only policy.
    final preferredDirection = preCacheCount > 0 ? _precacheDirection : -1;
    if (limited) {
      // Keep the incoming image warm until the viewport can attach to it.
      final next = approachingPage ? startPage : startPage + preferredDirection;
      addPage(next, decoded, firstOnly: true);
    } else {
      if (approachingPage) addPage(startPage, decoded);
      addPage(startPage + preferredDirection, decoded);
      if (preCacheCount > 0) addPage(startPage - preferredDirection, decoded);
    }
    _imagePrecache.replace(decoded, configuration, retain: retained);
    // A new matrix or viewport can need a fresh presentation even when the
    // native decode was already in the Flutter cache before this window.
    if (!limited &&
        _usesDisplayImage(startPage) &&
        ReaderImageCachePolicy.displayLimit.value > 0) {
      _imagePrecache.visitCachedFrames();
    }
    widget.imageWork.diagnostics?.recordPrecacheWindow(
      allowed: true,
      candidates: decoded.length,
      concurrencyLimit: _imagePrecache.concurrencyLimit,
    );
    _imageDownloads.replaceWindow(
      limited ? const [] : _encodedWindow(startPage),
    );
  }

  Iterable<ReaderDownloadKey> _encodedWindow(int startPage) sync* {
    for (var distance = 2; distance <= preCacheCount; distance++) {
      final target = startPage + _precacheDirection * distance;
      if (target < 1 || target > totalPages || isChapterCommentsPage(target)) {
        continue;
      }
      final (start, end) = getPageImagesRange(target);
      for (var i = start; i < end; i++) {
        final key = data.images[i];
        if (!key.startsWith('file://')) {
          yield (key, data.sourceKey, data.comicId, data.chapterId);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final originalContent = data.content;
    final originalNavigation = navigation;
    return Listener(
      onPointerDown: (event) {
        fingers++;
      },
      onPointerUp: (event) {
        fingers--;
      },
      onPointerCancel: (event) {
        fingers--;
      },
      onPointerMove: (event) {
        if (isLongPressing) {
          final controller = _longPressController;
          if (controller == null ||
              !identical(photoViewControllers[page], controller)) {
            return;
          }
          Offset value = event.delta;
          if (isLongPressing) {
            controller.updateMultiple(position: controller.position + value);
          }
        }
      },
      child: PhotoViewGestureDetectorScope(
        axis: data.vertical ? Axis.vertical : Axis.horizontal,
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            // Ignore nested comments/zoom scrolling. Deduplication and all
            // clocks are inside opt-in diagnostics; no per-pixel state update.
            final diagnostics = widget.imageWork.diagnostics;
            if (diagnostics == null ||
                !diagnostics.isRecording ||
                notification.depth != 0 ||
                notification.metrics is! PageMetrics) {
              return false;
            }
            final phase = switch (notification) {
              ScrollEndNotification() => ReaderDiagnosticScrollPhase.idle,
              ScrollStartNotification(:final dragDetails) =>
                dragDetails == null
                    ? ReaderDiagnosticScrollPhase.settle
                    : ReaderDiagnosticScrollPhase.drag,
              ScrollUpdateNotification(:final dragDetails) =>
                dragDetails == null
                    ? ReaderDiagnosticScrollPhase.settle
                    : ReaderDiagnosticScrollPhase.drag,
              _ => null,
            };
            if (phase != null) diagnostics.recordScrollPhase(phase);
            return false;
          },
          child: PageView.builder(
            reverse: data.reverse,
            scrollDirection: data.vertical ? Axis.vertical : Axis.horizontal,
            itemCount: totalPages + 2,
            controller: controller,
            itemBuilder: (context, index) {
              final child = _buildPhotoPage(context, index);
              if (_usesDisplayImage(index)) return child;
              return ReaderPageColors.apply(context, child);
            },
            onPageChanged: (i) {
              if (_disposed ||
                  !mounted ||
                  !identical(data.content, originalContent) ||
                  !identical(navigation, originalNavigation)) {
                return;
              }
              var shouldRefreshEInk = false;
              if (i == 0) {
                if (data.firstChapter ||
                    !navigation.toChapter(
                      navigation.state.chapter - 1,
                      toLastPage: true,
                    )) {
                  controller.jumpToPage(1);
                } else {
                  shouldRefreshEInk = true;
                }
              } else if (i == totalPages + 1) {
                if (data.lastChapter ||
                    !navigation.toChapter(navigation.state.chapter + 1)) {
                  controller.jumpToPage(totalPages);
                } else {
                  shouldRefreshEInk = true;
                }
              } else {
                final previousActivePage = _activePage.value;
                // A command that jumps has already published the logical
                // page. Still acknowledge the viewport change below.
                if (page != i) navigation.reportPage(i);
                // Navigation ignores intermediate pages of a longer command.
                // Reconcile the window with the accepted selection.
                if (_disposed || !mounted || page != i) return;
                _activePage.value = page;
                _schedulePrecache(page);
                if (page != previousActivePage) {
                  widget.imageWork.diagnostics?.recordPageTurn(
                    phase: ReaderDiagnosticPagePhase.selected,
                    direction: (page - previousActivePage).sign,
                    distance: (page - previousActivePage).abs(),
                  );
                }
                shouldRefreshEInk =
                    page != previousActivePage && !isChapterCommentsPage(i);
                widget.onPageReported(
                  isChapterCommentsPage(i),
                  shouldRefreshEInk,
                );
              }
              if (shouldRefreshEInk && (i == 0 || i == totalPages + 1)) {
                widget.onChapterChanged();
              }
              // Neighbours reset their zoom in place without discarding images.
              _longPressController = null;
              isLongPressing = false;
            },
          ),
        ),
      ),
    );
  }

  bool _usesDisplayImage(int index) =>
      index >= 1 &&
      index <= data.imagePages &&
      data.layout.imagesPerPage == 1 &&
      !data.showImageDimensions &&
      data.decodePixelBudget == null;

  Widget _buildPhotoPage(BuildContext context, int index) {
    final decoration = BoxDecoration(color: context.colorScheme.surface);
    if (index == 0 || index == totalPages + 1) {
      return ClipRect(
        child: PhotoView.customChild(
          backgroundDecoration: decoration,
          child: const SizedBox(),
        ),
      );
    }
    if (isChapterCommentsPage(index)) {
      return ClipRect(
        child: PhotoView.customChild(
          backgroundDecoration: decoration,
          child: widget.commentsBuilder?.call(context) ?? const SizedBox(),
        ),
      );
    }
    final originalContent = data.content;
    final originalWork = widget.imageWork;
    final (start, end) = getPageImagesRange(index);
    final images = List.generate(end - start, (i) => start + i);

    return _GalleryPhotoPage(
      key: ValueKey((
        data.content,
        widget.imageWork,
        data.sourceKey,
        data.comicId,
        data.chapterId,
        data.layout.imagesPerPage,
        data.layout.singleImageOnFirstPage,
        data.vertical,
        data.reverse,
        index,
      )),
      activePage: _activePage,
      index: index,
      onController: (controller, attached) {
        if (attached) {
          photoViewControllers[index] = controller;
        } else if (identical(photoViewControllers[index], controller)) {
          photoViewControllers.remove(index);
        }
      },
      builder: (context, controller) {
        // Only change image sampling when the page viewport starts or stops.
        // Pan/zoom, stationary reading and cancelled turns keep their original
        // decoded image, controller and settled sampling quality.
        final scrolling = Scrollable.of(context).position.isScrollingNotifier;
        if (data.layout.imagesPerPage == 1 || images.length == 1) {
          final prepared = _usesDisplayImage(index);
          final key = data.images[images[0]];
          final image = prepared
              ? GalleryDisplayImage(
                  _imageProvider(key),
                  widget.imageWork,
                  _rasters,
                  index,
                )
              : _displayImage(key);
          final colors = ReaderPageColors.maybeOf(context);
          Widget status(Widget child) =>
              prepared ? ReaderPageColors.apply(context, child) : child;
          Widget photo([VoidCallback? reload]) {
            PhotoView view(FilterQuality quality) => PhotoView(
              backgroundDecoration: prepared && colors != null
                  ? BoxDecoration(color: colors.background(decoration.color!))
                  : decoration,
              filterQuality: quality,
              controller: controller,
              imageProvider: image,
              fit: BoxFit.contain,
              // PhotoView's custom builders replace the decorated image surface.
              loadingBuilder: (context, event) =>
                  status(_buildLoading(context, decoration, event)),
              errorBuilder: (context, error, stack, retry) => status(
                ReaderLoadStatus(
                  pageBackground: decoration,
                  onBack: widget.onExit ?? () => Navigator.maybePop(context),
                  child: NetworkError(
                    withAppbar: false,
                    message: error.toString(),
                    retry: () {
                      retry();
                      reload?.call();
                    },
                  ),
                ),
              ),
            );
            // A new drag can interrupt the previous snap and report idle
            // and moving before the same frame. Reuse the configuration
            // when the effective sampling quality did not change.
            late final moving = view(FilterQuality.low);
            late final still = view(FilterQuality.medium);
            return ValueListenableBuilder(
              valueListenable: scrolling,
              builder: (_, inMotion, _) => inMotion ? moving : still,
            );
          }

          return data.showImageDimensions || data.observeImageReadiness
              ? ReaderImageDimensions(
                  image: image,
                  showDimensions: data.showImageDimensions,
                  onLoadState: (state) {
                    if (mounted &&
                        !_disposed &&
                        identical(originalContent, data.content) &&
                        identical(originalWork, widget.imageWork)) {
                      _singleImageStates[index] = state;
                    }
                  },
                  builder: photo,
                )
              : photo();
        }
        return PhotoView.customChild(
          backgroundDecoration: decoration,
          childSize: MediaQuery.sizeOf(context),
          controller: controller,
          minScale: PhotoViewComputedScale.contained * 1.0,
          maxScale: PhotoViewComputedScale.covered * 10.0,
          child: _buildPageImages(images, scrolling),
        );
      },
    );
  }

  Widget _buildLoading(
    BuildContext context,
    BoxDecoration decoration,
    ImageChunkEvent? event,
  ) {
    final total = event?.expectedTotalBytes;
    return DecoratedBox(
      decoration: decoration,
      child: Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(
            key: const ValueKey('reader-image-progress'),
            backgroundColor: context.colorScheme.surfaceContainerHigh,
            value: total == null || total <= 0
                ? null
                : (event!.cumulativeBytesLoaded / total).clamp(0.0, 1.0),
          ),
        ),
      ),
    );
  }

  Widget _buildPageImages(List<int> images, ValueListenable<bool> scrolling) {
    final vertical = data.vertical;
    final pair = images.length == 2;
    final ordered = data.reverse ? images.reversed : images;
    final children = <Widget>[];
    for (final (slot, index) in ordered.indexed) {
      // Resolve the display stream once per page, even if a new logical page
      // is selected while this neighbour is still visible.
      final image = _displayImage(data.images[index]);
      final alignment = switch ((pair, vertical, slot)) {
        (true, true, 0) => Alignment.bottomCenter,
        (true, true, _) => Alignment.topCenter,
        (true, false, 0) => Alignment.centerRight,
        (true, false, _) => Alignment.centerLeft,
        _ => Alignment.center,
      };
      children.add(
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: scrolling,
            builder: (_, moving, _) => ComicImage(
              width: pair ? double.infinity : null,
              height: pair ? double.infinity : null,
              image: image,
              filterQuality: moving ? FilterQuality.low : FilterQuality.medium,
              showImageDimensions: data.showImageDimensions,
              fit: BoxFit.contain,
              alignment: alignment,
              onInit: (state) => imageStates[state] = index,
              onDispose: (state) => imageStates.remove(state),
            ),
          ),
        ),
      );
    }
    return vertical ? Column(children: children) : Row(children: children);
  }

  @override
  Future<void> animateToPage(int page) {
    if (_disposed || !mounted || !controller.hasClients) return Future.value();
    _notePageRequest(page, page >= controller.page! ? 1 : -1);
    if ((page - controller.page!.round()).abs() > 1) {
      controller.jumpToPage(page > controller.page! ? page - 1 : page + 1);
    }
    final animation = controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 200),
      curve: Curves.ease,
    );
    if (widget.imageWork.diagnostics?.isRecording != true) return animation;
    return animation.whenComplete(() {
      if (!_disposed && mounted) {
        _recordNavigation(
          ReaderDiagnosticNavigationPhase.animationCompleted,
          page,
        );
      }
    });
  }

  @override
  void toPage(int page) {
    if (_disposed || !mounted || !controller.hasClients) return;
    _notePageRequest(page, page >= controller.page! ? 1 : -1);
    controller.jumpToPage(page);
    _recordNavigation(ReaderDiagnosticNavigationPhase.jumpApplied, page);
  }

  @override
  bool toChapter(int chapter, {bool toLastPage = false}) {
    return false;
  }

  @override
  void handleDoubleTap(Offset location) {
    if (_disposed || !mounted) return;
    if (data.doubleTapCollect) {
      widget.onCollectImage();
      return;
    }
    photoViewControllers[page]?.onDoubleClick?.call();
  }

  @override
  void handleLongPressDown(Offset location) {
    if (_disposed || !mounted || fingers != 1) {
      return;
    }
    final photoViewController = photoViewControllers[page];
    final initial = photoViewController?.getInitialScale?.call();
    if (photoViewController == null || initial == null) return;
    _longPressController = photoViewController;
    final target = initial * 1.75;
    var size = widget.readerSize();
    Offset zoomPosition;
    if (!data.centerLongPressZoom) {
      zoomPosition = Offset(
        size.width / 2 - location.dx,
        size.height / 2 - location.dy,
      );
    } else {
      zoomPosition = Offset(0, 0);
    }
    photoViewController.animateScale?.call(target, zoomPosition);
    isLongPressing = true;
  }

  @override
  void handleLongPressUp(Offset location) {
    if (_disposed || !mounted || !isLongPressing) {
      return;
    }
    final original = _longPressController;
    _longPressController = null;
    isLongPressing = false;
    if (original == null || !identical(photoViewControllers[page], original)) {
      return;
    }
    final target = original.getInitialScale?.call();
    if (target != null) original.animateScale?.call(target);
  }

  Timer? keyRepeatTimer;

  @override
  void cancelKeyboardInput() {
    keyRepeatTimer?.cancel();
    keyRepeatTimer = null;
  }

  @override
  void handleKeyEvent(KeyEvent event) {
    if (_disposed || !mounted) return;
    bool? forward;
    if ((!data.vertical && !data.reverse) &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = true;
    } else if (data.reverse &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = true;
    } else if (data.vertical &&
        event.logicalKey == LogicalKeyboardKey.arrowDown) {
      forward = true;
    } else if (data.vertical &&
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      forward = false;
    } else if ((!data.vertical && !data.reverse) &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = false;
    } else if (data.reverse &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = false;
    }
    if (event is KeyDownEvent) {
      if (keyRepeatTimer != null) {
        keyRepeatTimer!.cancel();
        keyRepeatTimer = null;
      }
      if (forward == true) {
        navigation.toPage(page + 1);
      } else if (forward == false) {
        navigation.toPage(page - 1);
      }
    }
    if (event is KeyRepeatEvent && forward != null && keyRepeatTimer == null) {
      keyRepeatTimer = Timer.periodic(
        data.pageAnimation
            ? const Duration(milliseconds: 200)
            : const Duration(milliseconds: 50),
        (timer) {
          if (!mounted) {
            timer.cancel();
            return;
          } else if (forward == true) {
            navigation.toPage(page + 1);
          } else if (forward == false) {
            navigation.toPage(page - 1);
          }
        },
      );
    }
    if (event is KeyUpEvent && keyRepeatTimer != null) {
      keyRepeatTimer!.cancel();
      keyRepeatTimer = null;
    }
  }

  @override
  bool handleOnTap(Offset location) {
    return false;
  }

  @override
  Future<Uint8List?> getImageByOffset(Offset offset) async {
    return getImageReadByOffset(offset)?.read();
  }

  @override
  ReaderImageRead? getImageReadByOffset(Offset offset) {
    final index = getImageIndexByOffset(offset);
    if (index == null) return null;
    return ReaderImageRead(
      address: ReaderImageAddress(
        imageKey: data.images[index],
        sourceKey: data.sourceKey,
        comicId: data.comicId,
        chapterId: data.chapterId,
      ),
      imageNumber: index + 1,
      readBytes: widget.readImage,
    );
  }

  @override
  int? getImageIndexByOffset(Offset offset) {
    if (_disposed || !mounted) return null;
    var range = currentImageRange;
    if (range == null) return null;

    var (startIndex, endIndex) = range;
    int actualImageCount = endIndex - startIndex;

    if (actualImageCount == 1) {
      return startIndex;
    }

    for (final entry in imageStates.entries) {
      if ((entry.key as ComicImageState).containsPoint(offset)) {
        final index = entry.value;
        if (index >= startIndex && index < endIndex) {
          return index;
        }
      }
    }

    return startIndex < endIndex ? startIndex : null;
  }
}

/// Keep a loaded neighbour's image mounted when it becomes active. Its zoom
/// resets in place, and its controller is released only on actual unmount.
class _GalleryPhotoPage extends StatefulWidget {
  const _GalleryPhotoPage({
    super.key,
    required this.activePage,
    required this.index,
    required this.onController,
    required this.builder,
  });
  final ValueListenable<int> activePage;
  final int index;
  final void Function(PhotoViewController, bool) onController;
  final Widget Function(BuildContext, PhotoViewController) builder;
  @override
  State<_GalleryPhotoPage> createState() => _GalleryPhotoPageState();
}

class _GalleryPhotoPageState extends State<_GalleryPhotoPage> {
  final controller = PhotoViewController();
  @override
  void initState() {
    super.initState();
    widget.onController(controller, true);
    widget.activePage.addListener(_onActivePageChanged);
  }

  void _onActivePageChanged() {
    if (widget.activePage.value == widget.index) controller.reset();
  }

  @override
  void didUpdateWidget(covariant _GalleryPhotoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activePage != widget.activePage) {
      oldWidget.activePage.removeListener(_onActivePageChanged);
      widget.activePage.addListener(_onActivePageChanged);
    }
  }

  @override
  Widget build(BuildContext context) =>
      ClipRect(child: widget.builder(context, controller));
  @override
  void dispose() {
    widget.activePage.removeListener(_onActivePageChanged);
    widget.onController(controller, false);
    controller.dispose();
    super.dispose();
  }
}
