import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/favorites/favorites_repository.dart';
import 'package:venera_next/features/history/history_repository.dart';
import 'package:venera_next/features/history/history_api.dart';
import 'package:venera_next/features/history/image_favorites_repository.dart';
import 'package:venera_next/foundation/sqlite_transaction.dart';
import 'legacy_pica_data.dart';
import 'legacy_pica_reader.dart' show LegacyPicaImage;

/// Writes an already decoded import to existing databases without notifications.
/// The caller serializes history writes and reconciles manager caches on success.
void commitLegacyPicaData(
  LegacyPicaData data, {
  required String favoritesPath,
  required String historyPath,
  required bool appendFavorites,
  required String Function(List<String>) translateTags,
  required void Function(Object, StackTrace) invalidLink,
  DateTime Function()? clock,
}) {
  final now = clock ?? DateTime.now;
  if (!File(historyPath).existsSync()) {
    throw StateError('History import target does not exist');
  }
  final db = sqlite3.open(favoritesPath, mode: OpenMode.readWrite);
  try {
    db.execute('PRAGMA busy_timeout = 5000;');
    db.execute('ATTACH DATABASE ? AS imported_history;', [historyPath]);
    for (final schema in ['main', 'imported_history']) {
      final mode = db
          .select('PRAGMA $schema.journal_mode;')
          .first['journal_mode'];
      if (!['delete', 'truncate', 'persist'].contains(mode)) {
        throw StateError(
          'Pica import requires rollback journals: $schema=$mode',
        );
      }
      db.execute('PRAGMA $schema.synchronous = FULL;');
    }
    final favorites = FavoritesRepository(db);
    final history = HistoryRepository(db, schema: 'imported_history');
    final images = ImageFavoritesRepository(db, schema: 'imported_history');
    runSqliteTransaction(db, () {
      for (final link in data.links) {
        if (favorites.findLinked(link.folder).$1 != null) continue;
        String folder;
        try {
          folder = link.networkFolder;
        } catch (error, stack) {
          invalidLink(error, stack);
          continue;
        }
        favorites.linkFolderToNetwork(link.folder, link.sourceKey, folder);
      }
      final existing = favorites.folderNames().toSet();
      for (final entry in data.folders.entries) {
        if (entry.key.isEmpty) {
          throw const FormatException('Empty favorite folder');
        }
        if (existing.add(entry.key)) favorites.createFolder(entry.key);
        for (final comic in entry.value) {
          favorites.addComic(
            entry.key,
            comic,
            translatedTags: translateTags(comic.tags),
            append: appendFavorites,
          );
        }
      }
      for (final item in data.history) {
        history.importHistory(item);
      }
      if (data.images.isNotEmpty) {
        final groups = <(String, String), List<LegacyPicaImage>>{};
        for (final image in data.images) {
          (groups[(image.id, image.sourceKey)] ??= []).add(image);
        }

        // Preserve the original write order: existing books first, then new
        // books in source order. Index only one book's chapters at a time.
        final updated = <ImageFavoritesComic>[];
        final added = <ImageFavoritesComic>[];
        for (final group in groups.values) {
          final first = group.first;
          var book = images.find(first.id, first.sourceKey);
          if (book == null) {
            book = ImageFavoritesComic(
              first.id,
              [],
              first.title,
              first.sourceKey,
              [],
              [],
              now(),
              '',
              {},
              '',
              1,
            );
            added.add(book);
          } else {
            updated.add(book);
          }
          _mergeImages(book, group);
        }
        images.saveAll(updated.followedBy(added));
      }
    }, immediate: true);
  } finally {
    db.dispose();
  }
}

void _mergeImages(ImageFavoritesComic book, List<LegacyPicaImage> incoming) {
  // Match the first occurrence if a legacy row repeats a chapter number.
  final chapters = <int, ImageFavoritesEp>{
    for (final chapter in book.imageFavoritesEp.reversed) chapter.ep: chapter,
  };
  final seen = <int, Set<int>>{};
  for (final image in incoming) {
    final chapter = chapters.putIfAbsent(image.ep, () {
      final added = ImageFavoritesEp('', image.ep, [], '', 1);
      book.imageFavoritesEp.add(added);
      return added;
    });
    final pages = seen[image.ep] ??= {
      for (final saved in chapter.imageFavorites) saved.page,
    };
    if (!pages.add(image.page)) continue;
    chapter.imageFavorites.add(
      ImageFavorite(
        image.page,
        '',
        null,
        chapter.eid,
        book.id,
        image.ep,
        book.sourceKey,
        chapter.epName,
      ),
    );
  }
}
