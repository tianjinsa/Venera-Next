import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/favorites/favorite_models.dart';
import 'package:venera_next/features/favorites/favorites_manager.dart';
import 'package:venera_next/features/favorites/favorites_repository.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/features/history/history_model.dart';
import 'package:venera_next/features/history/history_repository.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/app_runtime/comic_covers.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/comic_source/source_repositories.dart';
import 'package:venera_next/features/sync/app_data_transfer.dart';
import 'package:venera_next/features/sync/data_sync_commit.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/comic_cover.dart';
import 'package:venera_next/foundation/init.dart';
import 'package:venera_next/foundation/js_engine.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/operation_failure.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/network/cookie_jar.dart';
import 'package:venera_next/network/request_scope.dart';

String _script(String key, {String init = ''}) =>
    '''
class TestSource extends ComicSource {
  key = '$key'; name = '$key'; version = '1.0.0'; minAppVersion = '1.0.0';
  async init() { $init }
  comic = {loadInfo: async () => ({title: 'Comic', cover: '', tags: {}}),
           loadEp: async () => []};
}
''';

String _barrier(String key) =>
    '''
if (!globalThis.done_$key) {
  await new Promise(resolve => { globalThis.release_$key = resolve; });
  globalThis.done_$key = true;
  sendMessage({method: 'cookie', function: 'set', url: 'https://example.test/',
    cookies: [{name: '$key', value: 'finished'}]});
}
''';

