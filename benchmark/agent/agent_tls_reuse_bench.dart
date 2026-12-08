import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_models.dart';

const _turns = 12;
const _sse =
    'data: {"choices":[{"delta":{"content":"回复"},"finish_reason":"stop"}]}\n'
    '\ndata: [DONE]\n\n';

Future<void> _openssl(Directory root, List<String> args) async {
  final result = await Process.run(
    'openssl',
    args,
    workingDirectory: root.path,
  );
  if (result.exitCode != 0) throw StateError('OpenSSL: ${result.stderr}');
}

Future<({SecurityContext context, String rootPem})> _certificates(
  Directory root,
) async {
  await _openssl(root, [
    'req',
    '-x509',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-sha256',
    '-days',
    '1',
    '-subj',
    '/CN=Agent loopback test CA',
    '-addext',
    'basicConstraints=critical,CA:TRUE',
    '-keyout',
    'ca.key',
    '-out',
    'ca.pem',
  ]);
  await _openssl(root, [
    'req',
    '-new',
    '-newkey',
    'rsa:2048',
    '-nodes',
    '-sha256',
    '-subj',
    '/CN=127.0.0.1',
    '-keyout',
    'server.key',
    '-out',
    'server.csr',
  ]);
  await File('${root.path}/leaf.cnf').writeAsString(
    'subjectAltName=IP:127.0.0.1\nbasicConstraints=critical,CA:FALSE\n'
    'extendedKeyUsage=serverAuth\n',
  );
  await _openssl(root, [
    'x509',
    '-req',
    '-in',
    'server.csr',
    '-CA',
    'ca.pem',
    '-CAkey',
    'ca.key',
    '-CAcreateserial',
    '-days',
    '1',
    '-sha256',
    '-extfile',
    'leaf.cnf',
    '-out',
    'server.pem',
  ]);
  return (
    context: SecurityContext()
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3
      ..useCertificateChain('${root.path}/server.pem')
      ..usePrivateKey('${root.path}/server.key'),
    rootPem: await File('${root.path}/ca.pem').readAsString(),
  );
}

class _DelayedLink {
  _DelayedLink(this.client, this.server, Duration delay) {
    _relay(client, server, delay);
    _relay(server, client, delay);
  }

  final Socket client, server;
  final _inFlight = <Timer>{};
  bool _closed = false;

  void _relay(Socket source, Socket target, Duration delay) {
    source.setOption(SocketOption.tcpNoDelay, true);
    source.listen(
      (bytes) {
        late final Timer timer;
        timer = Timer(delay, () {
          _inFlight.remove(timer);
          if (!_closed) target.add(bytes);
        });
        _inFlight.add(timer);
      },
      onDone: close,
      onError: (Object _) => close(),
    );
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final pending in _inFlight) {
      pending.cancel();
    }
    _inFlight.clear();
    client.destroy();
    server.destroy();
  }
}

class _Turn {
  final clock = Stopwatch()..start();
  int? serverHeaders, serverBody, firstText;
  int get us => clock.elapsedMicroseconds;
}

String _medianMs(Iterable<int> values) {
  final sorted = values.toList()..sort();
  return (sorted[sorted.length ~/ 2] / 1000).toStringAsFixed(3);
}

