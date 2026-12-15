import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:venera_next/foundation/cover_cache_record.dart';
import 'image_stream.dart';
import 'image_download_progress.dart';
export 'image_download_progress.dart';
import 'thumbnail_request_queue.dart';
import 'package:venera_next/foundation/operation_failure.dart';
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/consts.dart';
import 'package:venera_next/foundation/image_processing.dart';
import 'package:venera_next/foundation/js_engine.dart'
    show isJsResourceReleaseFailure;
import 'package:venera_next/foundation/log.dart';

import 'app_dio.dart';
import 'image_http_client.dart';
import 'image_loading_config.dart';
import 'request_scope.dart';
import 'shared_image_requests.dart';

typedef ThumbnailLoadingConfigResolver =
    FutureOr<Map<String, dynamic>> Function(String sourceKey, String url);

typedef ThumbnailCoverResolver =
    FutureOr<String?> Function(String sourceKey, String cid);

typedef ComicImageLoadingConfigResolver =
    FutureOr<Map<String, dynamic>> Function(
      String sourceKey,
      String imageKey,
      String cid,
      String eid,
    );

typedef ComicImageLoader =
    Stream<ImageDownloadProgress> Function(
      String imageKey,
      String? sourceKey,
      String cid,
      String eid,
    );

class ThumbnailRefreshResult {
  const ThumbnailRefreshResult({
    required this.bytes,
    required this.validators,
    required this.notModified,
    this.validated = false,
  });
  final bool validated;
  final Uint8List bytes;
  final ThumbnailValidators validators;
  final bool notModified;
}

typedef _Validation = ({
  ThumbnailValidators? validators,
  Uint8List? bytes,
  bool force,
});

class _ThumbnailRecoveryBudget {
  int remaining = 2;
  bool retriedTransport = false;

  bool retryGet(Map<String, dynamic> config, Object error) {
    // Source callbacks own their existing retry budget. Only a plain,
    // idempotent display GET may retry before the queue records a failure.
    if (retriedTransport ||
        remaining != 2 ||
        config['onLoadFailed'] is JSInvokable ||
        (config['method'] ?? 'GET').toString().toUpperCase() != 'GET' ||
        config['data'] != null ||
        error is! DioException ||
        error.response?.headers.map.containsKey('retry-after') == true) {
      return false;
    }
    return retriedTransport = switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      DioExceptionType.badResponse => const {
        408,
        500,
        502,
        503,
        504,
      }.contains(error.response?.statusCode),
      _ => false,
    };
  }
}

abstract class ImageDownloader {
  static ThumbnailLoadingConfigResolver? _thumbnailLoadingConfigResolver;

  static ThumbnailCoverResolver? _thumbnailCoverResolver;

  static ComicImageLoadingConfigResolver? _comicImageLoadingConfigResolver;

  static void configureSourceImageLoading({
    ThumbnailLoadingConfigResolver? thumbnailLoadingConfig,
    ThumbnailCoverResolver? thumbnailCover,
    ComicImageLoadingConfigResolver? comicImageLoadingConfig,
  }) {
    _thumbnailLoadingConfigResolver = thumbnailLoadingConfig;
    _thumbnailCoverResolver = thumbnailCover;
    _comicImageLoadingConfigResolver = comicImageLoadingConfig;
  }

  @visibleForTesting
  static bool debugShouldRetryImageLoad({
    required int retriesRemaining,
    required bool hasOnLoadFailed,
  }) {
    return _shouldRetryImageLoad(
      retriesRemaining: retriesRemaining,
      hasOnLoadFailed: hasOnLoadFailed,
    );
  }

  static bool _shouldRetryImageLoad({
    required int retriesRemaining,
    required bool hasOnLoadFailed,
  }) {
    return retriesRemaining > 0 && hasOnLoadFailed;
  }

