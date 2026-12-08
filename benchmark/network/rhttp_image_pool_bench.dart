import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/network/app_dio.dart';

const _images = 24;
const _samples = 5;
const _agent = 'Venera-Rhttp-Image-Benchmark';
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jN1sAAAAASUVORK5CYII=',
);

enum _Mode { oneShot, registered, imageAdapter }

typedef _Sample = ({int connections, List<int> firstByteUs, int batchUs});

Future<Stream<Uint8List>> _open(
  _Mode mode,
  Uri uri,
  rhttp.ClientSettings settings,
  rhttp.RhttpClient? client,
  AppDio? dio,
) async {
  if (mode == _Mode.imageAdapter) {
    final result = await dio!.getUri<ResponseBody>(
      uri,
      options: Options(
        responseType: ResponseType.stream,
        headers: {'User-Agent': _agent},
      ),
    );
    return result.data!.stream;
  }
  final response = client == null
      ? await rhttp.Rhttp.requestStream(
          method: rhttp.HttpMethod.get,
          url: uri.toString(),
          settings: settings,
        )
      : await client.requestStream(
          method: rhttp.HttpMethod.get,
          url: uri.toString(),
        );
  return response.body;
}

Future<_Sample> _sample(_Mode mode, int concurrency) async {
  const settings = rhttp.ClientSettings(
    proxySettings: rhttp.ProxySettings.noProxy(),
    redirectSettings: rhttp.RedirectSettings.limited(5),
    timeoutSettings: rhttp.TimeoutSettings(
      connectTimeout: Duration(seconds: 15),
      keepAliveTimeout: Duration(seconds: 60),
    ),
    throwOnStatusCode: false,
  );
  final client = mode == _Mode.registered
      ? await rhttp.RhttpClient.create(settings: settings)
      : null;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final connections = <int>{};
  final versions = <String>{};
  final paths = <String>{};
  server.listen((request) async {
    connections.add(request.connectionInfo!.remotePort);
    versions.add(request.protocolVersion);
    paths.add(request.uri.path);
    request.response
      ..headers.contentType = ContentType('image', 'png')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
      ..contentLength = _png.length
      ..add(_png);
    await request.response.close();
  });

  final times = <int>[];
  Future<void> load(int index) async {
    final uri = Uri.http('127.0.0.1:${server.port}', '/image-$index.png');
    final start = Stopwatch()..start();
    // The application's image loader creates and drains a Dio per image.
    final dio = mode == _Mode.imageAdapter ? AppDio.forImages() : null;
    final adapter = dio?.httpClientAdapter as RHttpAdapter?;
    try {
      final stream = await _open(mode, uri, settings, client, dio);
      final payload = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (payload.isEmpty && chunk.isNotEmpty) {
          times.add(start.elapsedMicroseconds);
        }
        payload.add(chunk);
      }
      expect(payload.takeBytes(), _png);
    } finally {
      dio?.close(force: true);
      await adapter?.waitForIdle();
    }
  }

  final batch = Stopwatch()..start();
  try {
    for (var start = 0; start < _images; start += concurrency) {
      await Future.wait(List.generate(concurrency, (i) => load(start + i)));
    }
    batch.stop();
    expect(paths.length, _images);
    expect(versions, {'1.1'});
    expect(times.length, _images);
    return (
      connections: connections.length,
      firstByteUs: times,
      batchUs: batch.elapsedMicroseconds,
    );
  } finally {
    client?.dispose();
    await server.close(force: true);
  }
}

int _percentile(Iterable<int> values, int percent) {
  final sorted = values.toList()..sort();
  return sorted[(sorted.length * percent / 100).ceil() - 1];
}

String _ms(int microseconds) => (microseconds / 1000).toStringAsFixed(3);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(rhttp.Rhttp.init);
  final previousProxy = appdata.settings['proxy'];
  setUp(() => appdata.settings['proxy'] = 'direct');
  tearDown(() => appdata.settings['proxy'] = previousProxy);

  for (final concurrency in [1, 4]) {
    test('Rhttp image keep-alive with concurrency $concurrency', () async {
      final modes = _Mode.values;
      final results = {for (final mode in modes) mode: <_Sample>[]};
      for (var round = -1; round < _samples; round++) {
        // Alternate execution order so initial runtime warmup does not favor
        // a single transport. Each sample uses a fresh loopback origin.
        final order = round.isOdd ? modes.reversed : modes;
        for (final mode in order) {
          final sample = await _sample(mode, concurrency);
          if (round >= 0) results[mode]!.add(sample);
        }
      }
      for (final MapEntry(key: mode, value: samples) in results.entries) {
        final times = samples.expand((sample) => sample.firstByteUs);
        print(
          'rhttp pool concurrency=$concurrency mode=${mode.name} '
          'connections=${samples.map((sample) => sample.connections).join("/")} '
          'ttfb_p50_ms=${_ms(_percentile(times, 50))} '
          'ttfb_p95_ms=${_ms(_percentile(times, 95))} '
          'batch_p50_ms=${_ms(_percentile(samples.map((s) => s.batchUs), 50))}',
        );
      }
    });
  }
}
