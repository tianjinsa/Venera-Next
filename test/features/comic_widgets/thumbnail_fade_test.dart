import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/image.dart';
import 'package:venera_next/features/comic_source/models.dart';
import 'package:venera_next/features/comic_widgets/comic_tile.dart';
import 'package:venera_next/foundation/appdata.dart';

class _Frame extends ImageProvider<_Frame> {
  final ready = Completer<ImageInfo>();
  int loads = 0;

  @override
  Future<_Frame> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Frame key, ImageDecoderCallback decode) {
    loads++;
    return OneFrameImageStreamCompleter(ready.future);
  }
}

void main() {
  final comic = Comic.fromJson({
    'id': 'book',
    'cover': 'https://example.invalid/cover',
    'title': 'Book',
    'subtitle': 'Author',
    'tags': <String>[],
  }, 'source');
  setUp(() {
    final language = appdata.settings['language'];
    appdata.settings['language'] = 'en-US';
    addTearDown(() => appdata.settings['language'] = language);
  });
  tearDown(configureComicWidgets);

  for (final mode in ComicTileDisplayMode.values) {
    testWidgets(
      '$mode only the cold cover fades without moving a scrolling card',
      (tester) async {
        final frame = _Frame();
        final scroll = ScrollController(initialScrollOffset: 60);
        addTearDown(scroll.dispose);
        var resolutions = 0;
        configureComicWidgets(
          tileImageProviderResolver: (_) {
            resolutions++;
            return frame;
          },
        );
        final gallery = mode == ComicTileDisplayMode.gallery;
        Widget view() => MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: gallery ? 170 : 390,
              child: ListView(
                controller: scroll,
                children: [
                  const SizedBox(height: 72),
                  SizedBox(
                    height: gallery ? 220 : 126,
                    child: ComicTile(comic: comic, displayMode: mode),
                  ),
                  const Text('Next row'),
                  const SizedBox(height: 900),
                ],
              ),
            ),
          ),
        );
        final image = find.descendant(
          of: find.byType(AnimatedImage),
          matching: find.byType(RawImage),
        );
        await tester.pumpWidget(view());
        final slot = tester.getRect(image);
        final renderImage = tester.renderObject(image);
        final next = tester.getRect(find.text('Next row'));
        final before = resolutions;
        expect(tester.widget<RawImage>(image).image, isNull);
        expect(tester.widget<RawImage>(image).fit, BoxFit.cover);
        final pixels = await tester.runAsync(
          () => createTestImage(width: 720, height: 240, cache: false),
        );
        frame.ready.complete(ImageInfo(image: pixels!));
        await tester.pump();
        await tester.pump();
        expect(tester.widget<RawImage>(image).image, isNotNull);
        expect(tester.widget<RawImage>(image).fit, BoxFit.cover);
        expect(tester.renderObject(image), same(renderImage));
        final opacity = tester.widget<RawImage>(image).opacity!;
        final initial = opacity.value;
        expect(initial, inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 32));
        expect(opacity.value, inExclusiveRange(initial, 1));
        expect(tester.getRect(image), slot);
        expect(tester.getRect(find.text('Next row')), next);
        await tester.pump(const Duration(milliseconds: 80));
        expect(opacity.value, 1);
        expect(scroll.offset, 60);
        expect(tester.getRect(image), slot);
        expect(tester.getRect(find.text('Next row')), next);
        expect(resolutions, before);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(view());
        expect(tester.widget<RawImage>(image).image, isNotNull);
        expect(tester.widget<RawImage>(image).opacity, isNull);
        expect(frame.loads, 1);
      },
    );
  }

  testWidgets('reduced motion skips an asynchronous thumbnail transition', (
    tester,
  ) async {
    final frame = _Frame();
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: AnimatedImage(image: frame, thumbnail: true),
        ),
      ),
    );
    final pixels = await tester.runAsync(() => createTestImage(cache: false));
    frame.ready.complete(ImageInfo(image: pixels!));
    await tester.pump();
    await tester.pump();
    final image = tester.widget<RawImage>(find.byType(RawImage));
    expect(image.image, isNotNull);
    expect(image.opacity, isNull);
  });
}