  @visibleForTesting
  static Future<List<int>> debugApplyImageResponseCallback(
    JSInvokable onResponse,
    List<int> buffer,
  ) async {
    final owner = ImageLoadingConfigOwner(onResponse);
    Object? failure;
    StackTrace? failureStack;
    try {
      return await _applyImageResponseCallback(onResponse, buffer, owner);
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
      rethrow;
    } finally {
      owner.dispose(cause: failure, stackTrace: failureStack);
    }
  }

  static Future<List<int>> _applyImageResponseCallback(
    JSInvokable onResponse,
    List<int> buffer,
    ImageLoadingConfigOwner owner,
  ) async {
    final bytes = buffer is Uint8List ? buffer : Uint8List.fromList(buffer);
    dynamic result = onResponse([bytes]);
    if (result is Future) result = await result;
    if (result is List<int>) {
      return result;
    }
    final error = OperationFailure.message('Error: Invalid onResponse result.');
    owner.discard(result, cause: error, stackTrace: error.stackTrace);
    throw error;
  }

  @visibleForTesting
  static Future<Map<String, dynamic>?> debugResolveImageLoadFailure(
    JSInvokable onLoadFailed,
  ) async {
    final owner = ImageLoadingConfigOwner(onLoadFailed);
    Object? failure;
    StackTrace? failureStack;
    try {
      final config = await _resolveImageLoadFailure(onLoadFailed, owner);
      owner.replace(config);
      owner.detach();
      return config;
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
      rethrow;
    } finally {
      owner.dispose(cause: failure, stackTrace: failureStack);
    }
  }

  static Future<Map<String, dynamic>?> _resolveImageLoadFailure(
    JSInvokable onLoadFailed,
    ImageLoadingConfigOwner owner, {
    Object? cause,
    StackTrace? stackTrace,
  }) async {
    dynamic result = onLoadFailed([]);
    if (result is Future) result = await result;
    final config = _normalizeImageLoadConfig(result);
    if (config == null) {
      owner.discard(result, cause: cause, stackTrace: stackTrace);
    }
    return config;
  }

  static Map<String, dynamic>? _normalizeImageLoadConfig(dynamic result) {
    if (result is! Map) {
      return null;
    }
    final config = <String, dynamic>{};
    for (final entry in result.entries) {
      final key = entry.key;
      if (key is! String) {
        return null;
      }
      config[key] = entry.value;
    }
    return config;
  }

  static Future<Map<String, dynamic>?> _recoverThumbnailConfig(
    Map<String, dynamic> configs,
    ImageLoadingConfigOwner owner,
    RequestScope scope,
    _ThumbnailRecoveryBudget budget,
    Object error,
    StackTrace stack,
  ) async {
    if (scope.isCancelled ||
        isRequestCancellation(error) ||
        isJsResourceReleaseFailure(error) ||
        error is ImageLoadingConfigFailure ||
        error is ImageLoadingConfigCleanupFailure ||
        error is ImageHttpCleanupFailure ||
        error is FileSystemException ||
        error is UnsupportedError ||
        (error is FailureDetails && error.kind != FailureKind.failed)) {
      return null;
    }
    final callback = configs['onLoadFailed'];
    if (callback is! JSInvokable || budget.remaining <= 0) return null;
    budget.remaining--;
    owner.discard(error, cause: error, stackTrace: stack);
    final next = await _resolveImageLoadFailure(
      callback,
      owner,
      cause: error,
      stackTrace: stack,
    );
    if (next == null) return null;
    owner.replace(next);
    scope.check();
    return next;
  }

