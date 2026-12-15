// Run with flutter test --no-pub [--enable-impeller] tool/reader_toolbar_probe.dart.
// Host-side replay and readback cost. Device frame timings come from the reader.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/reader/chrome_action.dart';

const _icons = [
  Icons.arrow_back,
  Icons.speed,
  Icons.bookmark_border,
  Icons.favorite_border,
  Icons.arrow_forward,
  Icons.list,
  Icons.settings,
  Icons.more_horiz,
];

Future<void> _read(Future<ui.Image> result) async {
  final image = await result;
  try {
    // Wait for this render to complete before timing the next one.
    await image.toByteData();
  } finally {
    image.dispose();
  }
}

Map<String, int> _summary(List<int> samples) {
  samples.sort();
  return {
    'count': samples.length,
    'medianUs': samples[samples.length ~/ 2],
    'p95Us': samples[(samples.length * .95).ceil() - 1],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for (final shadows in [true, false]) {
    testWidgets('static toolbar replay with shadows=$shadows', (tester) async {
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(780, 1600);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(
              child: RepaintBoundary(
                key: key,
                child: SizedBox(
                  width: 390,
                  height: 56,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final icon in _icons)
                        ReaderChromeAction(
                          overArtwork: true,
                          label: 'Reader',
                          icon: Icon(icon, shadows: shadows ? null : const []),
                          onPressed: () {},
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final bar = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
      // A tiny text-free pass isolates the effect of another display list
      // from the actual cost of resizing and filtering a large comic page.
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint());
      final picture = recorder.endRecording();
      final repeated = <int>[], afterPicture = <int>[];
      try {
        await tester.runAsync(() async {
          for (var i = 0; i < 64; i++) {
            for (final insert in i.isEven ? [true, false] : [false, true]) {
              if (insert) await _read(picture.toImage(4, 4));
              final watch = Stopwatch()..start();
              await _read(bar.toImage(pixelRatio: 2));
              watch.stop();
              if (i < 4) continue;
              (insert ? afterPicture : repeated).add(watch.elapsedMicroseconds);
            }
          }
        });
      } finally {
        picture.dispose();
      }
      expect(tester.takeException(), isNull);
      expect(repeated, hasLength(60));
      expect(afterPicture, hasLength(60));
      debugPrint(
        jsonEncode({
          'shaderFilters': ui.ImageFilter.isShaderFilterSupported,
          'shadows': shadows,
          'repeated': _summary(repeated),
          'afterPicture': _summary(afterPicture),
        }),
      );
    }, semanticsEnabled: false);
  }
}
