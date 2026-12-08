import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_http_adapter.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/network/app_dio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Agent TLS connection pool', () {
    late Map<String, Object?> settings;
    late Dio agent;
    setUpAll(rhttp.Rhttp.init);
    setUp(() {
      const keys = [
        'proxy',
        'enableDnsOverrides',
        'dnsOverrides',
        'ignoreBadCertificate',
        'sni',
      ];
      settings = {for (final key in keys) key: appdata.settings[key]};
      appdata.settings['proxy'] = 'direct';
      appdata.settings['enableDnsOverrides'] = false;
      appdata.settings['sni'] = true;
      agent = Dio()..httpClientAdapter = AgentHttpAdapter();
    });
    tearDown(() {
      agent.close(force: true);
      for (final entry in settings.entries) {
        appdata.settings[entry.key] = entry.value;
      }
    });

    test(
      'TLS Agent keeps API profiles and authorization on separate connections',
      () async {
        final requests = <(int, String?, String?)>[];
        final server = await _secure((request, _) async {
          requests.add((
            request.connectionInfo!.remotePort,
            request.headers.value(HttpHeaders.authorizationHeader),
            request.headers.value(HttpHeaders.cookieHeader),
          ));
          request.response.cookies.add(Cookie('fixture-only', 'reply'));
          await _reply(request);
        });
        final client = AgentClient(dio: agent);
        final primary = _model(server);
        await _complete(client, primary, text: 'first');
        await _complete(client, primary, text: 'a longer second message');
        await _complete(client, primary, key: 'other-key');
        await _complete(client, _model(server, id: 'other-profile'));
        await _complete(client, _model(server, basePath: '/other'));
        await _complete(client, primary);

        expect(requests[0].$1, requests[1].$1);
        expect(requests[0].$1, requests[5].$1);
        expect({for (final request in requests) request.$1}, hasLength(4));
        expect(requests[2].$2, 'Bearer other-key');
        expect(requests[3].$2, 'Bearer primary-key');
        expect(requests.every((request) => request.$3 == null), isTrue);
      },
    );

    test(
      'TLS Agent POST is not replayed after the peer consumes it and drops the connection',
      () async {
        final requests = <(String, int)>[];
        final server = await _secure((request, text) async {
          requests.add((text, request.connectionInfo!.remotePort));
          if (text == 'drop') {
            final socket = await request.response.detachSocket(
              writeHeaders: false,
            );
            socket.destroy();
            return;
          }
          await _reply(request);
        });
        final client = AgentClient(dio: agent);
        final model = _model(server);
        await _complete(client, model, text: 'warm');
        await expectLater(
          _complete(client, model, text: 'drop'),
          throwsA(
            isA<AgentException>().having(
              (error) => error.code,
              'code',
              'MODEL_REQUEST_FAILED',
            ),
          ),
        );
        await _complete(client, model, text: 'explicit next turn');

        expect(requests.map((request) => request.$1), [
          'warm',
          'drop',
          'explicit next turn',
        ]);
        expect(requests[1].$2, requests[0].$2);
        expect(requests[2].$2, isNot(requests[1].$2));
      },
    );

    test(
      'cancelling one streaming TLS Agent POST preserves an active sibling',
      () async {
        final firstText = Completer<void>();
        final siblingArrived = Completer<void>();
        final releaseSibling = Completer<void>();
        final releaseCancelled = Completer<void>();
        final server = await _secure((request, text) async {
          if (text == 'cancel') {
            request.response
              ..bufferOutput = false
              ..headers.contentType = ContentType('text', 'event-stream')
              ..write(
                'data: {"choices":[{"delta":{"content":"partial"}}]}\n\n',
              );
            await request.response.flush();
            await releaseCancelled.future;
            await request.response.close();
            return;
          }
          if (text == 'sibling') {
            siblingArrived.complete();
            await releaseSibling.future;
          }
          await _reply(request);
        });
        final client = AgentClient(dio: agent);
        final model = _model(server);
        final run = AgentRun();
        final cancelled = expectLater(
          _complete(
            client,
            model,
            text: 'cancel',
            run: run,
            onDelta: (_, _) {
              if (!firstText.isCompleted) firstText.complete();
            },
          ),
          throwsA(
            isA<AgentException>().having(
              (error) => error.code,
              'code',
              'CANCELLED',
            ),
          ),
        );
        try {
          await firstText.future.timeout(const Duration(seconds: 5));
          final sibling = _complete(client, model, text: 'sibling');
          await siblingArrived.future.timeout(const Duration(seconds: 5));
          run.cancel();
          await cancelled;
          releaseSibling.complete();
          expect((await sibling).text, 'ok');
          expect((await _complete(client, model)).text, 'ok');
        } finally {
          run.cancel();
          if (!releaseSibling.isCompleted) releaseSibling.complete();
          releaseCancelled.complete();
        }
      },
    );

    test(
      'TLS Agent rechecks proxy, DNS, SNI and trust for a warm API',
      () async {
        final ports = <int>[];
        final server = await _secure((request, _) async {
          ports.add(request.connectionInfo!.remotePort);
          await _reply(request);
        });
        final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => proxy.close(force: true));
        final methods = <String>[];
        proxy.listen((request) async {
          methods.add(request.method);
          request.response.statusCode = HttpStatus.badGateway;
          await request.response.close();
        });

        const host = 'agent-tls-pool.test';
        appdata.settings['enableDnsOverrides'] = true;
        appdata.settings['dnsOverrides'] = {host: '127.0.0.1'};
        final model = _model(server, host: host);
        final client = AgentClient(dio: agent);
        await _complete(client, model);
        await _complete(client, model);
        expect(ports.toSet(), hasLength(1));

        appdata.settings['proxy'] = '127.0.0.1:${proxy.port}';
        await expectLater(
          _complete(client, model),
          throwsA(isA<AgentException>()),
        );
        expect(methods, ['CONNECT']);
        appdata.settings['proxy'] = 'direct';
        appdata.settings['dnsOverrides'] = {host: '127.0.0.2'};
        await expectLater(
          _complete(client, model),
          throwsA(isA<AgentException>()),
        );

        appdata.settings['dnsOverrides'] = {host: '127.0.0.1'};
        appdata.settings['sni'] = false;
        await _complete(client, model);
        expect(ports.toSet(), hasLength(2));
        appdata.settings['ignoreBadCertificate'] = false;
        await expectLater(
          _complete(client, model),
          throwsA(isA<AgentException>()),
        );
        expect(ports, hasLength(3));
      },
    );

    test(
      'Agent TLS pool evicts the least recently used idle API profile',
      () async {
        final ports = <int>[];
        final server = await _secure((request, _) async {
          ports.add(request.connectionInfo!.remotePort);
          await _reply(request);
        });
        final client = AgentClient(dio: agent);
        for (var i = 0; i < 9; i++) {
          await _complete(client, _model(server, id: 'model-$i'));
        }
        await _complete(client, _model(server, id: 'model-8'));
        await _complete(client, _model(server, id: 'model-0'));

        expect(ports.take(9).toSet(), hasLength(9));
        expect(ports[8], ports[9]);
        expect(ports[0], isNot(ports[10]));
      },
    );
  }, skip: !(Platform.isLinux || Platform.isWindows));
}