String _delayedSource(String key, {String? init}) =>
    '''
class DelayedSource extends ComicSource {
  key = '$key'; name = '$key'; version = '1.0.0'; minAppVersion = '1.0.0';
  calls = 0; starts = 0;
  get baseUrl() {
    ++this.calls;
    return this.routes.length ? this.routes[0] : '';
  }
  async init() {
    ++this.starts;
    ${init ?? "await new Promise(resolve => globalThis.release_$key = resolve); this.routes = ['ready'];"}
  }
  comic = {
    loadInfo: async () => ({title: this.baseUrl, cover: 'cover', tags: {}}),
    loadEp: async () => ({images: [this.baseUrl]}),
    onImageLoad: () => ({url: this.baseUrl}),
    onThumbnailLoad: () => ({url: this.baseUrl}),
    likeComic: async () => this.baseUrl
  };
  search = {load: async () => ({comics: [], maxPage: this.baseUrl.length})};
  favorites = {
    multiFolder: false,
    loadComics: async () => ({comics: [], maxPage: this.baseUrl.length})
  };
  account = {login: async () => { throw new Error('login failed'); }};
}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  bool nativeAvailable;
  try {
    if (Platform.isWindows) {
      final native = Directory(
        'build/windows/x64/runner/Release',
      ).absolute.path;
      DynamicLibrary.open('$native/flutter_windows.dll');
      DynamicLibrary.open('$native/flutter_qjs_plugin.dll');
    } else {
      DynamicLibrary.open(
        Platform.isLinux
            ? 'libflutter_qjs_plugin.so'
            : 'flutter_qjs.framework/flutter_qjs',
      );
    }
    nativeAvailable = true;
  } catch (_) {
    nativeAvailable = false;
  }
  group('source data admission', () {
    late Directory root;
    late JsEngine engine;
    late ComicSourceManager manager;
    setUp(() async {
      root = Directory.systemTemp.createTempSync('source-admission-');
      App.dataPath = (Directory('${root.path}/data')..createSync()).path;
      App.cachePath = (Directory('${root.path}/cache')..createSync()).path;
      Directory('${App.dataPath}/comic_source').createSync();
      App.version = '9.0.0';
      App.isInitialized = false;
      await appdata.init();
      await appdata.updateSettings((draft) {
        draft['comicSourceOrigins'] = <String, dynamic>{};
      }, sync: false);
      SingleInstanceCookieJar('${App.dataPath}/cookie.db');
      JsEngine.cacheJsInit(await File('assets/init.js').readAsBytes());
      engine = JsEngine();
      await engine.init();
      manager = ComicSourceManager();
    });
    tearDown(() async {
      // Release test-owned barriers even after an assertion fails.
      engine.runCode('''void Object.keys(globalThis)
        .filter(key => key.startsWith('release_'))
        .forEach(key => globalThis[key]());''');
      await manager.closeAndWait();
      configureComicSourceDataSavedHandler(null);
      configureRuntimeComicSourcesProvider(null);
      engine.dispose();
      SingleInstanceCookieJar.instance?.dispose();
      SingleInstanceCookieJar.instance = null;
      await appdata.saveData(false);
      await root.delete(recursive: true);
    });

    Future<void> waitFor(String expression) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (engine.runCode(expression) != true) {
        if (DateTime.now().isAfter(deadline)) {
          fail('Unreached JS state: $expression');
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    }

    File writeSource(String key, {String? init}) =>
        File('${App.dataPath}/comic_source/$key.js')
          ..writeAsStringSync(_delayedSource(key, init: init));

    ComicCoverManager openCovers() {
      final cache = CacheManager.open(
        dataPath: App.dataPath,
        cacheRoot: App.cachePath,
      );
      final covers = initializeComicCovers(cache);
      addTearDown(() async {
        await closeComicCovers(covers);
        await cache.dispose();
      });
      return covers;
    }

    ComicCoverLease expiredCover(
      ComicCoverManager covers,
      String key, [
      String id = 'book',
    ]) => covers.acquire(
      ComicCoverIdentity(key, id),
      'https://example.invalid/expired.jpg',
      stored: true,
      addressExpired: true,
    );

    Iterable<LogItem> errorsSince(int index) =>
        Log.logs.skip(index).where((item) => item.level == LogLevel.error);

    test('reads wait for only their own init, even before it starts', () async {
      writeSource('slow');
      writeSource('fast', init: "this.routes = ['fast'];");
      late Future<Res<ComicDetails>> first;
      await AppDataOperations.instance.run(() async {
        await manager.init();
        first = manager.find('slow')!.loadComicInfo!('first');
        expect(engine.runCode('ComicSource.sources.slow.starts'), 0);
        expect(engine.runCode('ComicSource.sources.slow.calls'), 0);
      });
      final slow = manager.find('slow')!;
      await waitFor('typeof release_slow === "function"');
      final next = slow.loadComicInfo!('next');
      final pages = slow.loadComicPages!('first', 'ep');
      final search = slow.searchPageData!.loadPage!('key', 1, []);
      final like = slow.likeOrUnlikeComic!('first', true);
      final image = slow.getImageLoadingConfig!('page', 'first', 'ep');
      final thumbnail = slow.getThumbnailLoadingConfig!('thumb');
      final fast = await manager
          .find('fast')!
          .loadComicInfo!('independent')
          .timeout(const Duration(seconds: 3));
      expect(fast.data.title, 'fast');
      expect(engine.runCode('ComicSource.sources.slow.calls'), 0);
      engine.runCode('release_slow()');
      expect((await first).data.title, 'ready');
      expect((await next).data.title, 'ready');
      expect((await pages).data, ['ready']);
      expect((await search).subData, 5);
      expect((await like).success, isTrue);
      expect((await image)['url'], 'ready');
      expect((await thumbnail)['url'], 'ready');
      expect(engine.runCode('ComicSource.sources.slow.starts'), 1);
      expect(engine.runCode('ComicSource.sources.slow.calls'), 7);
      expect(slow.getThumbnailLoadingConfig!('ready'), isA<Map>());
    });

    test('favorite login checks use initialized state', () async {
      writeSource(
        'account',
        init: '''
        await new Promise(resolve => globalThis.release_account = resolve);
        this.saveData('account', ['user', 'test']);
        this.routes = ['ready'];
      ''',
      );
      await manager.init();
      await waitFor('typeof release_account === "function"');
      final source = manager.find('account')!;
      final favorites = source.favoriteData!.loadComic!(1);
      expect(source.isLogged, isFalse);
      engine.runCode('release_account()');
      expect((await favorites).subData, 5);
      expect(source.isLogged, isTrue);
      final before = Log.logs.length;
      expect(await source.reLogin(), isFalse);
      expect(errorsSince(before).single.content, contains('login failed'));
    });

    test(
      'cancelling an init waiter leaves other callers and init alive',
      () async {
        writeSource('slow');
        await manager.init();
        await waitFor('typeof release_slow === "function"');
        final load = manager.find('slow')!.loadComicInfo!;
        final scope = RequestScope();
        addTearDown(scope.dispose);
        final before = Log.logs.length;
        late Res<ComicDetails> result;
        final waiting = scope.runToCompletion(() async {
          result = await load('cancel');
        });
        final remaining = load('keep');
        final checked = expectLater(waiting, throwsA(isA<RequestCancelled>()));
        scope.cancel();
        await checked.timeout(const Duration(seconds: 3));
        expect(result.failure?.kind, FailureKind.cancelled);
        expect(result.failure?.cause, isA<RequestCancelled>());
        expect(errorsSince(before), isEmpty);
        expect(engine.runCode('ComicSource.sources.slow.calls'), 0);
        engine.runCode('release_slow()');
        expect((await remaining).data.title, 'ready');
        expect(engine.runCode('ComicSource.sources.slow.calls'), 1);
      },
    );

    test(
      'queued init is retired on reload before a same-key instance starts',
      () async {
        writeSource('same');
        late Future<Res<ComicDetails>> retired;
        late Future<Res<ComicDetails>> replacement;
        await AppDataOperations.instance.run(() async {
          await manager.init();
          retired = manager.find('same')!.loadComicInfo!('old');
          await manager.reload();
          replacement = manager.find('same')!.loadComicInfo!('new');
        });
        await waitFor('typeof release_same === "function"');
        expect((await retired).failure?.kind, FailureKind.cancelled);
        expect(engine.runCode('ComicSource.sources.same.calls'), 0);
        engine.runCode('release_same()');
        expect((await replacement).data.title, 'ready');
        expect(engine.runCode('ComicSource.sources.same.calls'), 1);
      },
    );

    test(
      'failed init reports its cause once, then a reload can recover',
      () async {
        writeSource('broken', init: "throw new Error('init rejected');");
        final before = Log.logs.length;
        await manager.init();
        final source = manager.find('broken')!;
        final results = await Future.wait([
          source.loadComicInfo!('a'),
          source.loadComicInfo!('b'),
        ]);
        for (final result in [...results, await source.loadComicInfo!('c')]) {
          expect(result.failure?.kind, FailureKind.failed);
          expect(result.failure?.cause.toString(), contains('init rejected'));
          expect(result.failure?.stackTrace, isNotNull);
        }
        expect(engine.runCode('ComicSource.sources.broken.calls'), 0);
        expect(engine.runCode('ComicSource.sources.broken.starts'), 1);
        expect(
          Log.logs
              .skip(before)
              .where(
                (item) =>
                    item.level == LogLevel.error &&
                    item.content.contains('init rejected'),
              ),
          hasLength(1),
        );
        writeSource('broken', init: "this.routes = ['recovered'];");
        await manager.reload();
        expect(
          (await manager.find('broken')!.loadComicInfo!('d')).data.title,
          'recovered',
        );
      },
    );

    // Advance just the manager's deadline. Native bridge messages still run
    // on their real event loop and the init Promise remains under our control.
    ZoneSpecification controlDeadline(Completer<void Function()> timeout) =>
        ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            final timer = parent.createTimer(zone, duration, callback);
            if (duration == const Duration(seconds: 15) &&
                !timeout.isCompleted) {
              timeout.complete(() {
                timer.cancel();
                zone.runGuarded(callback);
              });
            }
            return timer;
          },
        );

    test('a timed out init retains its owner and can still recover', () async {
      writeSource('slow');
      final timeout = Completer<void Function()>();
      await runZoned(manager.init, zoneSpecification: controlDeadline(timeout));
      await waitFor('typeof release_slow === "function"');
      final source = manager.find('slow')!;
      final waiting = source.loadComicInfo!('first');
      (await timeout.future.timeout(const Duration(seconds: 3)))();
      expect((await waiting).failure?.cause, isA<TimeoutException>());
      expect(
        (await source.loadComicInfo!('second')).failure?.cause,
        isA<TimeoutException>(),
      );
      expect(engine.runCode('ComicSource.sources.slow.calls'), 0);
      var drained = false;
      final exclusive = AppDataOperations.instance.run(() => drained = true);
      await pumpEventQueue();
      expect(drained, isFalse);
      engine.runCode('release_slow()');
      await exclusive;
      expect((await source.loadComicInfo!('third')).data.title, 'ready');
      expect(engine.runCode('ComicSource.sources.slow.starts'), 1);
    });

    test(
      'a late init rejection gives subsequent reads its actual cause',
      () async {
        writeSource(
          'broken',
          init: '''
        await new Promise(resolve => globalThis.release_late = resolve);
        throw new Error('late init failure');
      ''',
        );
        final before = Log.logs.length;
        final timeout = Completer<void Function()>();
        await runZoned(
          manager.init,
          zoneSpecification: controlDeadline(timeout),
        );
        final load = manager.find('broken')!.loadComicInfo!;
        final waiting = load('waiting');
        (await timeout.future.timeout(const Duration(seconds: 3)))();
        expect((await waiting).failure?.cause, isA<TimeoutException>());
        engine.runCode('release_late()');
        await AppDataOperations.instance.run(() {});
        expect(
          (await load('later')).failure?.cause.toString(),
          contains('late init failure'),
        );
        expect(engine.runCode('ComicSource.sources.broken.calls'), 0);
        expect(errorsSince(before).map((e) => e.content), [
          contains('TimeoutException'),
          contains('late init failure'),
        ]);
      },
    );

    test(
      'a timed out install retires reads before the real rollback',
      () async {
        await manager.init();
        final timeout = Completer<void Function()>();
        final install = runZoned(
          () => manager.installScript(
            js: _delayedSource('staged'),
            fileName: 'staged.js',
            origin: const SourceOrigin(kind: 'file'),
            beforeInstall: () {},
          ),
          zoneSpecification: controlDeadline(timeout),
        );
        var finished = false;
        final checked = expectLater(
          install,
          throwsA(isA<TimeoutException>()),
        ).then((_) => finished = true);
        await waitFor('typeof release_staged === "function"');
        final staged = manager.find('staged')!;
        final waiting = staged.loadComicInfo!('book');
        (await timeout.future.timeout(const Duration(seconds: 3)))();
        final result = await waiting.timeout(const Duration(seconds: 3));
        expect(result.failure?.kind, FailureKind.cancelled);
        expect(engine.runCode('ComicSource.sources.staged.calls'), 0);
        expect(manager.find('staged'), same(staged));
        expect(finished, isFalse);
        engine.runCode('release_staged()');
        await checked;
        expect(manager.find('staged'), isNull);
      },
    );

    test('closing drains init without dispatching waiting reads', () async {
      writeSource(
        'closing',
        init: '''
        await new Promise(resolve => globalThis.release_closing = resolve);
        this.routes = ['ready'];
        this.comic.loadInfo = () => { globalThis.unexpectedRead = true; };
      ''',
      );
      await manager.init();
      await waitFor('typeof release_closing === "function"');
      final read = manager.find('closing')!.loadComicInfo!('waiting');
      var closed = false;
      final closing = manager.closeAndWait().then((_) => closed = true);
      await pumpEventQueue();
      expect(closed, isFalse);
      engine.runCode('release_closing()');
      await closing;
      expect((await read).failure?.kind, FailureKind.cancelled);
      expect(engine.runCode('globalThis.unexpectedRead'), isNull);
    });

    test(
      'init discards a successful payload before crossing the bridge',
      () async {
        writeSource(
          'payload',
          init: '''
        this.routes = ['ready'];
        return {get unused() { globalThis.readPayload = true; return () => 42; }};
      ''',
        );
        await manager.init();
        final result = await manager.find('payload')!.loadComicInfo!('book');
        expect(result.data.title, 'ready');
        expect(engine.runCode('globalThis.readPayload'), isNull);
        expect(engine.debugOwnedReferenceCount, 0);
      },
    );

    test(
      'a rejected init releases functions and preserves its error',
      () async {
        writeSource(
          'broken',
          init: "throw {reason: 'rejected init', callback: () => 42};",
        );
        final before = Log.logs.length;
        await manager.init();
        final result = await manager.find('broken')!.loadComicInfo!('book');
        expect((result.failure!.cause as Map)['reason'], 'rejected init');
        expect(errorsSince(before).single.content, contains('rejected init'));
        expect(engine.debugOwnedReferenceCount, 0);
      },
    );

    test(
      'waiting for a slow init leaves cover slots for ready sources',
      () async {
        writeSource('slow');
        writeSource(
          'fast',
          init: '''
        this.comic.loadInfo = async () => { ++this.calls; throw 'ready failure'; };
      ''',
        );
        await manager.init();
        await waitFor('typeof release_slow === "function"');
        final covers = openCovers();
        final before = Log.logs.length;
        final leases = [
          expiredCover(covers, 'slow', 'a'),
          expiredCover(covers, 'slow', 'b'),
          expiredCover(covers, 'fast'),
        ];
        try {
          await waitFor('ComicSource.sources.fast.calls === 1');
          expect(engine.runCode('ComicSource.sources.slow.calls'), 0);
          for (final lease in leases) {
            lease.release();
          }
          await covers.waitForIdle().timeout(const Duration(seconds: 3));
          expect(errorsSince(before).single.content, contains('ready failure'));
        } finally {
          for (final lease in leases) {
            lease.release();
          }
          engine.runCode('release_slow()');
        }
      },
    );

    for (final (init, expected, category) in [
      ('', 'TypeError', 'JS Engine'),
      (
        'this.comic.loadInfo = async () => { ++this.calls; return null; };',
        'Invalid data',
        'Network',
      ),
      (
        "this.comic.loadInfo = async () => { ++this.calls; throw 'Request cancelled'; };",
        'Request cancelled',
        'Network',
      ),
    ]) {
      test('cover refresh logs a real source $expected once', () async {
        writeSource('broken', init: init);
        await manager.init();
        final covers = openCovers();
        final before = Log.logs.length;
        final first = expiredCover(covers, 'broken');
        await covers.waitForIdle();
        first.release();
        final second = expiredCover(covers, 'broken');
        await covers.waitForIdle();
        second.release();
        expect(engine.runCode('ComicSource.sources.broken.calls'), 1);
        await pumpEventQueue();
        final error = errorsSince(before).single;
        expect(error.title, category);
        expect(error.content, contains('[broken]'));
        expect(error.content, contains(expected));
        expect(error.content, isNot(contains('Unhandled promise rejection')));
      });
    }

    for (final rejects in [false, true]) {
      test(
        'released cover joins the original JS call (rejects: $rejects)',
        () async {
          writeSource(
            'slow',
            init:
                '''
          this.comic.loadInfo = async () => {
            ++this.calls;
            await new Promise(resolve => globalThis.release_read = resolve);
            ${rejects ? "throw new Error('late JS failure');" : ''}
            return {title: 'book', cover: 'new', tags: {}, extra: () => 42};
          };
        ''',
          );
          await manager.init();
          final covers = openCovers();
          final before = Log.logs.length;
          final lease = expiredCover(covers, 'slow');
          try {
            await waitFor('typeof release_read === "function"');
            lease.release();
            var joined = false;
            final idle = covers.waitForIdle().then((_) => joined = true);
            await pumpEventQueue();
            expect(joined, isFalse);
            engine.runCode('release_read()');
            await idle;
            expect(engine.runCode('ComicSource.sources.slow.calls'), 1);
            expect(engine.debugOwnedReferenceCount, 0);
            final errors = errorsSince(before);
            if (rejects) {
              expect(errors.single.content, contains('late JS failure'));
            } else {
              expect(errors, isEmpty);
            }
          } finally {
            engine.runCode('globalThis.release_read?.()');
            lease.release();
          }
        },
      );
    }

    test(
      'a staged install or update never exposes an uninitialized source',
      () async {
        final install = manager.installScript(
          js: _delayedSource('book'),
          fileName: 'book.js',
          origin: const SourceOrigin(kind: 'file'),
          beforeInstall: () {},
        );
        await waitFor('typeof release_book === "function"');
        final first = manager.find('book')!.loadComicInfo!('first');
        expect(engine.runCode('ComicSource.sources.book.calls'), 0);
        engine.runCode('release_book()');
        final original = await install;
        expect((await first).data.title, 'ready');

        final update = manager.replaceScript(
          original,
          _delayedSource(
            'book',
            init: '''
          await new Promise(resolve => globalThis.release_update = resolve);
          throw new Error('replace failed');
        ''',
          ),
          validate: () {},
        );
        await waitFor('typeof release_update === "function"');
        final staged = manager.find('book')!.loadComicInfo!('staged');
        expect(engine.runCode('ComicSource.sources.book.calls'), 0);
        final checked = expectLater(update, throwsA(anything));
        engine.runCode('release_update()');
        await checked;
        expect((await staged).error, isTrue);
        expect(manager.find('book'), same(original));
        expect((await original.loadComicInfo!('restored')).data.title, 'ready');
        expect(engine.runCode('ComicSource.sources.book.calls'), 2);
      },
    );

    Future<ComicSource> install(
      String key, {
      String init = '',
      void Function()? before,
    }) => manager.installScript(
      js: _script(key, init: init),
      fileName: '$key.js',
      origin: const SourceOrigin(kind: 'file'),
      beforeInstall: before ?? () {},
    );

    File archive() {
      final file = File('${root.path}/incoming.venera');
      file.writeAsBytesSync(
        ZipEncoder().encode(
          Archive()..addFile(
            ArchiveFile.string('comic_source/imported.js', _script('imported')),
          ),
        ),
      );
      return file;
    }

    test('duplicate script selection is stable on cold start', () async {
      final dir = '${App.dataPath}/comic_source';
      for (final file in ['z.js', 'a.js']) {
        File('$dir/$file').writeAsStringSync(_script('same'));
      }
      await manager.init();
      expect(manager.all().single.filePath, File('$dir/a.js').absolute.path);
      expect(File('$dir/z.js').readAsStringSync(), _script('same'));
      await expectLater(
        install('same'),
        throwsA(isA<SourceAlreadyInstalledException>()),
      );
      expect(manager.all().single.filePath, File('$dir/a.js').absolute.path);
    });

    group('duplicate scripts in a backup', () {
      const key = 'shelf';
      final type = ComicType(key.hashCode);
      const primary = 'z-original.js';
      const copy = 'a-other.js';
      File sourceFile(String name) =>
          File('${App.dataPath}/comic_source/$name');
      String version(int n) =>
          _script(key).replaceFirst("version = '1.0.0'", "version = '$n.0.0'");

      File snapshot(int page, {String? problem, bool renamed = false}) {
        final incoming = root.createTempSync('incoming-');
        final entries = Archive()
          ..addFile(
            ArchiveFile.string(
              'appdata.json',
              jsonEncode({
                'settings': {'dataVersion': page},
              }),
            ),
          )
          ..addFile(ArchiveFile.string('comic_source/$copy', version(9)))
          ..addFile(
            ArchiveFile.string(
              'comic_source/${renamed ? "b-new.js" : primary}',
              switch (problem) {
                'syntax' => 'broken',
                'identity' => _script('other_key'),
                _ => version(page),
              },
            ),
          )
          ..addFile(
            ArchiveFile.string(
              'comic_source/$key.data',
              problem == 'data' ? '{' : jsonEncode({'page': page}),
            ),
          );
        if (problem == 'unknown file') {
          entries.addFile(
            ArchiveFile.string('comic_source/unreadable.js', 'invalid'),
          );
        }
        void database(String name, void Function(Database db) write) {
          final file = File('${incoming.path}/$name');
          final db = sqlite3.open(file.path);
          try {
            write(db);
          } finally {
            db.dispose();
          }
          entries.addFile(ArchiveFile.bytes(name, file.readAsBytesSync()));
        }

        database('history.db', (db) {
          HistoryRepository(db)
            ..initialize()
            ..importHistory(
              History(
                type: type,
                id: 'book',
                title: 'volume $page',
                subtitle: '',
                cover: '',
                time: DateTime.now(),
                ep: 2,
                page: page,
                readEpisode: {'1', '2'},
                chapterTitle: 'Second',
                maxPage: 20,
                readDurationMs: 0,
              ),
            );
        });
        database('local_favorite.db', (db) {
          FavoritesRepository(db)
            ..initializeMetadata()
            ..createFolder('Shelf')
            ..addComic(
              'Shelf',
              FavoriteItem(
                id: 'book-$page',
                name: 'Book',
                coverPath: '',
                author: '',
                type: type,
                tags: [],
              ),
              translatedTags: '',
              append: true,
            );
        });
        return File('${incoming.path}/library.venera')
          ..writeAsBytesSync(ZipEncoder().encode(entries));
      }

      Future<void> verifyLibrary(int page, {bool renamed = false}) async {
        final owner = manager.all().single;
        expect(
          owner.filePath,
          sourceFile(renamed ? copy : primary).absolute.path,
        );
        expect(owner.version, '${renamed ? 9 : page}.0.0');
        expect(owner.data['page'], page);
        expect(
          engine.runCode('ComicSource.sources.shelf.version'),
          owner.version,
        );
        expect((await owner.loadComicInfo!('book')).data.title, 'Comic');
        expect(sourceFile(copy).readAsStringSync(), version(9));
        expect(
          sourceFile(renamed ? 'b-new.js' : primary).readAsStringSync(),
          version(page),
        );
        expect(appdata.settings['dataVersion'], page);
        final saved = HistoryManager().find('book', type)!;
        expect(
          (saved.title, saved.page, saved.chapterTitle),
          ('volume $page', page, 'Second'),
        );
        expect(
          LocalFavoritesManager().getFolderComics('Shelf').single.id,
          'book-$page',
        );
      }

      setUp(() async {
        appdata.settings['dataVersion'] = 1;
        sourceFile(primary).writeAsStringSync(version(1));
        await manager.init();
      });
      tearDown(() async {
        await HistoryManager.cache?.waitForAsyncWrites();
        HistoryManager.cache?.close();
        await LocalFavoritesManager.cache?.closeAndWait();
      });

      test(
        'two syncs preserve the active script, both files and library updates',
        () async {
          for (final page in [3, 7]) {
            final result = await importSyncAppData(
              snapshot(page),
              checkActive: () {},
            );
            expect(result, DataSyncCommitState.applied);
            await verifyLibrary(page);
          }
          expect(
            await importSyncAppData(snapshot(7), checkActive: () {}),
            DataSyncCommitState.notApplied,
          );
          await verifyLibrary(7);
        },
      );

      test(
        'renamed files choose a stable winner without an old path',
        () async {
          expect(
            await importAppData(snapshot(4, renamed: true)),
            DataSyncCommitState.applied,
          );
          await verifyLibrary(4, renamed: true);
          await manager.reload();
          await verifyLibrary(4, renamed: true);
        },
      );

      for (final fault in ['syntax', 'identity', 'data', 'unknown file']) {
        test(
          'roll back scripts, progress and favorites on $fault failure',
          () async {
            expect(
              await importAppData(snapshot(3)),
              DataSyncCommitState.applied,
            );
            await expectLater(
              importSyncAppData(
                snapshot(8, problem: fault),
                checkActive: () {},
              ),
              throwsA(
                isA<DataSyncImportFailure>()
                    .having(
                      (e) => e.commitState,
                      'rollback',
                      DataSyncCommitState.notApplied,
                    )
                    .having(
                      (e) => e.cause,
                      'cause',
                      fault == 'data'
                          ? isA<FormatException>()
                          : isA<ComicSourceParseException>(),
                    ),
              ),
            );
            await verifyLibrary(3);
            expect(sourceFile('unreadable.js').existsSync(), isFalse);
          },
        );
      }
    });

    test(
      'real import waits for earlier installation while native cookies still save',
      () async {
        await manager.init();
        final installing = install('first', init: _barrier('first'));
        await waitFor('typeof release_first === "function"');
        var imported = false;
        final importing = importAppData(archive()).then((state) {
          imported = true;
          return state;
        });
        await appdata.updateSettings(
          (draft) => draft['sourceAdmissionProbe'] = true,
          sync: false,
        );
        expect(imported, isFalse);
        engine.runCode('release_first();');
        await installing.timeout(const Duration(seconds: 5));
        expect(
          await importing.timeout(const Duration(seconds: 5)),
          DataSyncCommitState.applied,
        );
        expect(manager.find('first'), isNull);
        expect(manager.find('imported'), isNotNull);
        expect(
          File('${App.dataPath}/comic_source/first.js').existsSync(),
          isFalse,
        );
        expect(
          SingleInstanceCookieJar.instance!
              .loadForRequest(Uri.parse('https://example.test/'))
              .map((cookie) => cookie.name),
          contains('first'),
        );
        expect(appdata.settings['sourceAdmissionProbe'], isTrue);
      },
    );

    test(
      'import reload does not join a later outside installation queue',
      () async {
        await manager.init();
        final importing = importAppData(archive());
        final installing = install(
          'later',
          before: () {
            expect(manager.find('imported'), isNotNull);
          },
        );
        expect(
          await importing.timeout(const Duration(seconds: 5)),
          DataSyncCommitState.applied,
        );
        await installing.timeout(const Duration(seconds: 5));
        expect(
          manager.all().map((source) => source.key),
          containsAll(['imported', 'later']),
        );
      },
    );

    test(
      'startup returns while sources init concurrently and replacement drains both',
      () async {
        for (final key in ['one', 'two']) {
          File(
            '${App.dataPath}/comic_source/$key.js',
          ).writeAsStringSync(_script(key, init: _barrier(key)));
        }
        await manager.init().timeout(const Duration(seconds: 5));
        await waitFor(
          'typeof release_one === "function" && typeof release_two === "function"',
        );
        // Ready initialization is idempotent even while background preparation
        // remains active. It must not enqueue behind those pending Promises.
        await manager.init().timeout(const Duration(seconds: 1));
        await manager.ensureInit().timeout(const Duration(seconds: 1));
        var imported = false;
        final importing = importAppData(archive()).then((_) => imported = true);
        engine.runCode('release_one();');
        await waitFor('globalThis.done_one === true');
        await pumpEventQueue();
        expect(imported, isFalse);
        engine.runCode('release_two();');
        await importing.timeout(const Duration(seconds: 5));
        expect(manager.find('imported'), isNotNull);
        expect(
          SingleInstanceCookieJar.instance!
              .loadForRequest(Uri.parse('https://example.test/'))
              .map((cookie) => cookie.name),
          containsAll(['one', 'two']),
        );
      },
    );

    test(
      'queued background init skips retired sources and starts after exclusive ends',
      () async {
        final file = File('${App.dataPath}/comic_source/one.js');
        file.writeAsStringSync(
          _script('one', init: 'globalThis.oldRan = true;'),
        );
        await AppDataOperations.instance.run(() async {
          await manager.init();
          expect(engine.runCode('globalThis.oldRan === true'), isFalse);
          file.writeAsStringSync(
            _script('one', init: 'globalThis.newRan = true;'),
          );
          await manager.reload();
          expect(engine.runCode('globalThis.newRan === true'), isFalse);
        });
        await waitFor('globalThis.newRan === true');
        expect(engine.runCode('globalThis.oldRan === true'), isFalse);
      },
    );

    test(
      'exclusive initialization does not await an outside pending admission',
      () async {
        final start = Completer<void>();
        var loads = 0;
        configureRuntimeComicSourcesProvider(() {
          loads++;
          return [];
        });
        final exclusive = AppDataOperations.instance.run(() async {
          await start.future;
          await expectLater(manager.ensureInit(), throwsStateError);
          await manager.init();
          await manager.ensureInit();
        });
        final outside = manager.init();
        expect(manager.init(), same(outside));
        expect(manager.initializationState, InitializationState.notStarted);
        start.complete();
        await Future.wait([
          exclusive,
          outside,
        ]).timeout(const Duration(seconds: 5));
        expect(loads, 1);
      },
    );

    test(
      'close includes accepted work still awaiting global admission',
      () async {
        final release = Completer<void>();
        final exclusive = AppDataOperations.instance.run(() => release.future);
        final starting = manager.init();
        final installing = install('accepted');
        var closed = false;
        final closing = manager.closeAndWait().then((_) => closed = true);
        await pumpEventQueue();
        expect(closed, isFalse);
        release.complete();
        await Future.wait([
          exclusive,
          starting,
          installing,
          closing,
        ]).timeout(const Duration(seconds: 5));
        expect(
          File('${App.dataPath}/comic_source/accepted.js').existsSync(),
          isTrue,
        );
        expect(manager.all(), isEmpty);
      },
    );

    test(
      'registry listeners queue independent reload without borrowing preparation',
      () async {
        await manager.init();
        Future<void>? reloading;
        manager.addListener(() {
          reloading ??= manager.reload();
        });
        await install('one').timeout(const Duration(seconds: 5));
        expect(reloading, isNotNull);
        await reloading!.timeout(const Duration(seconds: 5));
        expect(manager.find('one'), isNotNull);
      },
    );

    test(
      'committed data notification does not lend preparation to sync work',
      () async {
        await manager.init();
        Future<int>? snapshot;
        configureComicSourceDataSavedHandler(() async {
          expect(AppDataOperations.instance.sharingScope, isNull);
          snapshot = AppDataOperations.instance.run(() => manager.all().length);
        });
        await install(
          'saved',
          init: 'this.saveData("token", "saved");',
        ).timeout(const Duration(seconds: 5));
        expect(await snapshot!.timeout(const Duration(seconds: 5)), 1);
      },
    );

    test(
      'initialization rejects access upgrades and preserves explicit retry',
      () async {
        await AppDataOperations.instance.access(() async {
          await expectLater(manager.init(), throwsStateError);
        });
        expect(manager.initializationState, InitializationState.notStarted);
        var attempts = 0;
        configureRuntimeComicSourcesProvider(() {
          if (++attempts == 1) throw StateError('runtime registration failed');
          return [];
        });
        await expectLater(manager.init(), throwsStateError);
        await expectLater(manager.init(), throwsStateError);
        expect(attempts, 1);
        await manager.retryInit();
        expect(attempts, 2);
        expect(manager.initializationState, InitializationState.ready);
      },
    );

    test(
      'close rejects waiting on admissions behind its own exclusive scope',
      () async {
        late Future<void> starting;
        await AppDataOperations.instance.run(() {
          AppDataOperations.instance.publish(() {
            starting = manager.init();
          });
          expect(manager.closeAndWait, throwsStateError);
        });
        await starting;
        await manager.closeAndWait();
        expect(manager.all(), isEmpty);
      },
    );

    test(
      'real import invalidates a save queued from its replaced source',
      () async {
        await manager.init();
        final source = await install('old');
        await source.editData((draft) {
          draft
            ..clear()
            ..addAll({'token': 'before'});
        });
        final release = Completer<void>();
        final importing = AppDataOperations.instance.run(() async {
          await release.future;
          return importAppData(archive());
        });
        final rejected = expectLater(
          source.editData((draft) {
            draft
              ..clear()
              ..addAll({'token': 'queued'});
          }),
          throwsStateError,
        );
        release.complete();
        expect(
          await importing.timeout(const Duration(seconds: 5)),
          DataSyncCommitState.applied,
        );
        await rejected;
        expect(manager.find('old'), isNull);
        expect(manager.find('imported'), isNotNull);
        expect(
          File('${App.dataPath}/comic_source/old.data').existsSync(),
          isFalse,
        );
      },
    );

    test(
      'manager close cannot wait on a source save behind its exclusive owner',
      () async {
        await manager.init();
        final source = await install('one');
        final release = Completer<void>();
        final exclusive = AppDataOperations.instance.run(() async {
          await release.future;
          expect(manager.closeAndWait, throwsStateError);
        });
        final saving = source.editData((draft) {
          draft
            ..clear()
            ..addAll({'token': 'accepted'});
        });
        release.complete();
        await Future.wait([
          exclusive,
          saving,
        ]).timeout(const Duration(seconds: 5));
        await manager.closeAndWait();
        expect(
          File('${App.dataPath}/comic_source/one.data').readAsStringSync(),
          '{"token":"accepted"}',
        );
      },
    );

    test('failed installation releases a queued real import', () async {
      await manager.init();
      final failed = expectLater(
        install(
          'failed',
          init: '${_barrier('failed')} throw new Error("init failure");',
        ),
        throwsA(anything),
      );
      await waitFor('typeof release_failed === "function"');
      final importing = importAppData(archive());
      engine.runCode('release_failed();');
      await failed;
      expect(
        await importing.timeout(const Duration(seconds: 5)),
        DataSyncCommitState.applied,
      );
      expect(manager.find('failed'), isNull);
      expect(manager.find('imported'), isNotNull);
    });
  }, skip: !nativeAvailable);
}
