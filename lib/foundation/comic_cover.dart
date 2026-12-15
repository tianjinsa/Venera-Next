import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:venera_next/network/image_http_client.dart';
import 'package:venera_next/network/image_loading_config.dart';
import 'package:venera_next/network/images.dart';
import 'package:venera_next/network/image_stream.dart';
import 'package:venera_next/network/request_scope.dart';

import 'cache_manager.dart';
import 'cover_cache_record.dart';
import 'js_engine.dart' show isJsResourceReleaseFailure;
import 'log.dart';

@immutable
class ComicCoverIdentity {
  const ComicCoverIdentity(this.sourceKey, this.id);
  final String sourceKey;
  final String id;
  String get storageKey => jsonEncode([sourceKey, id]);
  @override
  bool operator ==(Object other) =>
      other is ComicCoverIdentity &&
      sourceKey == other.sourceKey &&
      id == other.id;
  @override
  int get hashCode => Object.hash(sourceKey, id);
}

class ComicCoverMetadata {
  const ComicCoverMetadata(this.url, this.publish);
  final String url;
  final Future<void> Function(String url, void Function() checkActive) publish;
}

class ComicCoverSnapshot {
  const ComicCoverSnapshot(this.url, this.cacheKey);
  final String url;
  final String? cacheKey;
}

typedef ComicCoverMetadataLoader =
    Future<ComicCoverMetadata?> Function(
      ComicCoverIdentity identity,
      RequestScope scope,
    );
typedef ComicCoverImageLoader =
    Future<ThumbnailRefreshResult> Function(
      String url,
      ComicCoverIdentity identity,
      RequestScope scope,
      CoverCacheRecord? previous,
      Uint8List? cachedBytes,
      bool force,
    );

/// Visible covers own leases. Metadata reads and conditional image requests
/// share two slots, fixed freshness, cancellation and a bounded memory cache.
/// Database/source ownership is captured by the application composition layer.
class ComicCoverManager {
  ComicCoverManager({
    required this.cache,
    required ComicCoverMetadataLoader loadMetadata,
    ComicCoverImageLoader? loadImage,
    Future<void> Function(Uint8List)? validateImage,
    DateTime Function()? now,
    void Function() Function(ComicCoverIdentity)? captureOwner,
    this.pendingSource,
    this.automaticMetadata = true,
    this.captureWrite,
    this.freshness = const Duration(hours: 24),
    this.retryDelay = const Duration(minutes: 5),
  }) : _loadMetadata = loadMetadata,
       _loadImage = loadImage ?? _download,
       _validateImage = validateImage ?? _validate,
       _captureOwner = captureOwner,
       _now = now ?? DateTime.now;

  static ComicCoverManager? instance;
  static final _metadataZone = Object();
  static bool get isRefreshingMetadata => Zone.current[_metadataZone] == true;
  final CacheManager cache;
  final ComicCoverMetadataLoader _loadMetadata;
  final ComicCoverImageLoader _loadImage;
  final Future<void> Function(Uint8List) _validateImage;
  final void Function() Function(ComicCoverIdentity)? _captureOwner;
  final Future<void>? Function(ComicCoverIdentity)? pendingSource;
  final DateTime Function() _now;
  // The fork's display providers already resolve missing addresses. Normal
  // list validation needs no extra source detail call for a working URL.
  final bool automaticMetadata;
  final Future<void> Function(String, void Function()) Function(
    ComicCoverIdentity,
  )?
  captureWrite;
  final Duration freshness;
  final Duration retryDelay;
  final _entries = <ComicCoverIdentity, _CoverEntry>{};
  final _tasks = <Future<void>, RequestScope>{};
  final _cleanupFailures = <Object>[];
  final _waiters = Queue<Completer<void>>();
  int _running = 0;
  bool _held = false;
  bool _closed = false;
  Future<void>? _disposal;
  Future<void Function()>? _preparation;
  bool get isClosed => _closed;

