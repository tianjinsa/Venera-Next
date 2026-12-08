import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/network/app_dio.dart';
import 'package:venera_next/network/image_http_client.dart';

const _settingKeys = [
  'proxy',
  'enableDnsOverrides',
  'dnsOverrides',
  'ignoreBadCertificate',
  'sni',
];

Future<HttpServer> _serve(
  Future<void> Function(HttpRequest) handle, {
  bool secure = false,
}) async {
  final address = InternetAddress.loopbackIPv4;
  HttpServer server;
  if (secure) {
    // These are self-signed test credentials for the local listener only.
    final tls = SecurityContext()
      ..useCertificateChain('test/network/fixtures/rhttp_loopback_cert.pem')
      ..usePrivateKey('test/network/fixtures/rhttp_loopback_key.pem');
    server = await HttpServer.bindSecure(address, 0, tls);
  } else {
    server = await HttpServer.bind(address, 0);
  }
  addTearDown(() => server.close(force: true));
  server.listen(handle);
  return server;
}

Uri _url(HttpServer server, String name, {bool secure = false}) => Uri(
  scheme: secure ? 'https' : 'http',
  host: '127.0.0.1',
  port: server.port,
  path: '/$name.png',
);

Future<void> _send(HttpRequest request, List<int> payload) async {
  request.response
    ..contentLength = payload.length
    ..add(payload);
  await request.response.close();
}

Future<Response<List<int>>> _image(
  Uri uri, {
  CancelToken? cancel,
  bool followRedirects = true,
  String? authorization,
}) async {
  final dio = AppDio.forImages();
  final owner = ImageHttpClient(dio);
  try {
    return await dio.getUri<List<int>>(
      uri,
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 5),
        followRedirects: followRedirects,
        validateStatus: (status) => status != null && status < 400,
        headers: {
          'User-Agent': 'Venera-Image-Pool-Test',
          'Authorization': ?authorization,
        },
      ),
    );
  } finally {
    await owner.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('native image connection pool', () {
    late Map<String, Object?> previous;
    setUpAll(rhttp.Rhttp.init);
    setUp(() {
      previous = {for (final key in _settingKeys) key: appdata.settings[key]};
      appdata.settings['proxy'] = 'direct';
      appdata.settings['enableDnsOverrides'] = false;
      appdata.settings['ignoreBadCertificate'] = false;
      appdata.settings['sni'] = true;
    });
    tearDown(() {
      for (final entry in previous.entries) {
        appdata.settings[entry.key] = entry.value;
      }
    });

    test(
      'separate image adapters reuse one socket and keep headers local',
      () async {
        final ports = <int>[];
        final headers = <(String?, String?)>[];
        final server = await _serve((request) async {
          ports.add(request.connectionInfo!.remotePort);
          headers.add((
            request.headers.value(HttpHeaders.authorizationHeader),
            request.headers.value(HttpHeaders.cookieHeader),
          ));
          request.response.cookies.add(Cookie('test-cookie', 'response-only'));
          await _send(request, [ports.length]);
        });

        expect(
          (await _image(
            _url(server, 'first'),
            authorization: 'Bearer fixture',
          )).data,
          [1],
        );
        expect((await _image(_url(server, 'second'))).data, [2]);
        expect(ports.toSet(), hasLength(1));
        expect(headers, [('Bearer fixture', null), (null, null)]);
      },
    );

    test(
      'current proxy and DNS override apply to an already-warm origin',
      () async {
        final direct = await _serve((request) => _send(request, [1]));
        final proxy = await _serve((request) => _send(request, [2]));
        const host = 'rhttp-image-pool.test';
        final target = _url(direct, 'cover').replace(host: host);
        appdata.settings['enableDnsOverrides'] = true;
        appdata.settings['dnsOverrides'] = {host: '127.0.0.1'};
        expect((await _image(target)).data, [1]);

        appdata.settings['proxy'] = '127.0.0.1:${proxy.port}';
        expect((await _image(target)).data, [2]);

        appdata.settings['proxy'] = 'direct';
        appdata.settings['dnsOverrides'] = {host: '127.0.0.2'};
        await expectLater(_image(target), throwsA(isA<DioException>()));

        appdata.settings['dnsOverrides'] = {host: '127.0.0.1'};
        expect((await _image(target)).data, [1]);
      },
    );

    test(
      'changing TLS settings cannot reuse a previously allowed connection',
      () async {
        final ports = <int>{};
        final https = await _serve((request) async {
          ports.add(request.connectionInfo!.remotePort);
          await _send(request, [1]);
        }, secure: true);
        final target = _url(https, 'cover', secure: true);

        appdata.settings['ignoreBadCertificate'] = true;
        expect((await _image(target)).data, [1]);
        appdata.settings['sni'] = false;
        expect((await _image(target)).data, [1]);
        expect(ports, hasLength(2));

        appdata.settings['ignoreBadCertificate'] = false;
        await expectLater(_image(target), throwsA(isA<DioException>()));
        expect(ports, hasLength(2));
      },
    );

    test(
      'invalid proxy keeps the request error and allows later requests',
      () async {
        final server = await _serve((request) => _send(request, [1]));
        final target = _url(server, 'proxy-error');
        appdata.settings['proxy'] = 'http://[';
        await expectLater(
          _image(target),
          throwsA(
            isA<DioException>().having(
              (error) => error.error,
              'native settings error',
              isA<rhttp.RhttpUnknownException>(),
            ),
          ),
        );

        appdata.settings['proxy'] = 'direct';
        expect((await _image(target)).data, [1]);
      },
    );

    test('redirect policy stays local to each image request', () async {
      final server = await _serve((request) async {
        if (request.uri.path == '/redirect.png') {
          request.response
            ..statusCode = HttpStatus.found
            ..headers.set(HttpHeaders.locationHeader, '/cover.png');
        }
        await _send(request, [1]);
      });
      final target = _url(server, 'redirect');
      expect(
        (await _image(target, followRedirects: false)).statusCode,
        HttpStatus.found,
      );
      expect((await _image(target)).statusCode, HttpStatus.ok);
      expect(
        (await _image(target, followRedirects: false)).statusCode,
        HttpStatus.found,
      );
    });

    test(
      'cancellation and pool eviction preserve another active request',
      () async {
        final cancellingArrived = Completer<void>();
        final survivorArrived = Completer<void>();
        final releaseSurvivor = Completer<void>();
        final server = await _serve((request) async {
          if (request.uri.path == '/cancel.png') {
            cancellingArrived.complete();
            return;
          }
          survivorArrived.complete();
          await releaseSurvivor.future;
          await _send(request, [42]);
        });
        final token = CancelToken();
        final cancelled = expectLater(
          _image(_url(server, 'cancel'), cancel: token),
          throwsA(
            isA<DioException>().having(
              (error) => error.type,
              'type',
              DioExceptionType.cancel,
            ),
          ),
        );
        try {
          await cancellingArrived.future;
          final survivor = _image(_url(server, 'survive'));
          await survivorArrived.future;
          token.cancel();
          await cancelled;

          // More distinct origins than idle client slots retire the held entry.
          for (var i = 0; i < 8; i++) {
            final other = await _serve((request) => _send(request, [5]));
            expect((await _image(_url(other, 'other'))).data, [5]);
          }

          releaseSurvivor.complete();
          expect((await survivor).data, [42]);
        } finally {
          if (!token.isCancelled) token.cancel();
          if (!releaseSurvivor.isCompleted) releaseSurvivor.complete();
        }
      },
    );
  }, skip: !(Platform.isLinux || Platform.isWindows));
}
