import 'package:venera_next/foundation/operation_failure.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/history/image_favorites_models.dart';
import 'package:venera_next/features/history/image_favorites_repository.dart';

ImageFavoritesComic comic(
  String id, {
  String source = 'source',
}) => ImageFavoritesComic(
  id,
  [
    ImageFavoritesEp(
      'chapter',
      1,
      [ImageFavorite(1, 'image', null, 'chapter', id, 1, source, 'Chapter')],
      'Chapter',
      12,
    ),
  ],
  'Title $id',
  source,
  ['Tag', '', 'more'],
  ['translated'],
  DateTime.fromMillisecondsSinceEpoch(1234),
  'Author',
  {'custom': 3},
  'Subtitle',
  12,
);

void main() {
  late Database db;
  late ImageFavoritesRepository repository;
  setUp(() {
    db = sqlite3.openInMemory();
    repository = ImageFavoritesRepository(db);
    repository.initialize();
  });
  tearDown(() => db.dispose());

  test('stored compact legacy rows retain identity, defaults and metadata', () {
    repository.save(comic('shared'));
    repository.save(comic('shared', source: 'other'));
    final row = db.select(
      'SELECT * FROM image_favorites WHERE source_key = ?',
      ['source'],
    ).single;
    final chapters = jsonDecode(row['image_favorites_ep'] as String) as List;
    expect(chapters.single['imageFavorites'], [
      {'page': 1, 'imageKey': 'image'},
    ]);
    (chapters.single as Map).remove('maxPage');
    db.execute(
      'UPDATE image_favorites SET image_favorites_ep = ? WHERE source_key = ?',
      [jsonEncode(chapters), 'source'],
    );
    final loaded = repository.find('shared', 'source')!;
    expect(loaded.imageFavoritesEp.single.maxPage, 1);
    expect(loaded.images.single.id, 'shared');
    expect(loaded.images.single.sourceKey, 'source');
    expect(loaded.images.single.isAutoFavorite, isNull);
    expect(loaded.tags, ['Tag', '', 'more']);
    expect(loaded.translatedTags, ['translated']);
    expect(loaded.other, {'custom': 3});
    expect(loaded.time.millisecondsSinceEpoch, 1234);
    expect(repository.count(), 2);
    expect(repository.find('missing', 'source'), isNull);
    for (final query in [
      'Title',
      'Subtitle',
      'Author',
      'tag',
      'TRANSLATED',
      '%',
    ]) {
      expect(repository.getAll(query), hasLength(2));
    }
    expect(repository.getAll("' OR 1=1 --"), isEmpty);
    loaded.imageFavoritesEp.clear();
    repository.save(loaded);
    expect(repository.find('shared', 'source'), isNull);
    expect(repository.find('shared', 'other'), isNotNull);
  });

  test(
    'chapter and page normalization retains first duplicates and auto flags',
    () {
      final item = comic('book');
      final chapter = item.imageFavoritesEp.single;
      chapter.imageFavorites = [
        ImageFavorite(
          3,
          'first',
          true,
          'chapter',
          'book',
          1,
          'source',
          'Chapter',
        ),
        ImageFavorite(
          3,
          'second',
          false,
          'chapter',
          'book',
          1,
          'source',
          'Chapter',
        ),
        ImageFavorite(
          0,
          'invalid',
          null,
          'chapter',
          'book',
          1,
          'source',
          'Chapter',
        ),
        ImageFavorite(
          2,
          'manual',
          false,
          'chapter',
          'book',
          1,
          'source',
          'Chapter',
        ),
      ];
      item.imageFavoritesEp = [
        ImageFavoritesEp('zero', 0, [], '', 1),
        ImageFavoritesEp('two', 2, [], '', 1),
        chapter,
        ImageFavoritesEp('duplicate', 1, [], '', 1),
      ];
      repository.save(item);
      final loaded = repository.find('book', 'source')!;
      expect(loaded.imageFavoritesEp.map((ep) => ep.ep), [1, 2]);
      expect(loaded.images.map((image) => image.page), [2, 3]);
      expect(loaded.images.map((image) => image.imageKey), ['manual', 'first']);
      expect(loaded.images.map((image) => image.isAutoFavorite), [false, true]);
      final row = db.select(
        'SELECT image_favorites_ep FROM image_favorites WHERE id = ?',
        ['book'],
      ).single;
      final stored = jsonDecode(row['image_favorites_ep'] as String) as List;
      expect(stored.first, {
        'eid': 'chapter',
        'ep': 1,
        'maxPage': 12,
        'epName': 'Chapter',
        'imageFavorites': [
          {'page': 2, 'imageKey': 'manual', 'isAutoFavorite': false},
          {'page': 3, 'imageKey': 'first', 'isAutoFavorite': true},
        ],
      });
      expect(item.imageFavoritesEp.map((ep) => ep.ep), [0, 2, 1, 1]);
      expect(chapter.imageFavorites.map((image) => image.imageKey), [
        'first',
        'second',
        'invalid',
        'manual',
      ]);
    },
  );

  test(
    'batch removal keeps other sources, chapter IDs and unselected pages',
    () {
      final book = comic('same');
      final page = book.images.single;
      final other = comic('same', source: 'other');
      final next = page.copyWith(ep: 2, eid: 'next');
      book.imageFavoritesEp.first.imageFavorites.addAll([
        page.copyWith(page: 2),
        page.copyWith(page: 3),
      ]);
      book.imageFavoritesEp.addAll([
        ImageFavoritesEp('next', 2, [next], 'Next', 8),
        ImageFavoritesEp('empty', 3, [], 'Empty', 1),
      ]);
      repository.saveAll([book, other, comic('remove')]);

      repository.removeImages([
        page.copyWith(page: 3),
        comic('remove').images.single,
        page.copyWith(page: 2, eid: 'stale'),
        page.copyWith(page: 3),
        page.copyWith(ep: 7),
        comic('missing').images.single,
        next,
      ]);
      final loaded = repository.find('same', 'source')!;
      expect(loaded.imageFavoritesEp.map((ep) => ep.ep), [1, 3]);
      expect(loaded.images.map((image) => image.page), [1, 2]);
      expect(
        repository.find('same', 'other')!.images.single,
        other.images.single,
      );
      expect(repository.find('remove', 'source'), isNull);
      expect(book.imageCount, 4);
    },
  );

  test('legacy duplicates consume a single request in display order', () {
    final item = comic('legacy');
    final first = item.images.single;
    repository.save(item);
    void replaceChapters(List<ImageFavoritesEp> chapters) {
      db.execute('UPDATE image_favorites SET image_favorites_ep = ?', [
        jsonEncode(chapters.map((chapter) => chapter.toJson()).toList()),
      ]);
    }

    final chapter = item.imageFavoritesEp.single;
    chapter.imageFavorites.add(first.copyWith(imageKey: 'second'));
    replaceChapters([chapter]);
    repository.removeImages([first, first.copyWith(page: 9)]);
    expect(
      repository.find('legacy', 'source')!.images.single.imageKey,
      'second',
    );

    final later = first.copyWith(eid: 'later');
    replaceChapters([
      ImageFavoritesEp('chapter', 1, [first], 'First', 10),
      ImageFavoritesEp('later', 1, [later], 'Later', 10),
    ]);
    repository.removeImages([later, first]);
    expect(repository.find('legacy', 'source')!.images.single, later);
    replaceChapters([chapter]);
    repository.removeImages([first, first]);
    expect(repository.find('legacy', 'source'), isNull);
  });

  test('cursor yields rows before later failures and releases its statement', () {
    repository.saveAll([comic('healthy'), comic('broken')]);
    db.execute(
      "UPDATE image_favorites SET image_favorites_ep = 'bad' WHERE id = 'broken'",
    );
    final seen = <String>[];
    expect(
      () => repository.forEachComic((item) => seen.add(item.id)),
      throwsFormatException,
    );
    expect(seen, ['healthy']);
    expect(
      () => repository.forEachComic((_) => throw StateError('stop')),
      throwsStateError,
    );
    db.execute('DROP TABLE image_favorites');
    repository.initialize();
    expect(repository.count(), 0);
  });

  test(
    'batch failure rolls back earlier deletes and writes and allows retry',
    () {
      repository.saveAll([comic('keep'), comic('fail')]);
      db.execute(
        "CREATE TRIGGER fail_write BEFORE INSERT ON image_favorites WHEN new.id = 'fail' BEGIN SELECT RAISE(ABORT, 'injected'); END;",
      );
      final removal = comic('keep')..imageFavoritesEp.clear();
      expect(
        () => repository.saveAll([removal, comic('new'), comic('fail')]),
        throwsA(isA<SqliteException>()),
      );
      expect(repository.getAll().map((item) => item.id).toSet(), {
        'keep',
        'fail',
      });
      db.execute('DROP TRIGGER fail_write;');
      repository.saveAll([removal, comic('new'), comic('fail')]);
      expect(repository.getAll().map((item) => item.id).toSet(), {
        'new',
        'fail',
      });
      final invalid = comic('invalid')
        ..imageFavoritesEp = [ImageFavoritesEp('', 0, [], '', 1)];
      expect(
        () => repository.saveAll([comic('rollback'), invalid]),
        throwsA(
          isA<OperationFailure>().having(
            (error) => error.message,
            'message',
            'Error: No ImageFavoritesEp',
          ),
        ),
      );
      expect(repository.find('rollback', 'source'), isNull);
    },
  );
}