  static Future<ThumbnailRefreshResult> _download(
    String url,
    ComicCoverIdentity identity,
    RequestScope scope,
    CoverCacheRecord? previous,
    Uint8List? bytes,
    bool force,
  ) => ImageDownloader.validateThumbnail(
    url,
    identity.sourceKey,
    identity.id,
    scope,
    validators: previous?.url == url ? previous?.validators : null,
    cachedBytes: bytes,
    force: force,
  );

  static Future<void> _validate(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width <= 0 || descriptor.height <= 0) {
        throw const FormatException('Invalid cover image');
      }
      codec = await descriptor.instantiateCodec(
        targetWidth: descriptor.width > 64 ? 64 : descriptor.width,
        targetHeight: descriptor.height > 64 ? 64 : descriptor.height,
      );
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  _CoverEntry _entry(ComicCoverIdentity identity, String url) {
    final existing = _entries.remove(identity);
    if (existing != null) {
      _entries[identity] = existing;
      if (existing.url.isEmpty) existing.url = url;
      return existing;
    }
    final entry = _CoverEntry(identity, url);
    _entries[identity] = entry;
    _trim(keep: entry);
    return entry;
  }

  // Bulk update checks only offer a candidate. Delay receipt I/O until a
  // visible lease or an explicit refresh owns the request.
  Future<void> _readRecord(_CoverEntry entry, void Function() check) async {
    if (entry.loaded) return;
    final record = await cache.readCoverRecord(entry.identity.storageKey);
    check();
    // A cache clear, expiry or external deletion may leave a receipt.
    final available =
        record != null && await cache.findCache(record.cacheKey) != null;
    check();
    entry.loaded = true;
    if (!available) return;
    entry.record = record;
    entry.url = record.url;
    entry.cacheKey = record.cacheKey == record.thumbnailKey
        ? null
        : record.cacheKey;
    final pending = entry.pendingMetadata;
    if (pending == null ||
        (pending.value.url == record.url && !pending.needsWrite)) {
      entry.nextAttempt = record.checkedAt.add(freshness);
    }
    entry.publish();
  }

  void _trim({_CoverEntry? keep}) {
    if (_entries.length <= 512) return;
    for (final entry in _entries.values.toList()) {
      if (!identical(entry, keep) && entry.leases == 0 && entry.work == null) {
        _entries.remove(entry.identity);
        entry.sequence++;
        entry.timer?.cancel();
        entry.dispose();
      }
      if (_entries.length <= 512) break;
    }
  }

  ComicCoverLease acquire(
    ComicCoverIdentity identity,
    String url, {
    bool stored = false,
    bool addressExpired = false,
  }) {
    if (_closed) throw StateError('Comic covers are closed');
    final entry = _entry(identity, url);
    entry.leases++;
    if (stored) entry.storedLeases++;
    final recover = stored && addressExpired;
    if (recover) entry.expiredLeases++;
    _schedule(entry);
    return ComicCoverLease._(this, entry, stored, recover);
  }

  void _release(_CoverEntry entry) {
    entry.leases--;
    if (entry.leases == 0) {
      entry.timer?.cancel();
      entry.timer = null;
      entry.work?.scope.cancel();
    }
    _trim();
  }

  /// Capture before a source request. Its result is a candidate until the
  /// corresponding image has been decoded and cached by a cover refresh.
  Future<void> Function(String) captureMetadata(
    ComicCoverIdentity identity,
    Future<void> Function(String, void Function()) persist, {
    Set<String> previousUrls = const {},
  }) {
    final entry = _entry(identity, '');
    final sequence = ++entry.metadataSequence;
    final request = RequestScope.current;
    final checkOwner = _captureOwner?.call(identity);
    void check() {
      request?.check();
      checkOwner?.call();
      if (_closed ||
          _held ||
          entry.metadataSequence != sequence ||
          !identical(_entries[identity], entry)) {
        throw const RequestCancelled();
      }
    }

    return (url) async {
      check();
      if (url.trim().isEmpty || url.startsWith('file://')) return;
      // Do not delay metadata consumers behind disk I/O or the startup scan.
      final sameUrl =
          url ==
          (entry.pendingMetadata?.value.url ??
              entry.activeUrl ??
              entry.record?.url);
      final now = _now();
      final needsWrite = previousUrls.any((previous) => previous != url);
      entry.pendingMetadata = (
        needsWrite: needsWrite,
        value: ComicCoverMetadata(url, persist),
        receivedAt: now,
        checkOwner: checkOwner,
      );
      if (!sameUrl) {
        entry.sequence++;
        entry.nextAttempt = now;
        entry.work?.scope.cancel();
      } else if (needsWrite && entry.record?.url == url) {
        // A restored item can point at an older URL even during freshness.
        entry.nextAttempt = now;
      }
      _schedule(entry);
    };
  }

