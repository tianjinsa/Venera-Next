import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/comic_widgets/comic_tile.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/cover_cache_record.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';
import 'package:venera_next/network/images.dart';

const _size = Size(590, 780);
const _count = 600;
const _frame = Duration(milliseconds: 16);
const _baseline = bool.fromEnvironment('VENERA_THUMBNAIL_BASELINE');

class _Sample {
  _Sample(this.clock);
  final Stopwatch clock;
  int get now => clock.elapsedMicroseconds;
  int? entered, requested, cacheStart, cacheEnd, downloaded, loaded, decoded;
  int? painted, halfOpacity;
  bool faded = false;
  Size? decodedSize;
}

class _Cache extends CacheManager {
  _Cache(String path, this.samples)
    : super.open(dataPath: path, cacheRoot: path);

  final Map<String, _Sample> samples;

  @override
  Future<Uint8List?> readCache(String key) async {
    final sample = samples[key]!;
    sample.cacheStart = sample.now;
    final bytes = await super.readCache(key);
    sample.cacheEnd = sample.now;
    return bytes;
  }

  @override
  Future<void> writeCacheIfMissing(
    String key,
    Uint8List data, {
    ThumbnailValidators? validators,
  }) {
    final sample = samples[key]!;
    sample.downloaded = sample.now;
    return super.writeCacheIfMissing(key, data, validators: validators);
  }
}

class _Provider extends CachedImageProvider {
  const _Provider(super.url, this.sample) : super(sourceKey: 'replay');

  final _Sample sample;

  @override
  Future<Uint8List> load(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
  ) async {
    sample.requested = sample.now;
    final bytes = await super.load(chunkEvents, checkStop);
    sample.loaded = sample.now;
    return bytes;
  }

  @override
  ImageStreamCompleter loadImage(
    CachedImageProvider key,
    ImageDecoderCallback decode,
  ) => super.loadImage(
    key,
    (buffer, {getTargetSize}) async => _Codec(
      // The old provider sent a target-size callback that ResizeImage
      // discarded in release. Emulate that behavior to replay it in debug.
      await decode(buffer, getTargetSize: _baseline ? null : getTargetSize),
      sample,
    ),
  );
}

class _Codec implements ui.Codec {
  _Codec(this.inner, this.sample);
  final ui.Codec inner;
  final _Sample sample;

  @override
  int get frameCount => inner.frameCount;
  @override
  int get repetitionCount => inner.repetitionCount;
  @override
  void dispose() => inner.dispose();

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    final frame = await inner.getNextFrame();
    sample.decoded = sample.now;
    sample.decodedSize = Size(
      frame.image.width.toDouble(),
      frame.image.height.toDouble(),
    );
    return frame;
  }
}

class _ObservePaint extends SingleChildRenderObjectWidget {
  const _ObservePaint(this.sample, {required super.child});
  final _Sample sample;

  @override
  RenderObject createRenderObject(BuildContext context) => _Paint(sample);
}

class _Paint extends RenderProxyBox {
  _Paint(this.sample);
  final _Sample sample;

  double _coverOpacity(RenderObject node, [double opacity = 1]) {
    if (node is RenderImage && node.image != null) {
      return opacity * (node.opacity?.value ?? 1);
    }
    if (node is RenderAnimatedOpacity) opacity *= node.opacity.value;
    if (node is RenderOpacity) opacity *= node.opacity;
    var result = 0.0;
    node.visitChildren((child) {
      if (result == 0) result = _coverOpacity(child, opacity);
    });
    return result;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    observe();
  }

  void observe() {
    if (!attached) return;
    // Sliver paint can run for partially visible children. Ignore cache extent.
    final y = localToGlobal(Offset.zero).dy;
    if (y >= _size.height || y + size.height <= 0) return;
    sample.entered ??= sample.now;
    if (sample.halfOpacity != null) return;
    final opacity = _coverOpacity(this);
    if (opacity > 0 && opacity < 1) sample.faded = true;
    if (opacity > 0) sample.painted ??= sample.now;
    if (opacity >= .5) sample.halfOpacity = sample.now;
  }
}

