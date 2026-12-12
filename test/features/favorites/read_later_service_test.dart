import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/favorites/favorites_api.dart';
import 'package:venera_next/features/favorites/favorites_repository.dart';
import 'package:venera_next/features/favorites/read_later_service.dart';
import 'package:venera_next/foundation/comic_type.dart';

FavoriteItem item(int type) => FavoriteItem.withTime(
  id: 'same',
  name: 'book',
  author: 'Author',
  type: ComicType(type),
  coverPath: 'cover',
  tags: ['tag'],
  time: 'legacy',
);

void main() {
  late Database db;
  late FavoritesRepository repository;
  setUp(() {
    db = sqlite3.openInMemory();
    repository = FavoritesRepository(db)
      ..initializeMetadata()
      ..initializeHierarchy();
    for (final name in ['Read later', '__venera_read_later', 'Later (2)']) {
      repository.createFolder(name);
      repository.addComic(name, item(7), translatedTags: '', append: true);
    }
  });
  tearDown(() => db.dispose());

  test(
    'upgrade copies only explicitly bound history in display order, once',
    () {
      repository.addComic(
        'Later (2)',
        item(9),
        translatedTags: '',
        append: false,
      );
      final queue = ReadLaterService.open(repository, 'Later (2)');
      expect(queue.comics().map((e) => e.type.value), [9, 7]);
      expect(queue.comics().first.time, 'legacy');
      expect(queue.get('same', ComicType(7))!.coverPath, 'cover');
      expect(queue.set(item(7), included: true), false);
      expect(queue.comics(limit: 1).single.type.value, 9);
      expect(queue.set(item(9), included: false), true);
      expect(ReadLaterService.open(repository, 'Later (2)').comics(), [
        item(7),
      ]);
      queue.set(item(7), included: false);
      expect(ReadLaterService.open(repository, 'Read later').count, 0);
      expect(repository.getFolderComics('Later (2)'), [item(9), item(7)]);
      expect(repository.folderNames(), [
        'Read later',
        '__venera_read_later',
        'Later (2)',
      ]);
      expect(repository.count('Read later'), 1);
    },
  );
  test('no guessing from names, no interference across connections', () {
    final queue = ReadLaterService.open(repository, null);
    expect(queue.comics(), isEmpty);
    final comic = item(1)..tags = ['one,two'];
    queue.set(comic, included: true);
    expect(queue.comics().single.tags, ['one,two']);
    expect(repository.count('__venera_read_later'), 1);
    final other = sqlite3.openInMemory();
    addTearDown(other.dispose);
    expect(
      ReadLaterService.open(
        FavoritesRepository(other)..initializeMetadata(),
        null,
      ).count,
      0,
    );
    expect(queue.count, 1);
  });
  test('failed migration rolls back table and retries cleanly', () {
    db.execute('UPDATE "Later (2)" SET tags=NULL');
    expect(
      () => ReadLaterService.open(repository, 'Later (2)'),
      throwsA(isA<TypeError>()),
    );
    expect(db.autocommit, isTrue);
    db.execute('UPDATE "Later (2)" SET tags=\'tag\'');
    expect(ReadLaterService.open(repository, 'Later (2)').count, 1);
  });
}