  /// An already mounted list tile received a replacement URL. Avoid treating
  /// a newly mounted stale list snapshot as authoritative over a newer read.
  void offerUrl(ComicCoverIdentity identity, String url) {
    if (_closed ||
        _held ||
        identity.sourceKey == 'local' ||
        url.isEmpty ||
        url.startsWith('file://')) {
      return;
    }
    final entry = _entries[identity];
    if (entry?.pendingMetadata?.value.url == url || entry?.record?.url == url) {
      return;
    }
    try {
      final publish =
          captureWrite?.call(identity) ?? (_, check) async => check();
      unawaited(
        captureMetadata(identity, publish)(url).catchError((
          Object error,
          StackTrace stack,
        ) {
          if (error is! RequestCancelled) Log.error('Cover URL', error, stack);
        }),
      );
    } catch (error, stack) {
      Log.error('Cover URL', error, stack);
    }
  }

  void _schedule(_CoverEntry entry) {
    if (_closed ||
        _held ||
        _cleanupFailures.isNotEmpty ||
        entry.leases == 0 ||
        entry.work != null) {
      return;
    }
    entry.timer?.cancel();
    final delay = entry.nextAttempt?.difference(_now()) ?? Duration.zero;
    if (delay > Duration.zero) {
      entry.timer = Timer(delay, () => _schedule(entry));
      return;
    }
    _start(entry, false).catchError((Object error, StackTrace stack) {
      if (shouldReportRequestFailure(error)) {
        Log.error('Cover refresh', error, stack);
      }
    });
  }

  ComicCoverSnapshot? snapshotFor(ComicCoverIdentity identity) {
    final entry = _entries[identity];
    return entry == null ? null : ComicCoverSnapshot(entry.url, entry.cacheKey);
  }

  void reportMissingVersion(ComicCoverIdentity identity, String cacheKey) {
    final entry = _entries[identity];
    if (_closed || entry == null || entry.cacheKey != cacheKey) return;
    entry.cacheKey = null;
    entry.record = null;
    entry.nextAttempt = null;
    entry.publish();
    _schedule(entry);
  }

  Future<void> refresh(
    ComicCoverIdentity identity,
    String url, {
    RequestScope? parent,
  }) async {
    if (_closed || _held) throw const RequestCancelled();
    if (_cleanupFailures.isNotEmpty) {
      throw ComicCoverCleanupFailure(_cleanupFailures);
    }
    parent?.check();
    final entry = _entry(identity, url);
    entry.leases++;
    final lease = ComicCoverLease._(this, entry);
    try {
      final pending = entry.work;
      if (pending != null) {
        try {
          await pending.done;
        } catch (error) {
          // Re-entry can replace a retired owner. A manual request can also
          // fetch a new address when only a previously supplied URL was tried.
          // Share an actual source attempt, including its failures.
          final retired =
              pending.scope.isCancelled && isRequestCancellation(error);
          final staleCandidate =
              pending.usedCandidate &&
              !pending.scope.isCancelled &&
              !_cleanupFailure(error) &&
              shouldReportRequestFailure(error);
          if (!retired && !staleCandidate) rethrow;
        }
        parent?.check();
        // A freshness-only check did not satisfy a forced read.
        if (pending.validated) return;
      }
      parent?.check();
      if (_closed || _held) throw const RequestCancelled();
      await _start(lease._entry, true, parent: parent);
    } finally {
      lease.release();
    }
  }