Future<HttpServer> _secure(
  Future<void> Function(HttpRequest, String) handler,
) async {
  appdata.settings['ignoreBadCertificate'] = true;
  final context = SecurityContext()
    ..useCertificateChain('test/network/fixtures/rhttp_loopback_cert.pem')
    ..usePrivateKey('test/network/fixtures/rhttp_loopback_key.pem');
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    context,
  );
  addTearDown(() => server.close(force: true));
  server.listen((request) async {
    final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
    final text = (body['messages'] as List).single['content'] as String;
    await handler(request, text);
  });
  return server;
}

AgentModel _model(
  HttpServer server, {
  String id = 'loopback',
  String host = '127.0.0.1',
  String basePath = '/v1',
}) => AgentModel(
  id: id,
  name: 'TLS loopback',
  model: 'fixture',
  baseUrl: 'https://$host:${server.port}$basePath',
);

Future<AgentResponse> _complete(
  AgentClient client,
  AgentModel model, {
  String key = 'primary-key',
  String text = 'hello',
  AgentRun? run,
  AgentDelta? onDelta,
}) => client.complete(
  model: model,
  apiKey: key,
  thinkingId: null,
  messages: [
    {'role': 'user', 'content': text},
  ],
  tools: [],
  run: run ?? AgentRun(),
  onDelta: onDelta ?? (_, _) {},
);

Future<void> _reply(HttpRequest request) async {
  final bytes = utf8.encode(
    'data: {"choices":[{"delta":{"content":"ok"},"finish_reason":"stop"}]}\n'
    '\ndata: [DONE]\n\n',
  );
  request.response
    ..headers.contentType = ContentType('text', 'event-stream')
    ..contentLength = bytes.length
    ..add(bytes);
  await request.response.close();
}
