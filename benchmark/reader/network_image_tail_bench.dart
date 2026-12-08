import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/sqlite_connection.dart';
import 'package:venera_next/network/app_dio.dart';
import 'package:venera_next/network/image_stream.dart';
import 'package:venera_next/network/images.dart';

const _samples = 5;
const _entries = 5000;

class _Sample {
  final clock = Stopwatch()..start();
  int? lastByte,
      queued,
      started,
      eviction,
      written,
      imageEvent,
      released,
      frame;
  int sortUs = 0;
  int deleted = 0;
  int deleteStatements = 0;
  int get us => clock.elapsedMicroseconds;
}

class _Database implements Database {
  _Database(this.inner, this.samples);

  final Database inner;
  final Map<String, _Sample> samples;
  _Sample? writing;

  @override
  ResultSet select(String sql, [List<Object?> parameters = const []]) {
    if (sql.contains('SELECT dir, name FROM cache WHERE key')) {
      final sample = writing = samples[parameters.single];
      if (sample != null) sample.started = sample.us;
    }
    final sample = writing;
    if (sample == null) return inner.select(sql, parameters);
    if (sql.contains('WHERE expires <')) sample.eviction ??= sample.us;
    final start = sample.us;
    final result = inner.select(sql, parameters);
    if (sql.contains('ORDER BY expires')) sample.sortUs += sample.us - start;
    return result;
  }

  @override
  void execute(String sql, [List<Object?> parameters = const []]) {
    inner.execute(sql, parameters);
    final sample = writing;
    if (sample != null &&
        sql.contains('DELETE FROM cache') &&
        (sql.contains('WHERE key =') || sql.contains('WHERE key IN'))) {
      sample.deleted += parameters.length;
      sample.deleteStatements++;
    }
  }