  static ({Object error, StackTrace stack}) _imageFailure(
    Object error,
    StackTrace stack,
    RequestScope? scope,
    ImageLoadingConfigOwner owner,
  ) {
    if (error is ImageHttpCleanupFailure) {
      try {
        // The typed wrapper must not hide a rejected graph from its owner.
        owner.discard(error.cause, cause: error, stackTrace: stack);
      } catch (cleanup, cleanupStack) {
        return (error: cleanup, stack: cleanupStack);
      }
      return (error: error, stack: stack);
    }
    if (scope?.isCancelled == true &&
        !isJsResourceReleaseFailure(error) &&
        error is! ImageLoadingConfigFailure &&
        error is! ImageLoadingConfigCleanupFailure) {
      try {
        // A callback may reject after cancellation with fresh native refs.
        // Release them before replacing its error with normal cancellation.
        owner.discard(error, cause: error, stackTrace: stack);
        scope!.check();
      } catch (cancelOrCleanup, finalStack) {
        return (error: cancelOrCleanup, stack: finalStack);
      }
    }
    return (error: error, stack: stack);
  }

  static Stream<ImageDownloadProgress> loadThumbnail(
    String url,
    String? sourceKey, [
    String? cid,
  ]) {
    final visible = _validating[_thumbnailKey(url, sourceKey, cid)];
    if (visible != null) {
      return Stream.value(
        ImageDownloadProgress(
          currentBytes: visible.length,
          totalBytes: visible.length,
          imageBytes: visible,
        ),
      );
    }
    return _openThumbnail(url, sourceKey, cid, refresh: false);
  }

  // Keep the previous bytes immediately available to a second display while
  // the shared stream is waiting for a conditional HTTP response.
  static final _validating = <String, Uint8List>{};

  /// Share the display stream, its six slots, source callbacks and cleanup.
  /// Only the cover owner may commit a version after its generation checks.
  static Future<ThumbnailRefreshResult> validateThumbnail(
    String url,
    String sourceKey,
    String cid,
    RequestScope scope, {
    ThumbnailValidators? validators,
    Uint8List? cachedBytes,
    bool force = false,
  }) async {
    final validation = (
      validators: validators,
      bytes: cachedBytes,
      force: force,
    );
    // A display already reading from disk can win the first subscription.
    // That cache hit is not a validation. A network response is reusable.
    for (var attempt = 0; attempt < 2; attempt++) {
      scope.check();
      ImageDownloadProgress? result;
      final bytes = await readImageStream(
        _openThumbnail(
          url,
          sourceKey,
          cid,
          refresh: true,
          validation: validation,
        ),
        cancelSignal: scope.whenCancelled,
        checkStop: scope.check,
        onProgress: (event) => result = event,
      );
      final response = result;
      if (bytes == null || response == null) {
        throw StateError('No cover received');
      }
      if (response.validators case final validators?) {
        if (!response.validated) await _validateImage(bytes);
        scope.check();
        return ThumbnailRefreshResult(
          bytes: bytes,
          validators: validators,
          notModified: response.notModified,
          validated: true,
        );
      }
    }
    throw StateError('No network validation response');
  }

