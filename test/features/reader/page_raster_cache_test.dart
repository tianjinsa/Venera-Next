import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/reader/page_raster_cache.dart';
import 'package:venera_next/features/reader/reader_appearance.dart';
import 'package:venera_next/foundation/image_work.dart';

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
