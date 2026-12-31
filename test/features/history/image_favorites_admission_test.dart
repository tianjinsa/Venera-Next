import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/features/history/image_favorite_actions.dart';
import 'package:venera_next/features/history/image_favorites.dart';
import 'package:venera_next/features/history/image_favorites_models.dart';
import 'package:venera_next/features/history/image_favorites_repository.dart';
import 'package:venera_next/features/history/image_favorites_statistics.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/persistence_failure.dart';
import 'image_favorites_repository_test.dart' show comic;
import '../reader/image_favorite_actions_test.dart' show selection;

void main() {
  late Directory root;
  late HistoryManager history;
  late ImageFavoriteManager manager;
  late AppDataOperations operations;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('image-admission-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    operations = AppDataOperations();
    history = HistoryManager.create(operations: operations);
    manager = ImageFavoriteManager.create(history: history);
    await history.init();
  });

  tearDown(() async {
    await history.waitForAsyncWrites();
    manager.dispose();
    history.close();
    root.deleteSync(recursive: true);
  });

  Future<void> seed(Iterable<ImageFavoritesComic> comics) => history
      .accessImageFavorites((repository, _) => repository.saveAll(comics));

  test('queued toggle uses imported content and detached intent', () async {
    final closed = Completer<void>();
    final release = Completer<void>();
    final replacing = operations.run(() async {
      history.close();
      closed.complete();
      await release.future;
      final target = Directory('${root.path}/replacement')..createSync();
      App.dataPath = target.path;
      await history.init();
      await seed([comic('comic')]);
    });
    await closed.future;
    final input = selection(page: 3);
    final editing = manager.toggle(input);
    input.tags.clear();
    input.translatedTags.clear();
    final reading = manager.getAll();
    release.complete();
    await replacing;
    expect(await editing, ImageFavoriteResult.collected);
    final stored = (await reading).single;
    expect(stored.title, 'Title comic');
    expect(stored.images.map((image) => image.page), [1, 3]);
    expect(stored.tags, ['Tag', '', 'more']);
    final old = sqlite3.open('${root.path}/history.db');
    try {
      expect(old.select('SELECT * FROM image_favorites'), isEmpty);
    } finally {
      old.dispose();
    }
  });

  test(
    'captured access rejects replacement database before queued mutation',
    () async {
      final access = manager.capture();
      final closed = Completer<void>();
      final release = Completer<void>();
      final replacing = operations.run(() async {
        history.close();
        closed.complete();
        await release.future;
        App.dataPath = (Directory(
          '${root.path}/replacement',
        )..createSync()).path;
        await history.init();
      });
      await closed.future;
      final rejected = expectLater(
        access.toggle(selection(), checkActive: () {}),
        throwsStateError,
      );
      release.complete();
      await replacing;
      await rejected;
      expect(access.isCurrent, isFalse);
      expect(await manager.getAll(), isEmpty);
      final fresh = manager.capture();
      expect(fresh.identity, isNot(access.identity));
      expect(
        await fresh.toggle(selection(), checkActive: () {}),
        ImageFavoriteResult.collected,
      );
      expect(await fresh.isCollected('comic', 'source', 'chapter', 2), isTrue);
    },
  );

  test(
    'captured image library stays isolated and rejects its retired history',
    () async {
      final replacement = HistoryManager.create(
        operations: AppDataOperations(),
      );
      try {
        final access = manager.capture();
        App.dataPath = (Directory(
          '${root.path}/second-host',
        )..createSync()).path;
        await replacement.init();
        final replacementImages = ImageFavoriteManager.create(
          history: replacement,
        );
        addTearDown(replacementImages.dispose);
        expect(access.isCurrent, isTrue);
        history.close();
        expect(access.isCurrent, isFalse);
        await expectLater(
          access.isCollected('comic', 'source', 'chapter', 2),
          throwsStateError,
        );
        await expectLater(
          access.toggle(selection(), checkActive: () {}),
          throwsStateError,
        );
        expect(await replacementImages.getAll(), isEmpty);
      } finally {
        await replacement.waitForAsyncWrites();
        replacement.close();
        replacement.dispose();
      }
    },
  );

  test(
    'queued creation snapshots caller lists and concurrent toggles compose',
    () async {
      final release = Completer<void>();
      final blocked = operations.run(() => release.future);
      final input = selection();
      final first = manager.toggle(input);
      input.tags.clear();
      input.translatedTags.clear();
      final second = manager.toggle(selection(page: 3));
      release.complete();
      await Future.wait([blocked, first, second]);
      final stored = (await manager.find('comic', 'source'))!;
      expect(stored.images.map((image) => image.page), [1, 2, 3]);
      expect(stored.tags, ['tag']);
      expect(stored.translatedTags, ['translated']);
      expect(
        await manager.toggle(selection(page: 1)),
        ImageFavoriteResult.protectedCover,
      );
      expect(
        await manager.toggle(selection()),
        ImageFavoriteResult.uncollected,
      );
      expect(
        await manager.isCollected('comic', 'source', 'chapter', 2),
        isFalse,
      );
    },
  );

  test('cancelled queued selection never starts SQL or notification', () async {
    final release = Completer<void>();
    final blocked = operations.run(() => release.future);
    var notifications = 0;
    manager.addListener(() => notifications++);
    final editing = manager.toggle(
      selection(),
      checkActive: () => throw StateError('cancelled'),
    );
    final observed = expectLater(editing, throwsStateError);
    release.complete();
    await blocked;
    await observed;
    expect(await manager.getAll(), isEmpty);
    expect(notifications, 0);
  });

  test(
    'deletion captures mutable selection and preserves other pages',
    () async {
      await manager.toggle(selection());
      await manager.toggle(selection(page: 3));
      final selected = (await manager.find(
        'comic',
        'source',
      ))!.images.where((image) => image.page == 2).toList();
      final release = Completer<void>();
      final blocked = operations.run(() => release.future);
      final deleting = manager.deleteImageFavorite(selected);
      selected.single.page = 3;
      selected.clear();
      release.complete();
      await Future.wait([blocked, deleting]);
      expect(
        (await manager.find(
          'comic',
          'source',
        ))!.images.map((image) => image.page),
        [1, 3],
      );
    },
  );

  test(
    'storage rejection leaves data and notification untouched and allows retry',
    () async {
      var notifications = 0;
      manager.addListener(() => notifications++);
      history.imageFavoritesDatabase.execute(
        "CREATE TRIGGER reject_favorite BEFORE INSERT ON image_favorites BEGIN SELECT RAISE(ABORT, 'rejected'); END;",
      );
      await expectLater(
        manager.toggle(selection()),
        throwsA(isA<SqliteException>()),
      );
      expect(await manager.getAll(), isEmpty);
      expect(notifications, 0);
      history.imageFavoritesDatabase.execute('DROP TRIGGER reject_favorite');
      expect(await manager.toggle(selection()), ImageFavoriteResult.collected);
      expect(notifications, 1);
    },
  );

  test(
    'committed deletion waits for every cache cleanup and reports all failures',
    () async {
      await seed([comic('first'), comic('second')]);
      final release = Completer<void>();
      final started = <String>[];
      final errors = [StateError('first cache'), StateError('second cache')];
      manager.dispose();
      manager = ImageFavoriteManager.create(
        history: history,
        deleteCache: (image) async {
          started.add(image.id);
          await release.future;
          throw image.id == 'first' ? errors[0] : errors[1];
        },
      );
      var notifications = 0;
      manager.addListener(() => notifications++);
      final deleting = manager.deleteImageFavorite([
        comic('first').images.single,
        comic('second').images.single,
      ]);
      final observed = expectLater(
        deleting,
        throwsA(
          isA<PersistenceFailure>()
              .having(
                (error) => error.commitState,
                'commit',
                PersistenceCommitState.committed,
              )
              .having(
                (error) => {
                  error.cause,
                  ...error.cleanupFailures.map((failure) => failure.error),
                },
                'causes',
                errors.toSet(),
              ),
        ),
      );
      var replaced = false;
      final replacing = operations.run(() => replaced = true);
      await Future<void>.delayed(Duration.zero);
      expect(started, ['first', 'second']);
      expect(notifications, 0);
      expect(replaced, isFalse);
      release.complete();
      await observed;
      await replacing;
      expect(notifications, 1);
      expect(await manager.getAll(), isEmpty);
    },
  );

  test(
    'notification-triggered replacement cannot borrow mutation ownership',
    () async {
      final events = <String>[];
      Future<void>? replacing;
      void listener() {
        manager.removeListener(listener);
        replacing = operations.run(() async {
          await history.waitForAsyncWrites();
          events.add('replace');
        });
        events.add('notified');
      }

      manager.addListener(listener);
      await manager.toggle(selection());
      await replacing;
      expect(events, ['notified', 'replace']);
    },
  );

  test(
    'small reads stay local, large search drains before a replacement',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      final queries = <String?>[];
      manager.dispose();
      manager = ImageFavoriteManager.create(
        history: history,
        readComics: (path, query) async {
          queries.add(query);
          if (!started.isCompleted) started.complete();
          await release.future;
          return readImageFavorites(path, query);
        },
      );
      await seed(List.generate(100, (i) => comic('book-$i')));
      expect(await manager.getAll(), hasLength(100));
      expect(queries, isEmpty);
      await seed([comic('book-100')]);
      final reading = manager.getAll('BOOK-100');
      await started.future;
      var drained = false;
      final draining = history.waitForAsyncWrites().then((_) => drained = true);
      var replaced = false;
      final replacing = operations.run(() async {
        history.close();
        File('${root.path}/history.db').renameSync('${root.path}/old.db');
        await history.init();
        replaced = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(drained, isFalse);
      expect(replaced, isFalse);
      release.complete();
      final row = (await reading).single;
      expect(row.id, 'book-100');
      expect(row.images.single.id, 'book-100');
      expect(row.images.single.sourceKey, 'source');
      expect(row.other, {'custom': 3});
      await Future.wait([draining, replacing]);
      expect(await manager.getAll(), isEmpty);
      expect(queries, ['BOOK-100']);
    },
  );

  test(
    'a large single comic uses workers and failures allow a clean retry',
    () async {
      final item = comic('big');
      item.images.single.imageKey = 'x' * (256 * 1024);
      await seed([item]);
      var lists = 0, rankings = 0;
      manager.dispose();
      manager = ImageFavoriteManager.create(
        history: history,
        readComics: (path, query) {
          lists++;
          return readImageFavorites(path, query);
        },
        readStatistics: (path) {
          rankings++;
          return readImageFavoritesStatistics(path);
        },
      );
      expect(
        (await manager.getAll()).single.images.single.imageKey.length,
        256 * 1024,
      );
      expect((await manager.compute()).count, 1);
      expect((lists, rankings), (1, 1));
      history.imageFavoritesDatabase.execute(
        "UPDATE image_favorites SET image_favorites_ep = ?",
        ['!' * (256 * 1024 + 1)],
      );
      await expectLater(manager.getAll(), throwsFormatException);
      await seed([item]);
      expect(await manager.getAll('missing'), isEmpty);
      expect((await manager.getAll('translated')).single.id, 'big');
      expect(lists, 4);
    },
  );

  test(
    'streamed ranking keeps ties, sources, chapters and excluded tags',
    () async {
      final books = List.generate(130, (i) {
        final item = comic('book-${i % 65}', source: 'source-${i ~/ 65}');
        final page = item.images.single;
        item.author = i % 7 == 0 ? '' : 'Author ${i % 15}';
        item.tags = [
          'type:theme:tag${i % 25}',
          'Chinese',
          '123',
          'Category:Other',
        ];
        item.imageFavoritesEp.single.maxPage = i % 3 == 0 ? 9 : 12;
        if (i.isOdd) {
          item.imageFavoritesEp.add(
            ImageFavoritesEp(
              'second',
              2,
              [page.copyWith(ep: 2, eid: 'second')],
              'Next',
              8,
            ),
          );
        }
        return item;
      });
      await seed(books);
      final result = await manager.compute();
      final expected = computeImageFavorites(books);
      List<(String, int)> pairs(List<TextWithCount> rows) =>
          rows.map((row) => (row.text, row.count)).toList();
      expect(result.count, 195);
      expect(result.tags.first.text, 'Other');
      expect(result.tags.map((tag) => tag.text), isNot(contains('Chinese')));
      expect(result.tags.map((tag) => tag.text), isNot(contains('123')));
      expect(pairs(result.tags), pairs(expected.tags));
      expect(pairs(result.comics), pairs(expected.comics));
      expect(pairs(result.authors), pairs(expected.authors));
      expect(result.comics, hasLength(20));
    },
  );

  test(
    'statistics threshold retains ranking and uses a real read-only worker',
    () async {
      final input = List.generate(101, (index) => comic('book-$index'));
      await seed(input.take(100));
      var workers = 0;
      manager.dispose();
      manager = ImageFavoriteManager.create(
        history: history,
        readStatistics: (path) {
          workers++;
          return readImageFavoritesStatistics(path);
        },
      );
      expect((await manager.compute()).count, 100);
      expect(workers, 0);
      await seed([input.last]);
      final computed = await manager.compute();
      expect(workers, 1);
      expect(computed.count, 101);
      expect(computed.tags.map((tag) => (tag.text, tag.count)), [
        ('Tag', 101),
        ('more', 101),
      ]);
      expect(computed.authors.map((author) => (author.text, author.count)), [
        ('Author', 101),
      ]);
      expect(computed.comics, hasLength(20));
      // A leaked worker connection would prevent Windows file replacement.
      await operations.run(() async {
        history.close();
        final file = File('${root.path}/history.db');
        file.renameSync('${root.path}/old.db');
        await history.init();
      });
      expect((await manager.compute()).count, 0);
    },
  );

  test(
    'replacement and shutdown drain an accepted statistics worker',
    () async {
      await seed(List.generate(101, (index) => comic('book-$index')));
      final started = Completer<void>();
      final release = Completer<void>();
      manager.dispose();
      manager = ImageFavoriteManager.create(
        history: history,
        readStatistics: (path) async {
          started.complete();
          await release.future;
          return readImageFavoritesStatistics(path);
        },
      );
      final computing = manager.compute();
      await started.future;
      var drained = false;
      final draining = history.waitForAsyncWrites().then((_) => drained = true);
      var replaced = false;
      final replacing = operations.run(() => replaced = true);
      await Future<void>.delayed(Duration.zero);
      expect(drained, isFalse);
      expect(replaced, isFalse);
      release.complete();
      expect((await computing).count, 101);
      await Future.wait([draining, replacing]);
      expect(drained, isTrue);
      expect(replaced, isTrue);
    },
  );

  test('read-only statistics failures neither create nor alter data', () async {
    final absent = '${root.path}/absent.db';
    await expectLater(
      readImageFavoritesStatistics(absent),
      throwsA(isA<SqliteException>()),
    );
    expect(File(absent).existsSync(), isFalse);
    await seed([comic('broken')]);
    history.imageFavoritesDatabase.execute(
      "UPDATE image_favorites SET image_favorites_ep = 'invalid-json'",
    );
    await expectLater(
      readImageFavoritesStatistics('${root.path}/history.db'),
      throwsFormatException,
    );
    expect(
      history.imageFavoritesDatabase
          .select('SELECT image_favorites_ep FROM image_favorites')
          .single['image_favorites_ep'],
      'invalid-json',
    );
  });
}
