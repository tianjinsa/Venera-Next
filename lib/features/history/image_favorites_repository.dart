import 'package:venera_next/foundation/operation_failure.dart';
import 'package:venera_next/foundation/sqlite_transaction.dart';
import 'dart:convert';
import 'dart:isolate';
import 'package:sqlite3/sqlite3.dart';
import 'image_favorites_models.dart';
import 'image_favorites_row.dart';

/// Keep the connection inside the worker until the admitted read finishes.
/// Only pass callbacks capturing sendable query data, never a live manager.
Future<T> readImageFavoritesSnapshot<T>(
  String path,
  T Function(ImageFavoritesRepository) read,
) => Isolate.run(() {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    db.execute('PRAGMA busy_timeout = 1000');
    return read(ImageFavoritesRepository(db));
  } finally {
    db.dispose();
  }
});

Future<List<ImageFavoritesComic>> readImageFavorites(
  String path,
  String? keyword,
) => readImageFavoritesSnapshot(
  path,
  (repository) => repository.getAll(keyword),
);

/// Image favorite storage on a caller-owned connection, without cache or UI.
class ImageFavoritesRepository {
  ImageFavoritesRepository(this.db, {String schema = 'main'})
    : _table = '"${schema.replaceAll('"', '""')}"."image_favorites"';
  final Database db;
  final String _table;

  /// 检查表image_favorites是否存在, 不存在则创建
  void initialize() {
    db.execute(
      "CREATE TABLE IF NOT EXISTS $_table ("
      "id TEXT,"
      "title TEXT NOT NULL,"
      "sub_title TEXT,"
      "author TEXT,"
      "tags TEXT,"
      "translated_tags TEXT,"
      "time int,"
      "max_page int,"
      "source_key TEXT NOT NULL,"
      "image_favorites_ep TEXT NOT NULL,"
      "other TEXT NOT NULL,"
      "PRIMARY KEY (id,source_key)"
      ");",
    );
  }

  /// Save the first valid occurrence of each chapter and page in display order.
  void save(ImageFavoritesComic favorite) {
    if (favorite.imageFavoritesEp.isEmpty) {
      db.execute(
        """
      delete from $_table
      where id == ? and source_key == ?;
    """,
        [favorite.id, favorite.sourceKey],
      );
      return;
    }

    final seenChapters = <int>{};
    final chapters = [
      for (final chapter in favorite.imageFavoritesEp)
        if (chapter.ep > 0 && seenChapters.add(chapter.ep)) chapter,
    ]..sort((a, b) => a.ep.compareTo(b.ep));
    if (chapters.isEmpty) {
      throw OperationFailure.message("Error: No ImageFavoritesEp");
    }
    db.execute(
      """
      insert or replace into $_table(id, title, sub_title, author, tags, translated_tags, time, max_page, source_key, image_favorites_ep, other)
      values(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
    """,
      [
        favorite.id,
        favorite.title,
        favorite.subTitle,
        favorite.author,
        favorite.tags.join(","),
        favorite.translatedTags.join(","),
        favorite.time.millisecondsSinceEpoch,
        favorite.maxPage,
        favorite.sourceKey,
        jsonEncode(chapters.map(_compactChapter).toList()),
        jsonEncode(favorite.other),
      ],
    );
  }

  static Map<String, Object> _compactChapter(ImageFavoritesEp chapter) {
    final seenPages = <int>{};
    final images = [
      for (final image in chapter.imageFavorites)
        if (image.page > 0 && seenPages.add(image.page)) image,
    ]..sort((a, b) => a.page.compareTo(b.page));
    return {
      'eid': chapter.eid,
      'ep': chapter.ep,
      'maxPage': chapter.maxPage,
      'epName': chapter.epName,
      'imageFavorites': [
        for (final image in images)
          {
            'page': image.page,
            'imageKey': image.imageKey,
            'isAutoFavorite': ?image.isAutoFavorite,
          },
      ],
    };
  }

  // A few books can still hold thousands of images. Only inspect payload
  // sizes for small libraries, and never move an open transaction off its
  // connection. SQLite measures the BLOB in bytes without Dart JSON copies.
  bool get preferBackgroundRead {
    if (!db.autocommit) return false;
    if (count() > 100) return true;
    final row = db
        .select(
          'SELECT total(length(CAST(image_favorites_ep AS BLOB))) AS bytes FROM $_table',
        )
        .single;
    return (row['bytes'] as num) > 256 * 1024;
  }

