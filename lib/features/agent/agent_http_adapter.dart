import 'dart:async';
import 'dart:typed_data';

import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/network/app_dio.dart';
import 'package:venera_next/network/rhttp_stream_request.dart';

/// Uses current app network preferences without its interceptors.
class AgentHttpAdapter implements HttpClientAdapter {
  AgentHttpAdapter({Future<rhttp.ClientSettings> Function()? loadSettings})
    : _loadSettings = loadSettings ?? (() => RHttpAdapter().settings);

  final Future<rhttp.ClientSettings> Function() _loadSettings;
  final _pool = AgentRHttpClientPool();
  final _active = <RHttpStreamRequest>{};
  bool _closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (_closed) return Future.error(StateError('Agent HTTP client is closed'));
    final cancellation = options.cancelToken?.cancelError;
    if (cancellation != null) return Future.error(cancellation);
    final request = RHttpStreamRequest(
      options: options,
      settings: Future.sync(_loadSettings).then(
        (preferences) => preferences.copyWith(
          redirectSettings: const rhttp.RedirectSettings.none(),
          timeoutSettings: rhttp.TimeoutSettings(
            connectTimeout: options.connectTimeout,
            keepAliveTimeout: const Duration(seconds: 60),
            keepAlivePing: const Duration(seconds: 30),
          ),
        ),
      ),
      upload: requestStream,
      statusMessage: (_) => null,
      start: _pool.start,
    );
    _active.add(request);
    unawaited(
      request.done.then<void>(
        (_) => _active.remove(request),
        onError: (Object error, StackTrace _) {
          _active.remove(request);
          Log.warning(
            'Agent HTTP',
            'Native cleanup failed (${error.runtimeType})',
          );
        },
      ),
    );
    if (cancelFuture != null) {
      unawaited(cancelFuture.then((_) => request.cancel()));
    }
    return request.response;
  }

  @override
  void close({bool force = false}) {
    _closed = true;
    for (final request in _active) {
      request.cancel();
    }
    _pool.close();
  }
}
