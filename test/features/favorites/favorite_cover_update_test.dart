import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/favorites/favorites.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/comic_type.dart';

FavoriteItem _favorite(String id) {
  return FavoriteItem(
    id: id,
    name: 'Comic $id',
    coverPath: 'cover-$id.jpg',
    author: 'Author',
    type: ComicType.local,
    tags: const ['tag'],
  );
}

Future<void> _withFavoritesManager(
  Future<void> Function(LocalFavoritesManager) run,
) async {
  final root = Directory.systemTemp.createTempSync('favorite-cover-');
  App.cachePath = App.dataPath = root.path;
  final manager = LocalFavoritesManager.independent();
  try {
    await manager.init();
    await run(manager);
  } finally {
    await manager.debugWaitForHashedIdsRefresh();
    await manager.closeAndWait();
    await appdata.saveData(false);
    manager.dispose();
    await root.delete(recursive: true);
  }
}

void main() {
  test(
    'follow checks preserve the cover until a validated replacement',
    () async {
      await _withFavoritesManager((manager) async {
        const candidate = 'https://fixture.invalid/new.png';
        await manager.createFolder('A');
        await manager.addComic('A', _favorite('comic'));
        await manager.prepareTableForFollowUpdates('A');
        final publish = manager.captureCoverUpdate('comic', ComicType.local);

        final updated = await manager.applyFollowUpdate(
          'A',
          FavoriteItem(
            id: 'comic',
            name: 'New title',
            coverPath: candidate,
            author: '',
            type: ComicType.local,
            tags: const [],
          ),
          '2026-11-29',
          generation: manager.connectionGeneration,
          checkActive: () {},
        );
        expect(updated, isTrue);
        expect(manager.getFolderComics('A').single.title, 'New title');
        expect(manager.getFolderComics('A').single.cover, 'cover-comic.jpg');

        await publish(candidate, () {});
        expect(manager.getFolderComics('A').single.cover, candidate);
      });
    },
  );

  test(
    'cover publication updates all captured references while preserving every other column',
    () async {
      await _withFavoritesManager((manager) async {
        await manager.createFolder('A');
        await manager.createFolder('B');
        await manager.addComic('A', _favorite('comic'));
        await manager.addComic('B', _favorite('comic'));
        await manager.prepareTableForFollowUpdates('B');
        final db = sqlite3.open(manager.databasePath);
        try {
          final before = {
            for (final name in ['A', 'B'])
              name: Map<String, Object?>.from(
                db.select('SELECT * FROM "$name";').single,
              ),
          };
          final publish = manager.captureCoverUpdate('comic', ComicType.local);
          await publish('https://fixture.invalid/new.png', () {});
          for (final name in ['A', 'B']) {
            final row = Map<String, Object?>.from(
              db.select('SELECT * FROM "$name";').single,
            );
            final expected = {
              ...before[name]!,
              'cover_path': 'https://fixture.invalid/new.png',
            };
            expect(row, expected);
          }
        } finally {
          db.dispose();
        }
      });
    },
  );

  test(
    'a renamed folder remains the same target; a recreated folder cannot adopt the old write',
    () async {
      await _withFavoritesManager((manager) async {
        await manager.createFolder('A');
        await manager.addComic('A', _favorite('comic'));
        final publish = manager.captureCoverUpdate('comic', ComicType.local);
        await manager.rename('A', 'Renamed');
        await manager.createFolder('A');
        await manager.addComic('A', _favorite('comic'));
        await publish('https://fixture.invalid/new.png', () {});
        expect(
          manager.getFolderComics('Renamed').single.cover,
          'https://fixture.invalid/new.png',
        );
        expect(manager.getFolderComics('A').single.cover, 'cover-comic.jpg');
      });
    },
  );

  test(
    'a deleted reference is not recreated by a late cover publication',
    () async {
      await _withFavoritesManager((manager) async {
        await manager.createFolder('A');
        await manager.addComic('A', _favorite('comic'));
        final publish = manager.captureCoverUpdate('comic', ComicType.local);
        await manager.deleteComicWithId('A', 'comic', ComicType.local);
        await publish('https://fixture.invalid/new.png', () {});
        expect(manager.getFolderComics('A'), isEmpty);
      });
    },
  );

  test('a reopened database rejects the previous cover publisher', () async {
    await _withFavoritesManager((manager) async {
      await manager.createFolder('A');
      await manager.addComic('A', _favorite('comic'));
      final publish = manager.captureCoverUpdate('comic', ComicType.local);
      await manager.closeAndWait();
      await manager.init();
      await expectLater(
        publish('https://fixture.invalid/new.png', () {}),
        throwsStateError,
      );
      expect(manager.getFolderComics('A').single.cover, 'cover-comic.jpg');
    });
  });
}
