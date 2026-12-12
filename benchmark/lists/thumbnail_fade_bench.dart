// Isolate the cost of fading a newly available image during an ongoing scroll.
// The HTTP/disk replay in thumbnail_paint_bench.dart measures the full path.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/image.dart';

class _Frame extends ImageProvider<_Frame> {
  final ready = Completer<ImageInfo>();
  @override
  Future<_Frame> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Frame key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(ready.future);
}

Future<List<int>> _scroll(
  WidgetTester tester,
  ui.Image pixels,
  bool fade,
) async {
  final scroll = ScrollController();
  final frames = List.generate(60, (_) => _Frame());
  final measurements = <int>[];
  var tileBuilds = 0;
  var delivered = 0;
  try {
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox.expand(
          child: GridView.builder(
            controller: scroll,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisExtent: 120,
            ),
            itemCount: frames.length,
            itemBuilder: (_, index) {
              tileBuilds++;
              return ColoredBox(
                color: Colors.black,
                child: AnimatedImage(
                  image: frames[index],
                  thumbnail: true,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  transitionDuration: fade ? null : Duration.zero,
                  onFirstFrame: () => delivered++,
                ),
              );
            },
          ),
        ),
      ),
    );
    final timer = Stopwatch();
    // One new image every two frames. Scroll exactly two rows, with at most
    // four overlapping fades. No network, file reads or decoding in this loop.
    for (var i = 0; i < 48; i++) {
      timer
        ..reset()
        ..start();
      scroll.jumpTo((i + 1) * 5);
      if (i.isEven) {
        frames[i ~/ 2].ready.complete(ImageInfo(image: pixels.clone()));
      }
      await tester.pump(const Duration(milliseconds: 16));
      timer.stop();
      measurements.add(timer.elapsedMicroseconds);
    }
    expect(delivered, 24);
    expect(scroll.offset, 240);
    final before = tileBuilds;
    await tester.pumpAndSettle();
    expect(tileBuilds, before);
    expect(tileBuilds, lessThanOrEqualTo(33));
    return measurements;
  } finally {
    await tester.pumpWidget(const SizedBox());
    scroll.dispose();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pump();
  }
}

void main() {
  testWidgets('same scrolling viewport with and without a short fade', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    final pixels = (await tester.runAsync(
      () => createTestImage(width: 384, height: 512, cache: false),
    ))!;
    addTearDown(pixels.dispose);
    final samples = {false: <int>[], true: <int>[]};
    for (var round = 0; round < 5; round++) {
      for (final fade in round.isEven ? [false, true] : [true, false]) {
        final times = await _scroll(tester, pixels, fade);
        if (round > 0) samples[fade]!.addAll(times);
      }
    }
    samples.forEach((fade, times) {
      times.sort();
      String p(double fraction) =>
          (times[(times.length * fraction).ceil() - 1] / 1000).toStringAsFixed(
            2,
          );
      print(
        'scroll fade=$fade p50_ms=${p(.5)} p95_ms=${p(.95)} '
        'slow=${times.where((us) => us > 16000).length}/${times.length}',
      );
    });
  });
}
