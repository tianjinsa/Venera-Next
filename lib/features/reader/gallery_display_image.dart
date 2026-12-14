import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:photo_view/photo_view.dart';
import 'package:venera_next/foundation/image_provider/base_image_provider.dart';

import 'display_image_provider.dart';
import 'page_raster_cache.dart';
import 'reader_appearance.dart';

/// Only the gallery's fitted single-image path opts in. Keep the same
/// underlying stream and RawImage, including its original dimensions.
class GalleryDisplayImage extends ReaderDisplayImageProvider
    implements PhotoViewImagePresentation {
  GalleryDisplayImage(super.image, super.work, this.cache, this.page);
  final ReaderPageRasterCache cache;
  final int page;

  @override
  Widget presentImage(RawImage child, ImageStreamCompleter? stream) =>
      _GalleryImage(
        cache: cache,
        page: page,
        frame: switch (stream) {
          StaticImageFrame(:final staticFrame) => staticFrame,
          _ => null,
        },
        child: child,
      );
}

class _GalleryImage extends SingleChildRenderObjectWidget {
  const _GalleryImage({
    required this.cache,
    required this.page,
    required this.frame,
    required RawImage super.child,
  });
  final ReaderPageRasterCache cache;
  final int page;
  final Object? frame;

  @override
  _RenderGalleryImage createRenderObject(BuildContext context) {
    final render = _RenderGalleryImage();
    updateRenderObject(context, render);
    return render;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGalleryImage renderObject,
  ) {
    final colors = ReaderPageColors.maybeOf(context);
    final raw = child! as RawImage;
    renderObject.configure(
      cache,
      page,
      colors?.previewing == true || raw.invertColors ? null : frame,
      colors?.filter,
      MediaQuery.sizeOf(context),
      MediaQuery.devicePixelRatioOf(context),
    );
  }
}

class _RenderGalleryImage extends RenderProxyBox {
  ReaderPageRasterCache? _cache;
  late int _page;
  Object? _frame;
  ColorFilter? _filter;
  late Size _viewport;
  late double _dpr;

  void configure(
    ReaderPageRasterCache cache,
    int page,
    Object? frame,
    ColorFilter? filter,
    Size viewport,
    double dpr,
  ) {
    _cache?.displayed(this, page, null);
    _page = page;
    if (_cache != cache) {
      if (attached) _cache?.removeListener(_cacheChanged);
      _cache = cache;
      if (attached) cache.addListener(_cacheChanged);
    }
    if ((_filter == null) != (filter == null)) markNeedsCompositingBitsUpdate();
    _filter = filter;
    _frame = frame;
    _viewport = viewport;
    _dpr = dpr;
    markNeedsPaint();
  }

  void _cacheChanged() {
    // A speculative raster may finish mid-drag. A still-resident fitted
    // image cannot improve until its configuration or layout changes.
    if (!_cache!.isDisplayedBy(this)) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _cache!.addListener(_cacheChanged);
  }

  @override
  void detach() {
    _cache!.displayed(this, _page, null);
    _cache!.removeListener(_cacheChanged);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => _filter != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final image = (child! as RenderImage).image;
    final cache = _cache!;
    final frame = _frame;
    if (frame != null && image != null) {
      final key = cache.keyFor(frame, image, _viewport, _dpr, _filter);
      // PhotoView lays out the original at its zoomed width. Never stretch a
      // fitted raster into a zoom, or build a new entry per pinch step.
      if (key != null &&
          (size.width * _dpr).round() == key.width &&
          (size.height * _dpr).round() == key.height) {
        final fitted = cache.lookup(key);
        if (fitted != null) {
          cache.displayed(this, _page, key);
          layer = null;
          context.canvas.drawImageRect(
            fitted,
            Rect.fromLTWH(0, 0, key.width.toDouble(), key.height.toDouble()),
            offset & size,
            Paint()..filterQuality = FilterQuality.none,
          );
          return;
        }
        cache.prepare(key, image, visible: true);
      }
    }
    cache.displayed(this, _page, null);
    if (_filter == null) {
      layer = null;
      super.paint(context, offset);
    } else {
      layer = context.pushColorFilter(
        offset,
        _filter!,
        super.paint,
        oldLayer: layer as ColorFilterLayer?,
      );
    }
  }
}