int _p(List<int> values, double percentile) {
  values.sort();
  return values[(values.length * percentile).ceil() - 1];
}

String _stats(Iterable<int> values) => [
  .50,
  .95,
].map((p) => (_p(values.toList(), p) / 1000).toStringAsFixed(1)).join('/');

Uint8List _cover(int index) {
  final image = img.Image(width: 960, height: 1280);
  for (final pixel in image) {
    final pattern = (pixel.x * 31 ^ pixel.y * 73 ^ index * 257) & 255;
    pixel
      ..r = (pattern + pixel.x ~/ 5) & 255
      ..g = (pattern + pixel.y ~/ 7) & 255
      ..b = (pattern + index * 23) & 255;
  }
  return img.encodeJpg(image, quality: 77);
}

Future<void> _replay(
  WidgetTester tester,
  List<Uint8List> covers, {
  required bool disk,
  required ComicTileDisplayMode mode,
  required int round,
}) async {
  final clock = Stopwatch();
  final oldProxy = appdata.settings['proxy'];
  appdata.settings['proxy'] = 'direct';
  final scroll = ScrollController();
  final samples = <String, _Sample>{};
  final data = await tester.runAsync(() async {
    final root = await Directory.systemTemp.createTemp('cover-replay-');
    App.dataPath = App.cachePath = root.path;
    final cache = CacheManager.instance = _Cache(root.path, samples);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final comics = <Comic>[];
    var requests = 0;
    server.listen((request) async {
      requests++;
      final id = int.parse(request.uri.pathSegments.single);
      final bytes = covers[id % covers.length];
      final response = request.response
        ..headers.contentType = ContentType('image', 'jpeg')
        ..contentLength = bytes.length;
      try {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        response.add(bytes);
        await response.close();
      } on IOException {
        // Many offscreen covers are cancelled during the scroll.
      }
    });
    for (var i = 0; i < _count; i++) {
      final url = 'http://127.0.0.1:${server.port}/$i';
      final key = '$url@replay';
      samples[key] = _Sample(clock);
      comics.add(
        Comic(
          'Comic $i',
          url,
          '$i',
          'Author',
          const [],
          '',
          'replay',
          null,
          null,
        ),
      );
      if (disk) await cache.writeCache(key, covers[i % covers.length]);
    }
    return (
      root: root,
      server: server,
      comics: comics,
      cache: cache,
      requests: () => requests,
    );
  });
  final fixture = data!;
  configureComicWidgets(
    tileImageProviderResolver: (comic) =>
        _Provider(comic.cover, samples['${comic.cover}@replay']!),
  );
  try {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = _size * 2;
    clock.start();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: MobileUiTheme(
          glass: 'off',
          child: Scaffold(
            body: GridView.builder(
              controller: scroll,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: mode == ComicTileDisplayMode.gallery ? 3 : 1,
                mainAxisExtent: mode == ComicTileDisplayMode.gallery
                    ? 220
                    : 126,
              ),
              itemCount: fixture.comics.length,
              itemBuilder: (_, i) {
                final comic = fixture.comics[i];
                return _ObservePaint(
                  samples['${comic.cover}@replay']!,
                  child: ComicTile(comic: comic, displayMode: mode),
                );
              },
            ),
          ),
        ),
      ),
    );

    final frames = <int>[];
    for (var frame = 0; frame < 172; frame++) {
      final start = clock.elapsedMicroseconds;
      // Identical dwell/scroll frames for both cache states.
      final moving = frame >= 62 && frame < 106;
      if (moving) scroll.jumpTo((frame - 61) * 100);
      await tester.pump(_frame);
      final elapsed = clock.elapsedMicroseconds - start;
      if (moving) frames.add(elapsed);
      // Opacity-only changes may go directly to a composited layer.
      for (final probe in tester.renderObjectList<_Paint>(
        find.byType(_ObservePaint),
      )) {
        probe.observe();
      }

      await tester.runAsync(
        () => Future<void>.delayed(
          Duration(
            microseconds: (_frame.inMicroseconds - elapsed).clamp(0, 16000),
          ),
        ),
      );
    }

    final visible = samples.values.where((s) => s.entered != null).toList();
    final painted = visible.where(
      (s) => s.painted != null && s.decoded != null,
    );
    final shown = painted.where((s) => s.halfOpacity != null);
    final faded = painted.where((s) => s.faded).length;
    if (!_baseline) expect(faded, disk ? 0 : greaterThan(0));
    print(
      'stages: visible=${visible.length}, painted=${painted.length}, half=${shown.length} '
      'requested=${visible.where((s) => s.requested != null).length} '
      'cache=${visible.where((s) => s.cacheEnd != null).length} '
      'download=${visible.where((s) => s.downloaded != null).length} '
      'loaded=${visible.where((s) => s.loaded != null).length} '
      'decoded=${visible.where((s) => s.decoded != null).length} '
      'clock=${clock.elapsedMilliseconds} requests=${fixture.requests()}',
    );
    expect(painted.length, greaterThan(2));
    expect(shown.length, greaterThan(2));
    expect(painted.map((s) => s.decodedSize).toSet(), {
      mode == ComicTileDisplayMode.gallery
          ? const Size(384, 512)
          : const Size(288, 384),
    });
    expect(fixture.requests(), disk ? 0 : greaterThan(0));
    int afterEntry(_Sample s, int time) => (time - s.entered!).clamp(0, time);
    print(
      'thumbnail mode=${mode.name} disk=$disk round=$round '
      'requests=${fixture.requests()} visible=${visible.length} '
      'painted=${painted.length} half=${shown.length} faded=$faded '
      'queue=${_stats(painted.map((s) => s.cacheStart! - s.requested!))} '
      'disk=${_stats(painted.map((s) => s.cacheEnd! - s.cacheStart!))} '
      '${disk ? '' : 'download=${_stats(painted.map((s) => s.downloaded! - s.cacheEnd!))} '
                'persist_drain=${_stats(painted.map((s) => s.loaded! - s.downloaded!))} '}'
      'decode=${_stats(painted.map((s) => s.decoded! - s.loaded!))} '
      'decoded_to_paint=${_stats(painted.map((s) => (s.painted! - s.decoded!).clamp(0, s.painted!)))} '
      'viewport_to_paint=${_stats(painted.map((s) => afterEntry(s, s.painted!)))} '
      'viewport_to_half=${_stats(shown.map((s) => afterEntry(s, s.halfOpacity!)))} '
      'scroll_pump=${_stats(frames)} slow=${frames.where((us) => us > 16000).length}/${frames.length}',
    );
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pump();
    configureComicWidgets();
    scroll.dispose();
    tester.view.reset();
    appdata.settings['proxy'] = oldProxy;
    var drained = false;
    final shutdown = ImageDownloader.cancelAllLoadingImages()
        .then((_) => fixture.cache.dispose())
        .whenComplete(() => drained = true);
    final deadline = Stopwatch()..start();
    while (!drained && deadline.elapsed.inSeconds < 8) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(_frame);
    }
    expect(drained, isTrue, reason: 'thumbnail/cache shutdown did not settle');
    await shutdown;
    await tester.runAsync(() async {
      await fixture.server.close(force: true);
      await fixture.root.delete(recursive: true);
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(rhttp.Rhttp.init);
  testWidgets('cold and disk-only thumbnail first-paint replay', (
    tester,
  ) async {
    appdata.settings['language'] = 'en-US';
    final covers = List.generate(4, _cover);
    for (var round = 0; round < 3; round++) {
      for (final mode in ComicTileDisplayMode.values) {
        for (final disk in round.isOdd ? [true, false] : [false, true]) {
          await _replay(tester, covers, disk: disk, mode: mode, round: round);
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
