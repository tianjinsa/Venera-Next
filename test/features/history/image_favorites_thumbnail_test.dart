import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/history/image_favorites_cache.dart';
import 'package:venera_next/features/history/image_favorites_provider.dart';
import 'package:venera_next/foundation/app.dart';

import 'image_favorites_repository_test.dart' show comic;

class _Page extends ImageFavoritesProvider {
  _Page(super.imageFavorite, this.bytes, {super.thumbnailWidth});

  final Uint8List bytes;

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async => bytes;
}

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Colors.red, BlendMode.src);
  final picture = recorder.endRecording();
  try {
    final frame = await picture.toImage(width, height);
    try {
      return (await frame.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    } finally {
      frame.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Future<(int, int, int)> _decode(ImageFavoritesProvider provider) async {
  final result = Completer<(int, int, int)>();
  final stream = provider.resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((frame, sync) {
    if (!result.isCompleted) {
      result.complete((frame.image.width, frame.image.height, frame.sizeBytes));
    }
    frame.dispose();
  }, onError: result.completeError);
  stream.addListener(listener);
  try {
    return await result.future.timeout(const Duration(seconds: 5));
  } finally {
    stream.removeListener(listener);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => App.cachePath = Directory.systemTemp.path);

  test(
    'list, gallery and original have distinct decoded frames, shared source bytes',
    () async {
      final image = comic('size').images.single;
      final png = await _png(1536, 2048);
      final full = _Page(image, png);
      final list = _Page(image, png, thumbnailWidth: 192);
      final grid = _Page(image, png, thumbnailWidth: 288);
      addTearDown(() async {
        for (final provider in [full, list, grid]) {
          await provider.evict();
        }
      });
      expect({full, list, grid}, hasLength(3));
      expect(_Page(image.copyWith(), png, thumbnailWidth: 192), list);
      expect(await _decode(list), (192, 256, 196608));
      expect(await _decode(full), (1536, 2048, 12582912));
      expect(await _decode(grid), (288, 384, 442368));

      final root = Directory.systemTemp.createTempSync('favorite-preview-');
      final previous = App.cachePath;
      App.cachePath = root.path;
      try {
        await list.writeToCache(png);
        expect(await full.readFromCache(), png);
        expect(await grid.readFromCache(), png);
        await deleteImageFavoriteCache(image);
        expect(await list.readFromCache(), isNull);
        expect(await full.readFromCache(), isNull);
      } finally {
        App.cachePath = previous;
        root.deleteSync(recursive: true);
      }
    },
  );

  for (final (width, height, decodedWidth, decodedHeight) in [
    (640, 320, 512, 256),
    (512, 2048, 192, 768),
    (60, 90, 60, 90),
  ]) {
    test(
      'cover preserves the source ratio without enlarging $width × $height',
      () async {
        final image = comic('size-$width').images.single;
        final provider = _Page(
          image,
          await _png(width, height),
          thumbnailWidth: 192,
        );
        addTearDown(() async => provider.evict());
        expect(await _decode(provider), (
          decodedWidth,
          decodedHeight,
          decodedWidth * decodedHeight * 4,
        ));
      },
    );
  }
}