  List<ImageFavoritesComic> getAll([String? keyword]) {
    final comics = <ImageFavoritesComic>[];
    forEachComic(comics.add, keyword);
    return comics;
  }

  /// Synchronous visitor so a ranking can release one book before decoding
  /// the next. The cursor is always closed here, including on decode errors.
  void forEachComic(
    void Function(ImageFavoritesComic) visit, [
    String? keyword,
  ]) {
    final search = keyword != null && keyword.isNotEmpty;
    final condition = search
        ? '''WHERE title LIKE ?1 OR sub_title LIKE ?1
             OR LOWER(tags) LIKE LOWER(?1)
             OR LOWER(translated_tags) LIKE LOWER(?1)
             OR author LIKE ?1'''
        : '';
    final statement = db.prepare('SELECT * FROM $_table $condition');
    try {
      // Release each row's raw JSON as the next one is decoded.
      final rows = statement.selectCursor([if (search) '%$keyword%']);
      while (rows.moveNext()) {
        visit(imageFavoritesComicFromRow(rows.current));
      }
    } finally {
      statement.dispose();
    }
  }

  ImageFavoritesComic? find(String id, String sourceKey) {
    var row = db.select(
      """
    select * from $_table
    where id == ? and source_key == ?;
    """,
      [id, sourceKey],
    );
    if (row.isEmpty) {
      return null;
    }
    return imageFavoritesComicFromRow(row.first);
  }

  int count() =>
      db.select('SELECT count(*) AS total FROM $_table;').first['total'] as int;

  /// Re-read under the caller's admission and commit all selected removals in
  /// one transaction. Source/chapter/page identity retains legacy semantics.
  void removeImages(Iterable<ImageFavorite> images) =>
      runSqliteTransaction(db, () {
        final selections = <(String, String), List<ImageFavorite>>{};
        for (final image in images) {
          (selections[(image.id, image.sourceKey)] ??= []).add(image);
        }
        final changed = <ImageFavoritesComic>[];
        for (final entry in selections.entries) {
          final (id, sourceKey) = entry.key;
          final comic = find(id, sourceKey);
          if (comic != null && _removeSelected(comic, entry.value)) {
            changed.add(comic);
          }
        }
        for (final comic in changed) {
          save(comic);
        }
      }, immediate: true);

  static bool _removeSelected(
    ImageFavoritesComic comic,
    List<ImageFavorite> selection,
  ) {
    final chapters = comic.imageFavoritesEp;
    var matched = false;
    // Legacy rows can contain more than one chapter at the same ordinal.
    // A later one becomes eligible only after the first is emptied.
    if (selection.length == 1 ||
        chapters.map((chapter) => chapter.ep).toSet().length !=
            chapters.length) {
      for (final image in selection) {
        final chapter = chapters.where((c) => c.ep == image.ep).firstOrNull;
        if (chapter == null) continue;
        matched = true;
        chapter.imageFavorites.remove(image);
        if (chapter.imageFavorites.isEmpty) chapters.remove(chapter);
      }
      return matched;
    }

    // Count requests so one deletion removes only the first matching legacy
    // duplicate. ImageFavorite equality also checks the source and chapter ID.
    final counts = <ImageFavorite, int>{};
    final selectedChapters = <int>{};
    for (final image in selection) {
      counts[image] = (counts[image] ?? 0) + 1;
      selectedChapters.add(image.ep);
    }
    chapters.removeWhere((chapter) {
      if (!selectedChapters.contains(chapter.ep)) return false;
      matched = true;
      chapter.imageFavorites.removeWhere((image) {
        final remaining = counts[image] ?? 0;
        if (remaining == 0) return false;
        counts[image] = remaining - 1;
        return true;
      });
      return chapter.imageFavorites.isEmpty;
    });
    return matched;
  }

  void saveAll(Iterable<ImageFavoritesComic> comics) =>
      runSqliteTransaction(db, () {
        for (final comic in comics) {
          save(comic);
        }
      }, immediate: true);
}
