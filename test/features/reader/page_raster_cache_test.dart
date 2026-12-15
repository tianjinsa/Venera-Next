import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/reader/gallery_display_image.dart';
import 'package:venera_next/features/reader/page_raster_cache.dart';
import 'package:venera_next/features/reader/reader_appearance.dart';
import 'package:venera_next/foundation/image_provider/base_image_provider.dart';
import 'package:venera_next/foundation/image_work.dart';

class _StaticStream extends ImageStreamCompleter implements StaticImageFrame {
  @override
  final staticFrame = Object();
}

Future<void> _finish(WidgetTester tester, ReaderPageRasterCache cache) async {
  final clock = Stopwatch()..start();
  while (cache.busy && clock.elapsed < const Duration(seconds: 5)) {
    await tester.pump();
    await tester.runAsync(() => pumpEventQueue());
  }
  expect(cache.busy, isFalse);
}

Future<ui.Image> _image(WidgetTester tester) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(const Color(0xff808080), BlendMode.src);
  final picture = recorder.endRecording();
  try {
    return (await tester.runAsync(() => picture.toImage(240, 360)))!;
  } finally {
    picture.dispose();
  }
}

void main() {
  const viewport = Size(60, 90);
  const bytes = 120 * 180 * 4;
  testWidgets('turns drop queued copies and never delay the original', (
    tester,
  ) async {
    final work = ImageWork();
    final budget = ValueNotifier(3 * bytes);
    final cache = ReaderPageRasterCache(work, budget: budget);
    final source = await _image(tester);
    ReaderRasterKey key() => cache.keyFor(Object(), source, viewport, 2, null)!;
    try {
      final first = key(), skipped = key(), last = key();
      cache.prepare(first, source, visible: true);
      await _finish(tester, cache);
      final ready = cache.lookup(first);
      expect(ready, isNotNull);
      cache.prepare(skipped, source);
      cache.prepare(last, source, visible: true);
      expect(cache.busy, isTrue);
      cache.setMoving(true);
      expect(cache.busy, isFalse);
      cache.prepare(skipped, source, visible: true);
      cache.prepare(last, source);
      await tester.pump();
      expect(cache.busy, isFalse);
      expect(cache.lookup(first), same(ready));
      expect(cache.count, 1);
      cache.setMoving(false);
      cache.prepare(skipped, source);
      expect(cache.busy, isTrue);
      cache.zoomed = true;
      expect(cache.busy, isFalse);
      cache.prepare(last, source, visible: true);
      expect(cache.busy, isFalse);
      cache.zoomed = false;
      cache.prepare(last, source, visible: true);
      await _finish(tester, cache);
      expect(cache.count, 2);
      expect(cache.lookup(skipped), isNull);
      expect(cache.lookup(last), isNotNull);
    } finally {
      source.dispose();
      cache.dispose();
      budget.dispose();
      await work.dispose();
    }
  });

  testWidgets(
    'original, fitted and zoom frames share colour and letterboxing',
    (tester) async {
      final work = ImageWork();
      final budget = ValueNotifier(3 * bytes);
      final cache = ReaderPageRasterCache(work, budget: budget);
      final source = await _image(tester);
      final stream = _StaticStream();
      final boundary = GlobalKey();
      const size = Size(60, 120);
      Future<void> checkPixels() async {
        await tester.runAsync(() async {
          final target =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final output = await target.toImage();
          try {
            final pixels = (await output.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int channel(int row, int index) =>
                pixels.getUint8((row * output.width + 30) * 4 + index);
            for (final row in [5, 114]) {
              expect(channel(row, 3), 0);
            }
            for (final row in [16, 60, 103]) {
              expect(channel(row, 0), closeTo(64, 1));
              expect(channel(row, 1), closeTo(57, 1));
              expect(channel(row, 2), closeTo(43, 1));
              expect(channel(row, 3), 255);
            }
          } finally {
            output.dispose();
          }
        });
      }

      try {
        cache.setMoving(true);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(size: size, devicePixelRatio: 2),
            child: Center(
              child: RepaintBoundary(
                key: boundary,
                child: SizedBox.fromSize(
                  size: size,
                  child: ReaderPageColors(
                    matrix: readerColorMatrix(
                      nightMode: 'warm',
                      nightIntensity: .5,
                    ),
                    previewing: false,
                    child: ValueListenableBuilder(
                      valueListenable: cache.moving,
                      builder: (_, moving, _) => GalleryDisplayImage(
                        cache: cache,
                        page: 1,
                        viewport: size,
                        stream: stream,
                        child: RawImage(
                          image: source,
                          fit: BoxFit.contain,
                          filterQuality: moving
                              ? FilterQuality.low
                              : FilterQuality.medium,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(cache.busy, isFalse);
        expect(cache.count, 0);
        await checkPixels();
        cache.setMoving(false);
        await tester.pump();
        await _finish(tester, cache);
        await tester.pump();
        expect(cache.showing(1), isTrue);
        await checkPixels();
        cache.zoomed = true;
        await tester.pump();
        expect(cache.showing(1), isFalse);
        await checkPixels();
        cache.zoomed = false;
        await tester.pump();
        expect(cache.showing(1), isTrue);
        expect(cache.count, 1);
      } finally {
        await tester.pumpWidget(const SizedBox());
        source.dispose();
        cache.dispose();
        budget.dispose();
        await work.dispose();
      }
    },
  );

  testWidgets(
    'fitted frame applies the matrix once and separates reloads and sizes',
    (tester) async {
      final work = ImageWork();
      final budget = ValueNotifier(3 * bytes);
      final cache = ReaderPageRasterCache(work, budget: budget);
      final source = await _image(tester);
      try {
        final frame = Object();
        final filter = ColorFilter.matrix(
          readerColorMatrix(nightMode: 'warm', nightIntensity: .5)!,
        );
        final key = cache.keyFor(frame, source, viewport, 2, filter)!;
        expect((key.width, key.height), (120, 180));
        cache.prepare(key, source);
        cache.prepare(key, source, visible: true);
        await _finish(tester, cache);
        expect(cache.bytes, bytes);
        final output = cache.lookup(key)!;
        final pixels = await tester.runAsync(
          () => output.toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        expect(pixels!.getUint8(0), closeTo(64, 1));
        expect(pixels.getUint8(1), closeTo(57, 1));
        expect(pixels.getUint8(2), closeTo(43, 1));
        expect(
          cache.lookup(
            cache.keyFor(
              frame,
              source,
              viewport,
              2,
              ColorFilter.matrix(
                readerColorMatrix(nightMode: 'warm', nightIntensity: .5)!,
              ),
            )!,
          ),
          same(output),
        );
        expect(
          cache.lookup(cache.keyFor(frame, source, viewport, 1, filter)!),
          isNull,
        );
        expect(
          cache.lookup(cache.keyFor(frame, source, viewport, 2, null)!),
          isNull,
        );
        expect(
          cache.lookup(cache.keyFor(Object(), source, viewport, 2, filter)!),
          isNull,
        );
        expect(cache.keyFor(frame, source, viewport, 4, null), isNull);
        expect(cache.keyFor(frame, source, viewport, 5, filter), isNull);
      } finally {
        source.dispose();
        cache.dispose();
        budget.dispose();
        await work.dispose();
      }
    },
  );

  testWidgets(
    'bounded LRU discards old rasters and rejects late native completion',
    (tester) async {
      final work = ImageWork();
      final budget = ValueNotifier(2 * bytes);
      final cache = ReaderPageRasterCache(work, budget: budget);
      final source = await _image(tester);
      ReaderRasterKey key() =>
          cache.keyFor(Object(), source, viewport, 2, null)!;
      try {
        final first = key(), second = key(), third = key();
        cache.prepare(first, source);
        cache.prepare(second, source);
        await _finish(tester, cache);
        expect(cache.lookup(first), isNotNull);
        final old = cache.lookup(second)!;
        final outgoing = Object(), incoming = Object();
        cache.displayed(outgoing, 1, first);
        cache.displayed(incoming, 2, second);
        cache.prepare(third, source);
        await _finish(tester, cache);
        expect(cache.lookup(third), isNull);
        expect(cache.showing(1), isTrue);
        expect(cache.showing(2), isTrue);
        // Even though the incoming page was used more recently, the
        // still-visible outgoing page must survive the next prefetch.
        cache.displayed(incoming, 2, null);
        cache.prepare(third, source);
        await _finish(tester, cache);
        expect(old.debugDisposed, isTrue);
        expect(cache.lookup(second), isNull);
        expect(cache.bytes, 2 * bytes);
        cache.prepare(key(), source);
        tester.binding.addPostFrameCallback((_) => budget.value = 0);
        await tester.pump();
        await _finish(tester, cache);
        expect(cache.bytes, 0);
        expect(cache.keyFor(Object(), source, viewport, 2, null), isNull);
        budget.value = 2 * bytes;
        cache.prepare(first, source);
        cache.prepare(second, source);
        // Cancel in the same frame after submission, before toImage can
        // publish a result even on a fast software renderer.
        late VoidCallback release;
        tester.binding.addPostFrameCallback(
          (_) => release = work.holdForExit(),
        );
        await tester.pump();
        await _finish(tester, cache);
        expect(cache.count, 0);
        release();
        cache.prepare(first, source);
        await _finish(tester, cache);
        expect(cache.count, 1);
      } finally {
        source.dispose();
        cache.dispose();
        budget.dispose();
        await work.dispose();
      }
    },
  );
}
