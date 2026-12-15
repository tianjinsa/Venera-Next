import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:venera_next/foundation/image_work.dart';

import 'image_cache_policy.dart';

typedef ReaderRasterKey = ({
  Object frame,
  int width,
  int height,
  ColorFilter? filter,
});

int _bytes(ReaderRasterKey key) => key.width * key.height * 4;

/// The decoded stream owns the original. Only fitted, static display images
/// live here. A token identifies one native decode without retaining its pixels.
class ReaderPageRasterCache extends ChangeNotifier {
  ReaderPageRasterCache(this.work, {ValueListenable<int>? budget})
    : _budget = budget ?? ReaderImageCachePolicy.displayLimit {
    _budget.addListener(_resize);
    _removeResume = work.addResumeListener(_changed);
  }

  final ImageWork work;
  final ValueListenable<int> _budget;
  late final VoidCallback _removeResume;
  final _ready = <ReaderRasterKey, ui.Image>{};
  final _pending = <ReaderRasterKey, _RasterJob>{};
  _RasterJob? _running;
  bool _disposed = false;
  bool _scheduled = false;
  int _used = 0;

  final _moving = ValueNotifier(false);
  ValueListenable<bool> get moving => _moving;
  bool _zoomed = false;
  bool get zoomed => _zoomed;

  // A shared zoom surface scales the strip, not each item's layout. Switch
  // back to the source on the first zoom tick, never on every scale update.
  set zoomed(bool value) {
    if (value == _zoomed) return;
    _zoomed = value;
    if (value) _cancelPending();
    _changed();
  }

  /// Picture.toImage shares the raster thread with the moving strip. Keep
  /// ready images and the one native job that may already be in flight, but
  /// don't generate copies of intermediate pages during a gesture or burst.
  void setMoving(bool value) {
    if (value == _moving.value) return;
    if (value) _cancelPending();
    _moving.value = value;
  }

  // A prefetch hit alone says nothing about the currently painted scale.
  final _displayed = <Object, (int, ReaderRasterKey)>{};
  void displayed(Object owner, int page, ReaderRasterKey? key) {
    if (key == null) {
      _displayed.remove(owner);
    } else {
      _displayed[owner] = (page, key);
    }
  }

  bool isDisplayedBy(Object owner) {
    final entry = _displayed[owner];
    return entry != null && _ready.containsKey(entry.$2);
  }

  bool showing(int page) => _displayed.values.any(
    (entry) => entry.$1 == page && _ready.containsKey(entry.$2),
  );

  int get bytes => _used;
  int get count => _ready.length;
  bool get busy => _pending.isNotEmpty || _running != null;

  ReaderRasterKey? keyFor(
    Object frame,
    ui.Image image,
    Size viewport,
    double dpr,
    ColorFilter? filter,
  ) {
    if (_disposed ||
        _budget.value <= 0 ||
        !viewport.isFinite ||
        viewport.isEmpty ||
        !dpr.isFinite ||
        dpr <= 0) {
      return null;
    }
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final fitted =
        applyBoxFit(BoxFit.contain, source, viewport).destination * dpr;
    // Do not allocate an upscaled duplicate. At native resolution a copy
    // only earns its keep when it replaces a color operation.
    if (fitted.width > source.width + 0.5 ||
        fitted.height > source.height + 0.5 ||
        (filter == null && fitted.width >= source.width * 0.9)) {
      return null;
    }
    final width = fitted.width.round();
    final height = fitted.height.round();
    if (width < 1 || height < 1 || width > 8192 || height > 8192) return null;
    final key = (frame: frame, width: width, height: height, filter: filter);
    // Leave space for at least the incoming and outgoing pages together.
    return _bytes(key) * 2 <= _budget.value ? key : null;
  }

  ui.Image? lookup(ReaderRasterKey key) {
    final result = _ready.remove(key);
    if (result != null) _ready[key] = result;
    return result;
  }

