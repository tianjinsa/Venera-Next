import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:venera_next/foundation/image_provider/base_image_provider.dart';

import 'page_raster_cache.dart';
import 'reader_appearance.dart';

/// Optional presentation for a single static page. ComicImage owns the only
/// stream subscription, including loading, animated frames and retries.
class GalleryDisplayImage extends SingleChildRenderObjectWidget {
  GalleryDisplayImage({
    super.key,
    required this.cache,
    required this.page,
    required this.viewport,
    required ImageStreamCompleter? stream,
    required RawImage super.child,
  }) : frame = switch (stream) {
         StaticImageFrame(:final staticFrame) => staticFrame,
         _ => null,
       };
  final ReaderPageRasterCache cache;
  final int page;
  final Size viewport;
  final Object? frame;

  @override
  RenderGalleryImage createRenderObject(BuildContext context) {
    final render = RenderGalleryImage();
    updateRenderObject(context, render);
    return render;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGalleryImage renderObject,
  ) {
    final colors = ReaderPageColors.maybeOf(context);
    renderObject.configure(
      cache,
      page,
      colors?.previewing == true ? null : frame,
      colors?.filter,
      viewport,
      MediaQuery.devicePixelRatioOf(context),
    );
  }
}

class RenderGalleryImage extends RenderProxyBox {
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
    _filter = filter;
    _frame = frame;
    _viewport = viewport;
    _dpr = dpr;
    markNeedsPaint();
  }

  void _cacheChanged() {
    // A speculative raster may finish mid-drag. A still-resident fitted
    // image cannot improve until its configuration or layout changes.
    if (_cache!.zoomed || !_cache!.isDisplayedBy(this)) markNeedsPaint();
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
  void paint(PaintingContext context, Offset offset) {
    final raw = child! as RenderImage;
    final image = raw.image;
    final cache = _cache!;
    final frame = _frame;
    if (frame != null && image != null && !cache.zoomed && size == _viewport) {
      final key = cache.keyFor(frame, image, size, _dpr, _filter);
      if (key != null) {
        final fitted = cache.lookup(key);
        if (fitted != null) {
          cache.displayed(this, _page, key);
          final source = Size(image.width.toDouble(), image.height.toDouble());
          final target = applyBoxFit(BoxFit.contain, source, size).destination;
          context.canvas.drawImageRect(
            fitted,
            Rect.fromLTWH(0, 0, key.width.toDouble(), key.height.toDouble()),
            Alignment.center.inscribe(target, offset & size),
            Paint()..filterQuality = FilterQuality.none,
          );
          return;
        }
        cache.prepare(key, image, visible: true);
      }
    }
    cache.displayed(this, _page, null);
    if (_filter == null || image == null) {
      super.paint(context, offset);
      return;
    }
    // The fixed-size item is always centred, untinted and contained. Apply
    // the matrix on the image draw, without a viewport-sized filter layer
    // for each partially visible page. The paper is tinted separately.
    paintImage(
      canvas: context.canvas,
      rect: offset & size,
      image: image,
      scale: raw.scale,
      fit: BoxFit.contain,
      filterQuality: raw.filterQuality,
      invertColors: raw.invertColors,
      colorFilter: _filter,
    );
  }
}