  static Future<void> _validateImage(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1);
    try {
      (await codec.getNextFrame()).image.dispose();
    } finally {
      codec.dispose();
    }
  }

  /// Downloads and validates the exact cover before replacing its cached bytes.
  static Stream<ImageDownloadProgress> refreshThumbnail(
    String url,
    String sourceKey,
    String cid,
  ) => _openThumbnail(url, sourceKey, cid, refresh: true);

  static String _thumbnailKey(String url, String? sourceKey, String? cid) =>
      'thumbnail:$url@$sourceKey@$cid';

  static Stream<ImageDownloadProgress> _openThumbnail(
    String url,
    String? sourceKey,
    String? cid, {
    required bool refresh,
    _Validation? validation,
  }) {
    final key = _thumbnailKey(url, sourceKey, cid);
    final requestKey = refresh && validation == null ? 'refresh:$key' : key;
    return _requests.open(
      (scope) => _thumbnails.stream(
        requestKey,
        () => _loadThumbnail(
          url,
          sourceKey,
          cid,
          scope,
          _ThumbnailRecoveryBudget(),
          refresh: refresh,
          validation: validation,
        ),
        scope,
        useFailureCooldown: !refresh,
        bypassFailure: validation?.force ?? false,
      ),
      key: requestKey,
    );
  }

  static final _thumbnails = ThumbnailRequestQueue();
  static int _pendingThumbnailWrites = 0;

  static Future<void> _cacheThumbnail(
    String key,
    Uint8List data,
    ThumbnailValidators? validators,
  ) async {
    final write = CacheManager().writeCacheIfMissing(
      key,
      data,
      validators: validators,
    );
    // Keep a bounded write backlog. Accepted writes are already owned by the
    // cache queue and will finish before its disposal or a later refresh.
    if (_pendingThumbnailWrites >= _thumbnails.maxConcurrent) return write;
    _pendingThumbnailWrites++;
    unawaited(
      write.then<void>(
        (_) => _pendingThumbnailWrites--,
        onError: (Object error, StackTrace stack) {
          _pendingThumbnailWrites--;
          Log.error('Thumbnail cache', error, stack);
        },
      ),
    );
  }

  static Stream<ImageDownloadProgress> _loadThumbnail(
    String url,
    String? sourceKey,
    String? cid,
    RequestScope scope,
    _ThumbnailRecoveryBudget budget, {
    required bool refresh,
    _Validation? validation,
    bool resolveAlias = true,
  }) async* {
    scope.check();
    final cacheKey = thumbnailCacheKey(url, sourceKey, cid);
    if (!refresh) {
      final data =
          await CacheManager().readCache(cacheKey) ??
          (resolveAlias
              ? null
              : await CacheManager().readCache(
                  thumbnailCacheKey(url, sourceKey, null),
                ));
      scope.check();
      if (data != null && data.isNotEmpty) {
        yield ImageDownloadProgress(
          currentBytes: data.length,
          totalBytes: data.length,
          imageBytes: data,
        );
        return;
      }
    }

    var configs = <String, dynamic>{};
    if (sourceKey != null) {
      configs = await _resolveImageConfig(
        () async =>
            await _thumbnailLoadingConfigResolver?.call(sourceKey, url) ?? {},
        scope,
      );
    }
    final owner = ImageLoadingConfigOwner(configs);
    final requestKey = _thumbnailKey(url, sourceKey, cid);
    if (validation?.bytes case final bytes?) _validating[requestKey] = bytes;
    Object? failure;
    StackTrace? failureStack;
    try {
      while (true) {
        Uint8List? downloaded;
        ThumbnailValidators? responseValidators;
        var notModified = false;
        try {
          scope.check();
          configs['headers'] ??= {};
          if (configs['headers']['user-agent'] == null &&
              configs['headers']['User-Agent'] == null) {
            configs['headers']['user-agent'] = webUA;
          }

          if (((configs['url'] as String?) ?? url).startsWith('cover.') &&
              sourceKey != null &&
              cid != null &&
              resolveAlias) {
            final coverUrl = await _thumbnailCoverResolver?.call(
              sourceKey,
              cid,
            );
            scope.check();
            if (coverUrl != null) {
              await for (final event in _loadThumbnail(
                coverUrl,
                sourceKey,
                cid,
                scope,
                budget,
                refresh: refresh,
                validation: validation,
                resolveAlias: false,
              )) {
                if (refresh && event.imageBytes != null) {
                  _thumbnails.clearFailure(_thumbnailKey(url, sourceKey, cid));
                }
                yield event;
              }
              return;
            }
          }

          var requestUrl = (configs['url'] as String?) ?? url;
          if (requestUrl.startsWith('//')) requestUrl = 'https:$requestUrl';
          final method = ((configs['method'] as String?) ?? 'GET')
              .toUpperCase();
          final headers = Map<String, dynamic>.from(configs['headers']);
          final eligible = method == 'GET' && configs['data'] == null;
          final fingerprint = eligible && (cid != null || validation != null)
              ? sha256
                    .convert(
                      utf8.encode(
                        jsonEncode([
                          requestUrl,
                          method,
                          for (final key in headers.keys.toList()..sort())
                            [key.toLowerCase(), headers[key].toString()],
                        ]),
                      ),
                    )
                    .toString()
              : '';
          final prior = validation?.validators;
          final conditional =
              eligible &&
              validation != null &&
              !validation.force &&
              validation.bytes?.isNotEmpty == true &&
              prior != null &&
              prior.requestKey == fingerprint &&
              (prior.etag != null || prior.lastModified != null);
          if (conditional) {
            if (prior.etag != null) headers['If-None-Match'] = prior.etag;
            if (prior.lastModified != null) {
              headers['If-Modified-Since'] = prior.lastModified;
            }
          }
          if (refresh) headers['cache-time'] = 'no';
          final http = ImageHttpClient(
            AppDio.forImages(
              BaseOptions(
                headers: headers,
                method: method,
                responseType: ResponseType.stream,
                validateStatus: (status) =>
                    status != null &&
                    (status >= 200 && status < 300 ||
                        conditional && status == 304),
              ),
            ),
          );

          await for (final event in http.run<ImageDownloadProgress>((
            dio,
          ) async* {
            var req = await dio.request<ResponseBody>(
              requestUrl,
              data: configs['data'],
              cancelToken: scope.cancelToken,
            );
            scope.check();
            var stream =
                req.data?.stream ??
                (throw OperationFailure.message("Error: Empty response body."));
            notModified = req.statusCode == 304;
            responseValidators = ThumbnailValidators(
              requestKey: fingerprint,
              etag:
                  req.headers['etag']?.firstOrNull ??
                  (notModified ? prior?.etag : null),
              lastModified:
                  req.headers['last-modified']?.firstOrNull ??
                  (notModified ? prior?.lastModified : null),
            );
            if (notModified) {
              await stream.drain<void>();
              scope.check();
              downloaded = validation!.bytes!;
              return;
            }
            int? expectedBytes = req.data!.contentLength;
            if (expectedBytes == -1) {
              expectedBytes = null;
            }
            final buffer = BytesBuilder();
            await for (var data in stream) {
              scope.check();
              buffer.add(data);
              if (expectedBytes != null) {
                yield ImageDownloadProgress(
                  currentBytes: buffer.length,
                  totalBytes: expectedBytes,
                );
              }
            }

            var bytes = buffer.takeBytes();
            if (configs['onResponse'] is JSInvokable) {
              final response = await _applyImageResponseCallback(
                configs['onResponse'] as JSInvokable,
                bytes,
                owner,
              );
              bytes = response is Uint8List
                  ? response
                  : Uint8List.fromList(response);
            }

            scope.check();
            if (bytes.isEmpty) {
              throw OperationFailure.message('Error: Empty response body.');
            }
            if (refresh) {
              await _validateImage(bytes);
              scope.check();
            }
            downloaded = bytes;
          })) {
            yield event;
          }
        } catch (error, stack) {
          if (!refresh &&
              !scope.isCancelled &&
              budget.retryGet(configs, error)) {
            await scope.wait(const Duration(milliseconds: 200));
            continue;
          }
          final next = await _recoverThumbnailConfig(
            configs,
            owner,
            scope,
            budget,
            error,
            stack,
          );
          if (next == null) rethrow;
          configs = next;
          continue;
        }
        scope.check();
        final data = downloaded!;
        if (refresh) {
          if (validation == null) {
            await CacheManager().writeCache(cacheKey, data);
          }
          _thumbnails.clearFailure(_thumbnailKey(url, sourceKey, cid));
        } else {
          await _cacheThumbnail(
            cacheKey,
            data,
            cid == null ? null : responseValidators,
          );
        }
        scope.check();
        yield ImageDownloadProgress(
          currentBytes: data.length,
          totalBytes: data.length,
          imageBytes: data,
          validators: responseValidators,
          notModified: notModified,
          validated: refresh,
        );
        return;
      }
    } catch (error, stack) {
      final result = _imageFailure(error, stack, scope, owner);
      failure = result.error;
      failureStack = result.stack;
      Error.throwWithStackTrace(result.error, result.stack);
    } finally {
      if (validation?.bytes != null &&
          identical(_validating[requestKey], validation?.bytes)) {
        _validating.remove(requestKey);
      }
      owner.dispose(cause: failure, stackTrace: failureStack);
    }
  }

  static final _requests = SharedImageRequests<ImageDownloadProgress>();

  /// Cancel and join shared, independent and retired image downloads.
  static Future<void> cancelAllLoadingImages() => _requests.cancelAll();

  static Future<void Function()> prepareForExit() => _requests.prepareForExit();

  static String _comicImageCacheKey(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid,
  ) => "$imageKey@$sourceKey@$cid@$eid";

  /// Encoded look-ahead only needs to know that a valid, non-empty file exists.
  /// Actual image subscribers still receive the original cached bytes.
  static Future<bool> isComicImageCached(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid,
  ) async =>
      await CacheManager().findCache(
        _comicImageCacheKey(imageKey, sourceKey, cid, eid),
      ) !=
      null;

  /// Load a comic image from the network or cache.
  /// The function will prevent multiple requests for the same image.
  static Stream<ImageDownloadProgress> loadComicImage(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid,
  ) {
    final cacheKey = _comicImageCacheKey(imageKey, sourceKey, cid, eid);
    return _requests.open(
      (scope) => _loadComicImage(imageKey, sourceKey, cid, eid, scope: scope),
      key: cacheKey,
    );
  }

  static Stream<ImageDownloadProgress> loadComicImageUnwrapped(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid,
  ) {
    return _requests.open(
      (scope) => _loadComicImage(imageKey, sourceKey, cid, eid, scope: scope),
    );
  }

  static Stream<ImageDownloadProgress> _loadComicImage(
    String imageKey,
    String? sourceKey,
    String cid,
    String eid, {
    RequestScope? scope,
  }) async* {
    scope?.check();
    final cacheKey = _comicImageCacheKey(imageKey, sourceKey, cid, eid);
    final cache = await CacheManager().findCache(cacheKey);

    scope?.check();
    if (cache != null) {
      var data = await cache.readAsBytes();
      scope?.check();
      yield ImageDownloadProgress(
        currentBytes: data.length,
        totalBytes: data.length,
        imageBytes: data,
      );
      return;
    }

    var configs = <String, dynamic>{};
    if (sourceKey != null) {
      Future<Map<String, dynamic>> resolveConfig() async =>
          await _comicImageLoadingConfigResolver?.call(
            sourceKey,
            imageKey,
            cid,
            eid,
          ) ??
          {};
      configs = await _resolveImageConfig(resolveConfig, scope);
    }
    // Adopt the complete result before checking cancellation or interpreting
    // headers: even an unused callback must be released on those early exits.
    final owner = ImageLoadingConfigOwner(configs);
    Object? failure;
    StackTrace? failureStack;
    try {
      var retriesRemaining = 5;
      while (true) {
        try {
          scope?.check();
          configs['headers'] ??= {'user-agent': webUA};

          final http = ImageHttpClient(
            AppDio.forImages(
              BaseOptions(
                headers: configs['headers'],
                method: configs['method'] ?? 'GET',
                responseType: ResponseType.stream,
              ),
            ),
          );

          await for (final event in http.run<ImageDownloadProgress>((
            dio,
          ) async* {
            var req = await dio.request<ResponseBody>(
              configs['url'] ?? imageKey,
              data: configs['data'],
              cancelToken: scope?.cancelToken,
            );
            scope?.check();
            var stream =
                req.data?.stream ??
                (throw OperationFailure.message("Error: Empty response body."));
            int? expectedBytes = req.data!.contentLength;
            if (expectedBytes == -1) {
              expectedBytes = null;
            }
            final buffer = BytesBuilder();
            await for (var data in stream) {
              scope?.check();
              buffer.add(data);
              yield ImageDownloadProgress(
                currentBytes: buffer.length,
                totalBytes: expectedBytes,
              );
            }

            List<int> response = buffer.takeBytes();
            if (configs['onResponse'] is JSInvokable) {
              response = await _applyImageResponseCallback(
                configs['onResponse'] as JSInvokable,
                response,
                owner,
              );
            }

            var data = response is Uint8List
                ? response
                : Uint8List.fromList(response);

            if (configs['modifyImage'] != null) {
              var newData = await modifyImageWithScript(
                data,
                configs['modifyImage'],
              );
              data = newData;
            }

            scope?.check();
            await CacheManager().writeCache(cacheKey, data);
            scope?.check();
            yield ImageDownloadProgress(
              currentBytes: data.length,
              totalBytes: data.length,
              imageBytes: data,
            );
          })) {
            yield event;
          }
          return;
        } catch (error, stack) {
          // Retrying a request cannot repair a failed reference release. Keep
          // that failure observable even if a fallback download would succeed.
          if (isRequestCancellation(error) ||
              isJsResourceReleaseFailure(error) ||
              error is ImageLoadingConfigFailure ||
              error is ImageLoadingConfigCleanupFailure ||
              error is ImageHttpCleanupFailure ||
              error is UnsupportedError ||
              (error is FailureDetails && error.kind != FailureKind.failed)) {
            rethrow;
          }
          // Keep the original rejected graph until the outer owner can release
          // its references. Replacing it here with cancellation loses that graph.
          if (scope?.isCancelled == true) rethrow;
          final onLoadFailedCallback = configs['onLoadFailed'];
          if (onLoadFailedCallback is! JSInvokable ||
              !_shouldRetryImageLoad(
                retriesRemaining: retriesRemaining,
                hasOnLoadFailed: true,
              )) {
            rethrow;
          }
          retriesRemaining--;
          owner.discard(error, cause: error, stackTrace: stack);
          final newConfig = await _resolveImageLoadFailure(
            onLoadFailedCallback,
            owner,
            cause: error,
            stackTrace: stack,
          );
          if (newConfig == null) {
            rethrow;
          }
          // New results can alias the old callbacks. Transfer before release,
          // and retain the new config even if retiring the old one fails.
          owner.replace(newConfig);
          configs = newConfig;
        }
      }
    } catch (error, stack) {
      final result = _imageFailure(error, stack, scope, owner);
      failure = result.error;
      failureStack = result.stack;
      Error.throwWithStackTrace(result.error, result.stack);
    } finally {
      owner.dispose(cause: failure, stackTrace: failureStack);
    }
  }

  static Future<Map<String, dynamic>> _resolveImageConfig(
    Future<Map<String, dynamic>> Function() resolve,
    RequestScope? scope,
  ) async {
    if (scope == null) return resolve();
    Future<Map<String, dynamic>>? resolving;
    try {
      return await scope.run(() => resolving = resolve());
    } catch (_) {
      if (scope.isCancelled && resolving != null) {
        Map<String, dynamic>? discarded;
        try {
          // The cancellation race only ends the caller's wait. Keep ownership
          // of the actual configuration Promise until its result is released.
          discarded = await resolving;
        } catch (error, stack) {
          if (isJsResourceReleaseFailure(error) ||
              error is ImageLoadingConfigFailure ||
              error is ImageLoadingConfigCleanupFailure) {
            // The parser already released its rejected graph. Its cleanup
            // diagnostics must remain visible to the cancellation waiter.
            rethrow;
          }
          // Custom resolvers can reject with raw reference containers too.
          // Suppress the source failure only after those references are freed.
          ImageLoadingConfigOwner(
            error,
          ).dispose(cause: error, stackTrace: stack);
        }
        discardImageLoadingConfig(discarded);
      }
      rethrow;
    }
  }
}
