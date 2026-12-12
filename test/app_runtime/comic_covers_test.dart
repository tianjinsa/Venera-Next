import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/app_runtime/comic_covers.dart';
import 'package:venera_next/features/comic_source/comic_metadata.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/favorites/favorites.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/comic_cover.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/network/images.dart';
import 'package:venera_next/network/request_scope.dart';

import '../support/cover_cache_fixture.dart';

class _Source extends Fake implements ComicSource {
  @override
  String get key => 'source';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'source candidates reach both stores only after a usable disk version exists',
    () async {
      if (Platform.isWindows || Platform.isLinux) await rhttp.Rhttp.init();
      final dir = Directory.systemTemp.createTempSync('stored-cover-');
      App.dataPath = App.cachePath = dir.path;
      App.isInitialized = false;
      appdata.settings['proxy'] = 'direct';
      final source = _Source();
      configureComicSourceRegistry(
        all: () => [source],
        find: (_) => source,
        fromIntKey: (_) => source,
        isEmpty: () => false,
      );
      final cache = CacheManager();
      final favorites = LocalFavoritesManager();
      final history = HistoryManager();
      await history.init();
      await favorites.init();
      final manager = initializeComicCovers(cache);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final paths = <String>[];
      final entered = Completer<void>();
      final finish = Completer<void>();
      server.listen((request) async {
        paths.add(request.uri.path);
        if (request.uri.path == '/ok') {
          entered.complete();
          await finish.future;
          request.response.add(coverPng(123));
        } else {
          request.response.add([1, 2, 3]);
        }
        await request.response.close();
      });
      addTearDown(() async {
        if (!finish.isCompleted) finish.complete();
        await closeComicCovers(manager);
        await ImageDownloader.cancelAllLoadingImages();
        await server.close(force: true);
        await favorites.closeAndWait();
        await history.waitForAsyncWrites();
        history.close();
        await cache.dispose();
        await dir.delete(recursive: true);
      });
      const identity = ComicCoverIdentity('source', 'book');
      final type = ComicType.fromKey(source.key);
      final base = 'http://127.0.0.1:${server.port}';
      final old = '$base/old';
      final item = History(
        id: 'book',
        type: type,
        time: DateTime.now(),
        title: 'History',
        subtitle: 'Author',
        cover: old,
        ep: 2,
        page: 3,
        readEpisode: {'2'},
        maxPage: 45,
        readDurationMs: 52,
      );
      await history.addHistory(item);
      await favorites.createFolder('A');
      await favorites.addComic(
        'A',
        FavoriteItem(
          id: 'book',
          type: type,
          name: 'Favorite',
          author: 'Author',
          tags: ['tag'],
          coverPath: old,
        ),
      );
      await favorites.debugWaitForHashedIdsRefresh();
      void checkStored(String cover) {
        expect(history.find('book', type)!.cover, cover);
        expect(favorites.getComic('A', 'book', type).cover, cover);
      }

      Future<void> offer(String url) =>
          captureComicMetadataPublication('source', 'book')!(url);
      await offer('$base/bad');
      expect(paths, isEmpty);
      final lease = manager.acquire(identity, old);
      addTearDown(lease.release);
      await manager.waitForIdle();
      checkStored(old);
      expect(await cache.readCoverRecord(identity.storageKey), isNull);
      await offer('$base/ok');
      await entered.future.timeout(const Duration(seconds: 5));
      checkStored(old);
      await history.addHistory(item.copy()..page = 9);
      finish.complete();
      await manager.waitForIdle();
      checkStored('$base/ok');
      expect(history.find('book', type)!.page, 9);
      expect(favorites.getComic('A', 'book', type).tags, ['tag']);
      expect(await cache.readCache(lease.snapshot.cacheKey!), coverPng(123));
      expect(paths, ['/bad', '/ok']);
      // A newly imported row can still reference an older cover, although
      // the source offers the very same URL as the fresh validated record.
      await history.importHistory(
        item.copy()
          ..cover = old
          ..page = 11,
      );
      expect(history.find('book', type)!.cover, old);
      await offer('$base/ok');
      await manager.waitForIdle();
      expect(history.find('book', type)!.page, 11);
      checkStored('$base/ok');
      expect(paths, ['/bad', '/ok']);
      final late = captureComicMetadataPublication('source', 'book')!;
      await favorites.closeAndWait();
      await favorites.init();
      await expectLater(late('$base/late'), throwsA(isA<RequestCancelled>()));
      checkStored('$base/ok');
    },
  );
}