  Future<void> _start(_CoverEntry entry, bool force, {RequestScope? parent}) {
    if (entry.work case final pending?) return pending.done;
    final scope = RequestScope(
      parent: parent,
      timeout: const Duration(seconds: 45),
      bypassCache: true,
    );
    final attempt = entry.work = _CoverRefresh(scope);
    final work = attempt.done = Future<void>.microtask(
      () => _run(entry, attempt, force),
    );
    _tasks[work] = scope;
    void finished() {
      _tasks.remove(work);
      entry.work = null;
      scope.dispose();
      _schedule(entry);
      _trim();
    }

    work.then<void>(
      (_) => finished(),
      onError: (Object error, StackTrace _) {
        if (_cleanupFailure(error)) _cleanupFailures.add(error);
        finished();
      },
    );
    return work;
  }

  Future<void> _acquireSlot(RequestScope scope) async {
    scope.check();
    if (_running < 2) {
      _running++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    try {
      await scope.runToCompletion(
        () => Future.any([
          waiter.future,
          scope.whenCancelled.then<void>((_) => scope.check()),
        ]),
      );
    } catch (_) {
      if (!_waiters.remove(waiter)) _releaseSlot();
      rethrow;
    }
  }

  void _releaseSlot() {
    if (_waiters.isEmpty) {
      _running--;
    } else {
      _waiters.removeFirst().complete();
    }
  }

  Future<ComicCoverMetadata?> _readMetadata(
    _CoverEntry entry,
    RequestScope scope,
  ) => runZoned(
    () => scope.runToCompletion(() => _loadMetadata(entry.identity, scope)),
    zoneValues: {_metadataZone: true},
  );

  Future<void> _run(
    _CoverEntry entry,
    _CoverRefresh attempt,
    bool force,
  ) async {
    final scope = attempt.scope;
    var slot = false;
    int? sequence;
    void Function()? ownerCheck;
    void check() {
      scope.check();
      ownerCheck?.call();
      if (_closed ||
          _held ||
          (sequence != null && entry.sequence != sequence)) {
        throw const RequestCancelled();
      }
    }

    try {
      ownerCheck = _captureOwner?.call(entry.identity);
      // Reserve in visibility order, before asynchronous cache lookups can
      // reorder the queue. Retired waiters should not touch disk at all.
      await _acquireSlot(scope);
      slot = true;
      check();
      await _readRecord(entry, check);
      check();
      if (!force && entry.nextAttempt?.isAfter(_now()) == true) return;
      // Keep cached versions available, but don't occupy the two refresh
      // slots with waiters on the same slow source.
      final initializing = pendingSource?.call(entry.identity);
      if (initializing != null) {
        _releaseSlot();
        slot = false;
        await scope.run(() => initializing);
        check();
        await _acquireSlot(scope);
        slot = true;
        check();
      }
      sequence = ++entry.sequence;
      if (force) entry.metadataSequence++;
      final pending = entry.pendingMetadata;
      ComicCoverMetadata? metadata;
      if (!force &&
          pending != null &&
          pending.receivedAt.add(freshness).isAfter(_now())) {
        try {
          pending.checkOwner?.call();
          metadata = pending.value;
          attempt.usedCandidate = true;
        } on RequestCancelled {
          // The current source or database must supply a fresh candidate.
        }
      }
      // History has its own address recovery. A saved favorite may also
      // outlive its address before it ever has a usable disk receipt.
      if (metadata == null &&
          !force &&
          !automaticMetadata &&
          entry.storedLeases > 0 &&
          !entry.url.startsWith('cover.')) {
        final key = thumbnailCacheKey(
          entry.url,
          entry.identity.sourceKey,
          entry.identity.id,
        );
        final ordinary = entry.record == null
            ? await cache.readThumbnailRecord(entry.url, key)
            : null;
        check();
        if (ordinary != null &&
            ordinary.checkedAt.add(freshness).isAfter(_now())) {
          entry.nextAttempt = ordinary.checkedAt.add(freshness);
          return;
        }
        if (entry.expiredLeases > 0 ||
            entry.record != null ||
            ordinary != null ||
            await cache.findCache(key) != null) {
          check();
          if (entry.storedLeases > 0) {
            metadata = await _readMetadata(entry, scope);
          }
        }
      }
      if (metadata == null && (force || automaticMetadata)) {
        metadata = await _readMetadata(entry, scope);
      }
      check();
      final url = metadata?.url ?? entry.url;
      if (url.isEmpty || url.startsWith('file://')) {
        throw const FormatException('Invalid cover URL');
      }
      entry.activeUrl = url;
      final thumbnailKey = thumbnailCacheKey(
        url,
        entry.identity.sourceKey,
        entry.identity.id,
      );
      var previous = entry.record;
      Uint8List? oldBytes;
      if (previous?.url == url) {
        oldBytes = await cache.readCache(previous!.cacheKey);
        check();
      }
      // A cold display (including source recovery) just fetched these bytes.
      // Reuse that exact response for backfill; a plain tile only needs its
      // deadline. Keep using the original, resized provider for that case.
      if (!force && oldBytes == null) {
        previous = await cache.readThumbnailRecord(url, thumbnailKey);
        check();
        if (previous != null) {
          final next = previous.checkedAt.add(freshness);
          if (next.isAfter(_now()) && metadata == null) {
            entry.nextAttempt = next;
            return;
          }
          oldBytes = await cache.readCache(thumbnailKey);
          check();
        }
      }
      oldBytes ??= await cache.readCache(thumbnailKey);
      check();
      final recent =
          !force &&
          previous != null &&
          previous.url == url &&
          oldBytes != null &&
          previous.checkedAt.add(freshness).isAfter(_now());
      final result = recent
          ? ThumbnailRefreshResult(
              bytes: oldBytes,
              validators: previous.validators,
              notModified: previous.cacheKey != thumbnailKey,
            )
          : await runZoned(
              () => scope.runToCompletion(
                () => _loadImage(
                  url,
                  entry.identity,
                  scope,
                  previous,
                  oldBytes,
                  force,
                ),
              ),
              zoneValues: {_metadataZone: true},
            );
      check();
      final unchanged =
          result.notModified && previous != null && oldBytes != null;
      // The shared downloader validates inside the source retry boundary.
      final promote =
          unchanged &&
          previous.cacheKey == thumbnailKey &&
          metadata != null &&
          url != entry.url;
      if ((!unchanged && !result.validated) || promote) {
        await _validateImage(result.bytes);
        check();
      }
      final contentKey = unchanged && !promote
          ? previous.cacheKey
          : 'cover:${entry.identity.storageKey}:${await _digest(result.bytes)}';
      check();
      if (contentKey != previous?.cacheKey ||
          oldBytes == null ||
          await cache.findCache(contentKey) == null) {
        // A 304 may have arrived after the cached file was evicted.
        check();
        await cache.writeCache(contentKey, result.bytes);
        check();
        if (await cache.findCache(contentKey) == null) {
          throw StateError('Validated cover was evicted before publication');
        }
        check();
      }
      // Two source reads can return the same address while its GET is
      // running. Use the latest captured owners without restarting the GET.
      final publication = entry.pendingMetadata;
      if (publication != null &&
          publication != pending &&
          publication.value.url == url) {
        publication.checkOwner?.call();
        metadata = publication.value;
      }
      await metadata?.publish(url, check);
      check();
      final record = CoverCacheRecord(
        url: url,
        cacheKey: contentKey,
        thumbnailKey: thumbnailKey,
        checkedAt: recent ? previous.checkedAt : _now(),
        validators: result.validators,
      );
      await cache.writeCoverRecord(
        entry.identity.storageKey,
        record,
        checkActive: check,
      );
      check();
      attempt.validated = true;
      if (identical(entry.pendingMetadata, publication)) {
        entry.pendingMetadata = null;
      }
      entry.record = record;
      entry.url = url;
      entry.cacheKey = contentKey == thumbnailKey ? null : contentKey;
      entry.nextAttempt = record.checkedAt.add(freshness);
      if (!unchanged || metadata != null) entry.publish();
    } catch (error) {
      if ((!scope.isCancelled || scope.timedOut) &&
          !_closed &&
          !_held &&
          (sequence == null || entry.sequence == sequence)) {
        entry.nextAttempt = _now().add(retryDelay);
      }
      rethrow;
    } finally {
      entry.activeUrl = null;
      if (slot) _releaseSlot();
    }
  }

  static Future<String> _digest(Uint8List bytes) async {
    String hash() => sha256.convert(bytes).toString();
    return bytes.length < 128 * 1024 ? hash() : Isolate.run(hash);
  }

  static bool _cleanupFailure(Object error) =>
      isJsResourceReleaseFailure(error) ||
      error is ImageStreamCleanupFailure ||
      error is ImageHttpCleanupFailure ||
      error is ImageLoadingConfigFailure ||
      error is ImageLoadingConfigCleanupFailure;

  @visibleForTesting
  Future<void> waitForIdle() => _join();

  Future<void> _join() async {
    final failures = Set<Object>.identity()..addAll(_cleanupFailures);
    await Future.wait(
      _tasks.keys.toList().map(
        (work) => work.then<void>(
          (_) {},
          onError: (Object error, StackTrace _) {
            if (_cleanupFailure(error)) failures.add(error);
          },
        ),
      ),
    );
    if (failures.isNotEmpty) throw ComicCoverCleanupFailure(failures);
  }

  Future<void Function()> prepareForExit() =>
      _preparation ??= _prepareForExit();
  Future<void Function()> _prepareForExit() async {
    _held = true;
    for (final entry in _entries.values) {
      entry.timer?.cancel();
    }
    for (final scope in _tasks.values.toList()) {
      scope.cancel();
    }
    var released = false;
    void release() {
      if (released || _closed) return;
      released = true;
      _held = false;
      _preparation = null;
      for (final entry in _entries.values.toList()) {
        entry.pendingMetadata = null;
        entry.nextAttempt = _now();
        _schedule(entry);
      }
    }

    try {
      await _join();
      return release;
    } catch (_) {
      release();
      rethrow;
    }
  }

  Future<void> dispose() => _disposal ??= _dispose();
  Future<void> _dispose() async {
    _closed = true;
    for (final entry in _entries.values) {
      entry.timer?.cancel();
    }
    for (final scope in _tasks.values.toList()) {
      scope.cancel();
    }
    await _join();
    for (final entry in _entries.values) {
      entry.dispose();
    }
    _entries.clear();
    if (identical(instance, this)) instance = null;
  }
}

class ComicCoverCleanupFailure implements Exception {
  ComicCoverCleanupFailure(Iterable<Object> failures)
    : failures = List.unmodifiable(failures);
  final List<Object> failures;
  @override
  String toString() => 'Cover cleanup failed: ${failures.join('; ')}';
}

class ComicCoverLease {
  ComicCoverLease._(
    this._manager,
    this._entry, [
    this._stored = false,
    this._expired = false,
  ]);
  final bool _expired;
  final bool _stored;
  final ComicCoverManager _manager;
  final _CoverEntry _entry;
  bool _released = false;
  ComicCoverSnapshot get snapshot =>
      ComicCoverSnapshot(_entry.url, _entry.cacheKey);
  Listenable get changes => _entry;
  void release() {
    if (_released) return;
    _released = true;
    if (_stored) _entry.storedLeases--;
    if (_expired) _entry.expiredLeases--;
    _manager._release(_entry);
  }
}

class _CoverRefresh {
  _CoverRefresh(this.scope);
  final RequestScope scope;
  late final Future<void> done;
  bool usedCandidate = false;
  bool validated = false;
}

class _CoverEntry extends ChangeNotifier {
  _CoverEntry(this.identity, this.url);
  final ComicCoverIdentity identity;
  String url;
  String? cacheKey;
  ({
    ComicCoverMetadata value,
    bool needsWrite,
    DateTime receivedAt,
    void Function()? checkOwner,
  })?
  pendingMetadata;
  CoverCacheRecord? record;
  bool loaded = false;
  String? activeUrl;
  int leases = 0;
  int storedLeases = 0;
  int expiredLeases = 0;
  int sequence = 0;
  int metadataSequence = 0;
  DateTime? nextAttempt;
  _CoverRefresh? work;
  Timer? timer;

  void publish() => notifyListeners();
}
