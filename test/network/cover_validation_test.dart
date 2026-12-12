import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/comic_cover.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';
import 'package:venera_next/network/images.dart';
import 'package:venera_next/network/request_scope.dart';

import '../support/cover_cache_fixture.dart';

class _Recovery extends JSInvokable {
  _Recovery(this.url);
  final String url;
  int calls = 0;
  int disposed = 0;
  @override
  dynamic invoke(List args, [dynamic thisVal]) {
    calls++;
    return {
      'url': url,
      'headers': {'X-Source': 'recovered'},
    };
  }

  @override
  void destroy() => disposed++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (Platform.isWindows || Platform.isLinux) await rhttp.Rhttp.init();
  });

  const id = ComicCoverIdentity('source', 'comic');
  const modified = 'Tue, 08 Dec 2026 10:00:00 GMT';
  late HttpServer server;
  late CacheManager cache;
  late ComicCoverManager manager;
  late DateTime now;
  late Uint8List png;
  late String etag;
  late int metadataCalls;
  ComicCoverMetadata? candidate;
  late List<HttpRequest> requests;
  late int peak, active;
  Completer<void>? gate;
  String url([String path = 'cover']) =>
      'http://127.0.0.1:${server.port}/$path';

  setUp(() async {
    final previous = CacheManager.instance;
    final initialized = App.isInitialized;
    final proxy = appdata.settings['proxy'];
    App.isInitialized = false;
    appdata.settings['proxy'] = 'direct';
    final root = Directory.systemTemp.createTempSync('validation-');
    cache = CacheManager.open(dataPath: root.path, cacheRoot: root.path);
    CacheManager.instance = cache;
    now = DateTime.now();
    metadataCalls = 0;
    candidate = null;
    manager = ComicCoverManager(
      cache: cache,
      automaticMetadata: false,
      now: () => now,
      loadMetadata: (_, _) async {
        metadataCalls++;
        return candidate;
      },
    );
    requests = [];
    png = coverPng(75);
    etag = '"1"';
    active = peak = 0;
    gate = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request);
      if (++active > peak) peak = active;
      try {
        await gate?.future;
        final response = request.response;
        response.headers.set('ETag', etag);
        response.headers.set('Last-Modified', modified);
        if (request.uri.path == '/flaky' && requests.length == 1) {
          response.statusCode = 503;
        } else if (request.uri.path == '/busy') {
          response.headers.set('Retry-After', '120');
          response.statusCode = 503;
        } else if (request.uri.path == '/gone') {
          response.statusCode = 410;
        } else if (request.uri.path == '/bad') {
          response.add([1, 2, 3]);
        } else if (request.uri.path == '/fail') {
          response.statusCode = 503;
        } else if (request.headers.value('If-None-Match') == etag) {
          response.statusCode = 304;
        } else {
          response.add(png);
        }
        await response.close();
      } finally {
        active--;
      }
    });
    addTearDown(() async {
      if (gate?.isCompleted == false) gate!.complete();
      await manager.dispose();
      await ImageDownloader.cancelAllLoadingImages();
      ImageDownloader.configureSourceImageLoading();
      await server.close(force: true);
      await cache.dispose();
      CacheManager.instance = previous;
      App.isInitialized = initialized;
      appdata.settings['proxy'] = proxy;
      await root.delete(recursive: true);
    });
  });

  Future<Uint8List> display(String address) async =>
      (await ImageDownloader.loadThumbnail(
        address,
        'source',
        'comic',
      ).last).imageBytes!;

  Future<void> until(FutureOr<bool> Function() condition) async {
    for (var i = 0; i < 500; i++) {
      if (await condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('Cover work did not settle');
  }

  Future<void> paintCover(String address) async {
    final provider = ResizeImage(
      CachedImageProvider(address, sourceKey: 'source', cid: 'comic'),
      width: 100,
      policy: ResizeImagePolicy.fit,
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    final done = Completer<void>();
    final listener = ImageStreamListener((info, _) {
      info.dispose();
      done.complete();
    }, onError: done.completeError);
    stream.addListener(listener);
    try {
      await done.future.timeout(const Duration(seconds: 5));
    } finally {
      stream.removeListener(listener);
      await provider.evict();
    }
  }

  test(
    'a corrupt disk hit is replaced once for both resized consumers',
    () async {
      final address = url();
      final key = '$address@source@comic';
      await cache.writeCache(key, Uint8List.fromList([1, 2, 3]));
      await Future.wait([paintCover(address), paintCover(address)]);
      expect(await cache.readCache(key), png);
      expect(requests, hasLength(1));
      await paintCover(address);
      expect(requests, hasLength(1));
    },
  );

  test('a corrupt validated alias removes only its unusable version', () async {
    final address = url();
    await manager.refresh(id, address);
    final version = manager.snapshotFor(id)!.cacheKey!;
    await cache.writeCache(version, Uint8List.fromList([1, 2, 3]));
    await paintCover(address);
    expect(await cache.findCache(version), isNull);
    expect(await cache.readCoverRecord(id.storageKey), isNull);
    expect(await cache.readCache('$address@source@comic'), png);
    expect(requests, hasLength(2));
  });

  test('a server Retry-After suppresses the short transport retry', () async {
    await expectLater(display(url('busy')), throwsA(anything));
    expect(requests, hasLength(1));
  });

  test(
    'a transient 503 gets one shared retry before the failure cooldown',
    () async {
      final address = url('flaky');
      await Future.wait([paintCover(address), paintCover(address)]);
      expect(requests, hasLength(2));
      final lease = manager.acquire(id, address);
      await manager.waitForIdle();
      expect(requests, hasLength(2));
      lease.release();
    },
  );

  test(
    'persistent 503 exhausts one retry and repeated opens respect cooldown',
    () async {
      final address = url('fail');
      await expectLater(display(address), throwsA(anything));
      await expectLater(display(address), throwsA(anything));
      expect(requests, hasLength(2));
    },
  );

  test(
    'two visible saved covers recover one expired URL on a cold cache',
    () async {
      final address = url('gone');
      await expectLater(
        paintCover(address),
        throwsA(predicate(CachedImageProvider.isExpiredAddress)),
      );
      final saves = <String>[];
      candidate = ComicCoverMetadata(url('new'), (cover, check) async {
        check();
        saves.add(cover);
      });
      final a = manager.acquire(
        id,
        address,
        stored: true,
        addressExpired: true,
      );
      final b = manager.acquire(
        id,
        address,
        stored: true,
        addressExpired: true,
      );
      await manager.waitForIdle();
      expect(metadataCalls, 1);
      expect(saves, [url('new')]);
      expect(requests.map((request) => request.uri.path), ['/gone', '/new']);
      expect(a.snapshot.cacheKey, isNotNull);
      expect(b.snapshot.cacheKey, a.snapshot.cacheKey);
      a.release();
      b.release();
    },
  );

  test('late corruption report cannot erase a newer thumbnail', () async {
    final address = url();
    final key = '$address@source@comic';
    final invalid = Uint8List.fromList([1, 2, 3]);
    await cache.writeCache(key, invalid);
    final read = (await cache.readCache(key))!;
    await cache.writeCache(key, png);
    await cache.discardCorruptThumbnail(key, read);
    expect(await display(address), png);
    expect(requests, isEmpty);
  });

  test(
    're-entering during a cancelled validation can acquire the same URL',
    () async {
      final address = url();
      gate = Completer<void>();
      final gone = manager.acquire(id, address);
      await until(() => requests.isNotEmpty);
      gone.release();
      final back = manager.acquire(id, address);
      gate!.complete();
      await until(() => back.snapshot.cacheKey != null);
      await manager.waitForIdle();
      expect(requests, hasLength(2));
      back.release();
    },
  );

  test(
    'a cold display and a duplicate lease issue one GET and zero detail requests',
    () async {
      final address = url();
      final bytes = await Future.wait([display(address), display(address)]);
      expect(bytes, [png, png]);
      await cache.readThumbnailRecord(address, '$address@source@comic');
      final a = manager.acquire(id, address);
      final b = manager.acquire(id, address);
      await manager.waitForIdle();
      expect(requests, hasLength(1));
      expect(metadataCalls, 0);
      a.release();
      b.release();
      now = now.add(const Duration(hours: 25));
      final stale = manager.acquire(id, address);
      await manager.waitForIdle();
      expect(requests, hasLength(2));
      expect(requests.last.headers.value('if-none-match'), etag);
      expect(requests.last.headers.value('if-modified-since'), modified);
      expect(await display(address), png);
      expect(requests, hasLength(2));
      expect(metadataCalls, 0);
      stale.release();
    },
  );

  test(
    'stored rows check a changed address only after their response expires',
    () async {
      final address = url();
      await display(address);
      final saves = <String>[];
      candidate = ComicCoverMetadata(url('new'), (cover, check) async {
        check();
        saves.add(cover);
      });
      final fresh = manager.acquire(id, address, stored: true);
      await manager.waitForIdle();
      expect(metadataCalls, 0);
      expect(requests, hasLength(1));
      fresh.release();
      now = now.add(const Duration(hours: 25));
      final a = manager.acquire(id, address, stored: true);
      final b = manager.acquire(id, address, stored: true);
      await manager.waitForIdle();
      expect(metadataCalls, 1);
      expect(saves, [url('new')]);
      expect(requests.map((request) => request.uri.path), ['/cover', '/new']);
      expect(requests.last.headers.value('If-None-Match'), isNull);
      expect(a.snapshot.url, url('new'));
      expect(b.snapshot.cacheKey, a.snapshot.cacheKey);
      a.release();
      b.release();
    },
  );

  test(
    'a 304 racing disk eviction restores the validated bytes with no extra GET',
    () async {
      final address = url();
      await manager.refresh(id, address);
      final key = manager.snapshotFor(id)!.cacheKey!;
      now = now.add(const Duration(hours: 25));
      gate = Completer<void>();
      final lease = manager.acquire(id, address);
      await until(() => requests.length == 2);
      expect(requests.last.headers.value('If-None-Match'), etag);
      await cache.delete(key);
      gate!.complete();
      await manager.waitForIdle();
      expect(lease.snapshot.cacheKey, key);
      expect(await cache.readCache(key), png);
      expect(requests, hasLength(2));
      lease.release();
    },
  );

  test(
    'metadata arriving during the same image request shares its bytes',
    () async {
      final address = url();
      final saves = <String>[];
      gate = Completer<void>();
      final lease = manager.acquire(id, address);
      await until(() => requests.isNotEmpty);
      await manager.captureMetadata(id, (cover, check) async {
        check();
        saves.add(cover);
      })(address);
      gate!.complete();
      await manager.waitForIdle();
      expect(requests, hasLength(1));
      expect(saves, [address]);
      expect(await cache.readCache(lease.snapshot.cacheKey!), png);
      lease.release();
    },
  );

  test(
    '304 renews the receipt without a new version, 200 at the same URL replaces it',
    () async {
      final address = url();
      await manager.refresh(id, address);
      final original = (await cache.readCoverRecord(id.storageKey))!;
      final file = (await cache.findCache(original.cacheKey))!;
      final modifiedBefore = await file.lastModified();
      now = now.add(const Duration(hours: 25));
      final a = manager.acquire(id, address);
      await manager.waitForIdle();
      final renewed = (await cache.readCoverRecord(id.storageKey))!;
      expect(
        renewed.checkedAt.millisecondsSinceEpoch,
        now.millisecondsSinceEpoch,
      );
      expect(renewed.cacheKey, original.cacheKey);
      expect(await file.lastModified(), modifiedBefore);
      expect(requests, hasLength(2));
      a.release();
      now = now.add(const Duration(hours: 25));
      png = coverPng(129);
      etag = '"2"';
      final b = manager.acquire(id, address);
      await manager.waitForIdle();
      expect(b.snapshot.cacheKey, isNot(original.cacheKey));
      expect(await display(address), png);
      expect(requests, hasLength(3));
      expect(metadataCalls, 1);
      b.release();
    },
  );

  test('source config changes and missing bytes suppress validators', () async {
    final scope = RequestScope();
    addTearDown(scope.dispose);
    final address = url();
    final result = await ImageDownloader.validateThumbnail(
      address,
      'source',
      'comic',
      scope,
    );
    await ImageDownloader.validateThumbnail(
      address,
      'source',
      'comic',
      scope,
      validators: result.validators,
    );
    ImageDownloader.configureSourceImageLoading(
      thumbnailLoadingConfig: (_, _) => {
        'headers': {'X-Source': 'new'},
        'url': url('signed'),
      },
    );
    await ImageDownloader.validateThumbnail(
      address,
      'source',
      'comic',
      scope,
      validators: result.validators,
      cachedBytes: result.bytes,
    );
    expect(requests, hasLength(3));
    for (final request in requests) {
      expect(request.headers.value('If-None-Match'), isNull);
      expect(request.headers.value('If-Modified-Since'), isNull);
    }
    expect(requests.last.headers.value('X-Source'), 'new');
  });

  test(
    'source recovery validates the new URL once and backfills after disk success',
    () async {
      final address = url();
      await manager.refresh(id, address);
      final before = manager.snapshotFor(id)!;
      final recovery = _Recovery(url('good'));
      ImageDownloader.configureSourceImageLoading(
        thumbnailLoadingConfig: (_, _) => {
          'url': url('bad'),
          'onLoadFailed': recovery,
        },
      );
      final saved = <String>[];
      await manager.captureMetadata(id, (address, check) async {
        check();
        saved.add(address);
      })(url('replacement'));
      final a = manager.acquire(id, address);
      final b = manager.acquire(id, address);
      expect(a.snapshot.url, before.url);
      await manager.waitForIdle();
      expect(saved, [url('replacement')]);
      expect(a.snapshot.url, url('replacement'));
      expect(b.snapshot.cacheKey, a.snapshot.cacheKey);
      expect(requests.map((r) => r.uri.path), ['/cover', '/bad', '/good']);
      expect(requests.last.headers.value('X-Source'), 'recovered');
      expect(recovery.calls, 1);
      expect(recovery.disposed, 1);
      a.release();
      b.release();
    },
  );

  test(
    'the display recovery response supplies the candidate without a second request',
    () async {
      final address = url('fail');
      final recovery = _Recovery(url('recovered'));
      ImageDownloader.configureSourceImageLoading(
        thumbnailLoadingConfig: (_, _) => {'onLoadFailed': recovery},
      );
      final saved = <String>[];
      await manager.captureMetadata(id, (address, check) async {
        check();
        saved.add(address);
      })(address);
      expect(await display(address), png);
      final lease = manager.acquire(id, address);
      await manager.waitForIdle();
      expect(saved, [address]);
      expect(requests.map((r) => r.uri.path), ['/fail', '/recovered']);
      expect(recovery.calls, 1);
      lease.release();
    },
  );

  test(
    'two validation slots share the display queue; last offscreen lease cancels',
    () async {
      gate = Completer<void>();
      final leases = [
        for (var i = 0; i < 10; i++)
          manager.acquire(ComicCoverIdentity('source', '$i'), url('stale-$i')),
      ];
      await until(() => requests.length >= 2);
      final displays = [
        for (var i = 0; i < 6; i++)
          ImageDownloader.loadThumbnail(
            url('ordinary-$i'),
            'source',
            'normal-$i',
          ).last,
      ];
      await until(() => requests.length >= 6);
      expect(
        requests.where((r) => r.uri.path.startsWith('/stale')),
        hasLength(2),
      );
      expect(peak, 6);
      for (final lease in leases.skip(2)) {
        lease.release();
      }
      gate!.complete();
      await Future.wait(displays);
      await manager.waitForIdle();
      for (final lease in leases.take(2)) {
        lease.release();
      }
      expect(requests, hasLength(8));
      expect(metadataCalls, 0);
    },
  );

  test(
    'cancel during transfer keeps old bytes and never publishes a stale result',
    () async {
      final address = url();
      await manager.refresh(id, address);
      final old = manager.snapshotFor(id)!;
      gate = Completer<void>();
      await manager.captureMetadata(id, (_, _) async => fail('late write'))(
        url('late'),
      );
      final a = manager.acquire(id, address);
      final b = manager.acquire(id, address);
      await until(() => requests.length == 2);
      a.release();
      expect(b.snapshot.cacheKey, old.cacheKey);
      b.release();
      await manager.waitForIdle().timeout(const Duration(seconds: 5));
      gate!.complete();
      expect(await cache.readCache(old.cacheKey!), png);
      expect((await cache.readCoverRecord(id.storageKey))!.url, address);
    },
  );
  test('alias recovery is shared with the resolved URL validation', () async {
    var lookups = 0;
    final saves = <String>[];
    ImageDownloader.configureSourceImageLoading(
      thumbnailCover: (_, _) async {
        lookups++;
        await manager.captureMetadata(id, (address, check) async {
          check();
          saves.add(address);
        })(url('resolved'));
        return url('resolved');
      },
    );
    expect(await display('cover.alias'), png);
    final lease = manager.acquire(id, 'cover.alias');
    await manager.waitForIdle();
    expect(requests, hasLength(1));
    expect(lookups, 1);
    expect(saves, [url('resolved')]);
    lease.release();
  });

  test(
    'a failed candidate stays on cooldown and shares the offline copy',
    () async {
      final address = url();
      await manager.refresh(id, address);
      final old = manager.snapshotFor(id)!;
      await manager.captureMetadata(
        id,
        (_, _) async => fail('broken candidate published'),
      )(url('fail'));
      final a = manager.acquire(id, address);
      await manager.waitForIdle();
      a.release();
      now = now.add(const Duration(minutes: 4));
      final b = manager.acquire(id, address);
      await manager.waitForIdle();
      expect(b.snapshot.url, old.url);
      expect(b.snapshot.cacheKey, old.cacheKey);
      expect(await display(address), png);
      expect(requests, hasLength(2));
      b.release();
    },
  );

  test(
    'cache loss during freshness triggers one unconditional replacement',
    () async {
      final address = url();
      await manager.refresh(id, address);
      final before = manager.snapshotFor(id)!;
      await cache.delete(before.cacheKey!);
      png = coverPng(110);
      final lease = manager.acquire(id, address);
      manager.reportMissingVersion(id, before.cacheKey!);
      await manager.waitForIdle();
      expect(requests, hasLength(2));
      expect(requests.last.headers.value('If-None-Match'), isNull);
      expect(lease.snapshot.cacheKey, isNot(before.cacheKey));
      expect(await display(address), png);
      lease.release();
    },
  );
}