  /// Record the borrowed source synchronously. The picture keeps it alive
  /// only until this bounded job finishes. Never wait for it to show a page.
  void prepare(ReaderRasterKey key, ui.Image source, {bool visible = false}) {
    if (_disposed ||
        _zoomed ||
        _moving.value ||
        _ready.containsKey(key) ||
        _running?.key == key ||
        _bytes(key) * 2 > _budget.value) {
      return;
    }
    if (_pending[key] case final job?) {
      if (visible) job.visible = true;
      return;
    }
    if (_pending.length >= 2) {
      final victim = _pending.values.where((job) => !job.visible).firstOrNull;
      if (victim == null) return;
      victim.task.cancel();
    }
    final task = work.start(onCancel: () => _pending.remove(key)?.release());
    if (task == null) return;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        source,
        Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
        Rect.fromLTWH(0, 0, key.width.toDouble(), key.height.toDouble()),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = key.filter,
      );
      _pending[key] = _RasterJob(key, task, recorder.endRecording(), visible);
    } catch (error) {
      task.finish();
      debugPrint('Reader display recording unavailable: $error');
      return;
    }
    _schedule();
  }

  void _schedule() {
    if (_disposed || _scheduled || _running != null || _pending.isEmpty) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (_disposed || _pending.isEmpty) return;
      final job = _pending.values.firstWhere(
        (j) => j.visible,
        orElse: () => _pending.values.first,
      );
      _pending.remove(job.key);
      _running = job;
      unawaited(_run(job));
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  Future<void> _run(_RasterJob job) async {
    final key = job.key;
    try {
      if (!_trim(_bytes(key), speculative: !job.visible)) return;
      final image = await job.picture.toImage(key.width, key.height);
      if (_disposed ||
          job.task.isCancelled ||
          _bytes(key) * 2 > _budget.value) {
        image.dispose();
        return;
      }
      _ready[key] = image;
      _used += _bytes(key);
      _changed();
    } catch (error) {
      // A failed optional raster must not replace a successfully decoded page.
      debugPrint('Reader display raster unavailable: $error');
    } finally {
      _running = null;
      job.release();
      _schedule();
    }
  }

  bool _trim(int incoming, {bool speculative = false}) {
    while (_ready.isNotEmpty &&
        (_used + incoming > _budget.value ||
            (incoming > 0 && _ready.length >= 3))) {
      // A look-ahead decode can finish during a drag. Prefer evicting
      // an offscreen page and never displace either visible page for it.
      final offscreen = _ready.keys
          .where((key) => !_displayed.values.any((entry) => entry.$2 == key))
          .firstOrNull;
      if (speculative && offscreen == null) return false;
      final key = offscreen ?? _ready.keys.first;
      _ready.remove(key)!.dispose();
      _used -= _bytes(key);
    }
    return true;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _resize() {
    _cancelJobs();
    for (final key in _ready.keys.toList()) {
      if (_bytes(key) * 2 > _budget.value) {
        _ready.remove(key)!.dispose();
        _used -= _bytes(key);
      }
    }
    _trim(0);
    _changed();
  }

  void _cancelPending() {
    for (final job in _pending.values.toList()) {
      job.task.cancel();
    }
  }

  void _cancelJobs() {
    _cancelPending();
    _running?.task.cancel();
  }

  void clear() {
    _cancelJobs();
    for (final image in _ready.values) {
      image.dispose();
    }
    _ready.clear();
    _displayed.clear();
    _used = 0;
  }

  @override
  void dispose() {
    _disposed = true;
    _moving.dispose();
    _budget.removeListener(_resize);
    _removeResume();
    clear();
    super.dispose();
  }
}

class _RasterJob {
  _RasterJob(this.key, this.task, this.picture, this.visible);
  final ReaderRasterKey key;
  final ImageWorkTask task;
  final ui.Picture picture;
  bool visible;
  void release() {
    try {
      picture.dispose();
    } finally {
      task.finish();
    }
  }
}