  @override
  void dispose() => inner.dispose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Cache extends CacheManager {
  _Cache(String path, this.samples)
    : super.open(
        dataPath: path,
        cacheRoot: path,
        openDatabase: (path) => _Database(openSqliteDatabase(path), samples),
      );

  final Map<String, _Sample> samples;

  @override
  Future<void> writeCache(
    String key,
    List<int> data, [
    int duration = 7 * 24 * 60 * 60 * 1000,
  ]) async {
    final sample = samples[key];
    if (sample != null) sample.queued = sample.us;
    await super.writeCache(key, data, duration);
    if (sample != null) sample.written = sample.us;
  }
}

void _seed(Directory root) {
  final db = openSqliteDatabase('${root.path}/cache.db');
  final insert = db.prepare(
    'INSERT INTO cache (key, dir, name, expires) VALUES (?, ?, ?, ?)',
  );
  try {
    final bytes = Uint8List(2048);
    final expiry = DateTime.now()
        .add(const Duration(days: 1))
        .millisecondsSinceEpoch;
    db.execute('BEGIN');
    for (var index = 0; index < _entries; index++) {
      final folder = '${index % 100}';
      final dir = Directory('${root.path}/cache/$folder');
      if (index < 100) dir.createSync(recursive: true);
      final name = 'seed-$index';
      File('${dir.path}/$name').writeAsBytesSync(bytes);
      insert.execute([name, folder, name, expiry + index]);
    }
    db.execute('COMMIT');
  } finally {
    insert.dispose();
    db.dispose();
  }
}

Uint8List _png() {
  final random = Random(247);
  final bitmap = image.Image(width: 384, height: 384);
  for (final pixel in bitmap) {
    pixel
      ..r = random.nextInt(256)
      ..g = random.nextInt(256)
      ..b = random.nextInt(256);
  }
  return image.encodePng(bitmap, level: 1);
}

Future<void> _read(String url, int length, [_Sample? sample]) async {
  final bytes = await readImageStream(
    ImageDownloader.loadComicImage(url, null, 'comic', 'chapter'),
    cancelSignal: Completer<void>().future,
    checkStop: () {},
    onProgress: (event) {
      if (sample == null) return;
      if (event.imageBytes != null) {
        sample.imageEvent = sample.us;
      } else if (event.currentBytes == length) {
        sample.lastByte = sample.us;
      }
    },
  );
  if (sample != null) sample.released = sample.us;
  expect(bytes?.length, length);
  final codec = await ui.instantiateImageCodec(bytes!);
  try {
    final frame = await codec.getNextFrame();
    if (sample != null) sample.frame = sample.us;
    frame.image.dispose();
  } finally {
    codec.dispose();
  }
}

Future<int> _nativeDrain(String url, int length) async {
  final dio = AppDio.forImages();
  final adapter = dio.httpClientAdapter as RHttpAdapter;
  int? ended;
  final clock = Stopwatch()..start();
  try {
    final response = await dio.get<ResponseBody>(
      url,
      options: Options(responseType: ResponseType.stream),
    );
    var count = 0;
    await for (final chunk in response.data!.stream) {
      count += chunk.length;
      if (count == length) ended = clock.elapsedMicroseconds;
    }
    expect(count, length);
  } finally {
    dio.close(force: true);
    await adapter.waitForIdle();
  }
  return clock.elapsedMicroseconds - ended!;
}

String _medianMs(Iterable<int> values) {
  final sorted = values.toList()..sort();
  return (sorted[sorted.length ~/ 2] / 1000).toStringAsFixed(3);
}

void _report(
  bool pressure,
  bool prefetch,
  List<_Sample> samples,
  List<int> drain,
) {
  String median(int Function(_Sample) read) => _medianMs(samples.map(read));
  print(
    'image tail pressure=$pressure prefetch=$prefetch '
    'queue_ms=${median((s) => s.started! - s.queued!)} '
    'write_ms=${median((s) => s.written! - s.started!)} '
    'evict_ms=${median((s) => s.eviction == null ? 0 : s.written! - s.eviction!)} '
    'sort_ms=${median((s) => s.sortUs)} '
    'deletes=${samples.map((s) => s.deleted).join("/")} '
    'delete_statements=${samples.map((s) => s.deleteStatements).join("/")} '
    'last_to_event_ms=${median((s) => s.imageEvent! - s.lastByte!)} '
    'subscriber_release_ms=${median((s) => s.released! - s.imageEvent!)} '
    'native_only_drain_ms=${_medianMs(drain)} '
    'decode_ms=${median((s) => s.frame! - s.released!)} '
    'last_to_frame_ms=${median((s) => s.frame! - s.lastByte!)}',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(rhttp.Rhttp.init);
  for (final pressure in [false, true]) {
    for (final prefetch in [false, true]) {
      test(
        'network image tail, pressure $pressure, continuous prefetch $prefetch',
        () async {
          final root = await Directory.systemTemp.createTemp(
            'image-tail-bench-',
          );
          final previousCache = CacheManager.instance;
          final previousProxy = appdata.settings['proxy'];
          appdata.settings['proxy'] = 'direct';
          final payload = _png();
          final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          server.listen((request) async {
            request.response
              ..headers.contentType = ContentType('image', 'png')
              ..contentLength = payload.length
              ..add(payload);
            await request.response.close();
          });
          final samples = <_Sample>[];
          final drain = <int>[];
          final active = <String, _Sample>{};
          final cache = CacheManager.instance = _Cache(root.path, active);
          try {
            _seed(root);
            cache.setLimitSize(pressure ? 10 : 64);
            await cache.start();
            expect(cache.currentSize, _entries * 2048);
            String url(String suffix) =>
                'http://127.0.0.1:${server.port}/$suffix.png';
            for (var index = -1; index < _samples; index++) {
              final primary = url('primary-$index');
              final sample = _Sample();
              active['$primary@null@comic@chapter'] = sample;
              Future<void> readAhead() async {
                await _read(url('prefetch-$index-1'), payload.length);
                await _read(url('prefetch-$index-2'), payload.length);
              }

              await Future.wait([
                if (prefetch) readAhead(),
                _read(primary, payload.length, sample),
              ]);
              final native = await _nativeDrain(
                url('native-$index'),
                payload.length,
              );
              if (index >= 0) {
                samples.add(sample);
                drain.add(native);
              }
              active.clear();
            }
            _report(pressure, prefetch, samples, drain);
          } finally {
            await ImageDownloader.cancelAllLoadingImages();
            await cache.dispose();
            CacheManager.instance = previousCache;
            appdata.settings['proxy'] = previousProxy;
            await server.close(force: true);
            await root.delete(recursive: true);
          }
        },
        timeout: const Timeout(Duration(seconds: 60)),
      );
    }
  }
}
