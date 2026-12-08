import 'package:venera_next/foundation/operation_failure.dart';
import 'package:venera_next/foundation/sqlite_transaction.dart';
import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import 'image_favorites_models.dart';
import 'image_favorites_row.dart';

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

  List<ImageFavoritesComic> getAll([String? keyword]) {
    ResultSet res;
    if (keyword == null || keyword == "") {
      res = db.select("select * from $_table;");
    } else {
      res = db.select(
        """
    select * from $_table
    WHERE title LIKE ?
    OR sub_title LIKE ?
    OR LOWER(tags) LIKE LOWER(?)
    OR LOWER(translated_tags) LIKE LOWER(?)
    OR author LIKE ?;
    """,
        ['%$keyword%', '%$keyword%', '%$keyword%', '%$keyword%', '%$keyword%'],
      );
    }
    return res.map(imageFavoritesComicFromRow).toList();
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
        final comics = <ImageFavoritesComic>{};
        for (final image in images) {
          final comic =
              comics
                  .where(
                    (comic) =>
                        comic.id == image.id &&
                        comic.sourceKey == image.sourceKey,
                  )
                  .firstOrNull ??
              find(image.id, image.sourceKey);
          if (comic == null) continue;
          final chapter = comic.imageFavoritesEp
              .where((ep) => ep.ep == image.ep)
              .firstOrNull;
          if (chapter == null) continue;
          chapter.imageFavorites.remove(image);
          if (chapter.imageFavorites.isEmpty) {
            comic.imageFavoritesEp.remove(chapter);
          }
          comics.add(comic);
        }
        for (final comic in comics) {
          save(comic);
        }
      }, immediate: true);

  void saveAll(Iterable<ImageFavoritesComic> comics) =>
      runSqliteTransaction(db, () {
        for (final comic in comics) {
          save(comic);
        }
      }, immediate: true);
}