Future<void> _sample({
  required SecurityContext context,
  required String rootPem,
  required int extraRttMs,
  required bool reuse,
}) async {
  final peer = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    context,
  );
  final relay = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final links = <_DelayedLink>[];
  final ports = <int>{};
  var accepted = 0;
  _Turn? active;
  var payloadLength = 0;

  relay.listen((client) async {
    accepted++;
    final upstream = await Socket.connect(
      InternetAddress.loopbackIPv4,
      peer.port,
    );
    links.add(
      _DelayedLink(client, upstream, Duration(microseconds: extraRttMs * 500)),
    );
  });
  peer.listen((request) async {
    final turn = active!;
    turn.serverHeaders = turn.us;
    ports.add(request.connectionInfo!.remotePort);
    expect(request.protocolVersion, '1.1');
    expect(request.method, 'POST');
    expect(request.uri.path, '/v1/chat/completions');
    final body = await utf8.decoder.bind(request).join();
    turn.serverBody = turn.us;
    expect(utf8.encode(body).length, payloadLength);
    expect((jsonDecode(body) as Map)['stream'], isTrue);
    final bytes = utf8.encode(_sse);
    request.response
      ..headers.contentType = ContentType('text', 'event-stream')
      ..contentLength = bytes.length
      ..add(bytes);
    await request.response.close();
  });

  final model = AgentModel(
    id: 'tls-bench',
    name: 'TLS fixture',
    baseUrl: 'https://127.0.0.1:${relay.port}/v1',
    model: 'loopback',
    stream: true,
  );
  final text = List.filled(450, '同源续轮请求正文').join();
  final payload = Uint8List.fromList(
    utf8.encode(
      jsonEncode(
        AgentClient.requestBody(
          model: model,
          thinkingId: null,
          messages: [
            {'role': 'user', 'content': text},
            {'role': 'assistant', 'content': text},
            {'role': 'user', 'content': text},
          ],
          tools: [],
        ),
      ),
    ),
  );
  payloadLength = payload.length;
  final settings = rhttp.ClientSettings(
    httpVersionPref: rhttp.HttpVersionPref.http1_1,
    proxySettings: const rhttp.ProxySettings.noProxy(),
    redirectSettings: const rhttp.RedirectSettings.none(),
    timeoutSettings: const rhttp.TimeoutSettings(
      timeout: Duration(seconds: 10),
      connectTimeout: Duration(seconds: 5),
      keepAliveTimeout: Duration(seconds: 60),
    ),
    tlsSettings: rhttp.TlsSettings(
      trustRootCertificates: false,
      trustedRootCertificates: [rootPem],
    ),
    throwOnStatusCode: false,
  );
  final client = reuse
      ? await rhttp.RhttpClient.create(settings: settings)
      : null;
  final turns = <_Turn>[];
  try {
    for (var i = 0; i < _turns; i++) {
      final token = rhttp.CancelToken();
      final run = AgentRun();
      final headers = rhttp.HttpHeaders.rawMap({
        'content-type': 'application/json',
        'accept': 'text/event-stream',
      });
      final body = rhttp.HttpBody.stream(Stream.value(payload));
      final turn = active = _Turn();
      try {
        final response =
            (await (client == null
                    ? rhttp.Rhttp.request(
                        method: rhttp.HttpMethod.post,
                        url: model.endpoint.toString(),
                        settings: settings,
                        headers: headers,
                        body: body,
                        expectBody: rhttp.HttpExpectBody.stream,
                        cancelToken: token,
                      )
                    : client.request(
                        method: rhttp.HttpMethod.post,
                        url: model.endpoint.toString(),
                        headers: headers,
                        body: body,
                        expectBody: rhttp.HttpExpectBody.stream,
                        cancelToken: token,
                      )))
                as rhttp.HttpStreamResponse;
        expect(response.statusCode, 200);
        final output = await AgentClient.readResponse(
          response.body.cast<List<int>>(),
          run,
          (type, text) {
            if (type == 'text' && text.isNotEmpty) turn.firstText ??= turn.us;
          },
        );
        expect(output.text, '回复');
      } finally {
        await token.cancel();
      }
      turns.add(turn);
    }
    expect(ports.length, accepted);
    final warm = turns.skip(2);
    print(
      'agent tls added_rtt_ms=$extraRttMs reuse=$reuse '
      'turns=${turns.length} connections=$accepted payload_bytes=$payloadLength '
      'first_turn_text_ms=${(turns.first.firstText! / 1000).toStringAsFixed(3)} '
      'headers_ms=${_medianMs(warm.map((turn) => turn.serverHeaders!))} '
      'body_ms=${_medianMs(warm.map((turn) => turn.serverBody!))} '
      'first_text_ms=${_medianMs(warm.map((turn) => turn.firstText!))}',
    );
  } finally {
    client?.dispose(cancelRunningRequests: true);
    await relay.close();
    for (final link in links) {
      link.close();
    }
    await peer.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(rhttp.Rhttp.init);

  test('Agent streaming POST over TLS 1.3 with controlled added RTT', () async {
    final root = await Directory.systemTemp.createTemp('agent-tls-bench-');
    addTearDown(() => root.delete(recursive: true));
    final cert = await _certificates(root);
    for (final extraRttMs in [0, 40]) {
      for (final reuse in [false, true, true, false]) {
        await _sample(
          context: cert.context,
          rootPem: cert.rootPem,
          extraRttMs: extraRttMs,
          reuse: reuse,
        );
      }
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
}
