import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/sqlite_transaction.dart';

import 'favorite_models.dart';
import 'favorites_repository.dart';

/// Shares the snapshot/restore boundary with favorites, never their membership.
/// The table itself is the migration marker, even after removing the last row.
class ReadLaterService {
  ReadLaterService._(this._db, this._table);
  final Database _db;
  final String _table;

  static ReadLaterService open(FavoritesRepository repository, Object? legacy) {
    final db = repository.db;
    return runSqliteTransaction(db, () {
      final existing = db.select(
        "SELECT name FROM sqlite_master WHERE ${FavoritesRepository.queueTablePredicate}",
      );
      if (existing.isNotEmpty) {
        final name = existing.single['name'] as String;
        return ReadLaterService._(db, '"${name.replaceAll('"', '""')}"');
      }
      var name = '__venera_read_later';
      // Every historical folder was a user-named table. Never claim one
      // based on its name alone, even if it happens to use our internal name.
      while (true) {
        final rows = db.select(
          'SELECT name FROM sqlite_master WHERE name=? COLLATE NOCASE',
          [name],
        );
        if (rows.isEmpty) break;
        name += '_';
      }
      db.execute('''
        CREATE TABLE "$name" (
          read_later_position INTEGER PRIMARY KEY,
          id TEXT NOT NULL, type INTEGER NOT NULL, name TEXT, author TEXT,
          tags TEXT, cover_path TEXT, time TEXT, UNIQUE(id,type)
        )
      ''');
      final queue = ReadLaterService._(db, '"$name"');
      if (legacy is String && repository.folderNames().contains(legacy)) {
        // The old list used ascending display_order. Assign increasing
        // positions in exactly that order, retaining the first duplicate.
        var index = 0;
        for (final item in repository.getFolderComics(legacy)) {
          queue._insert(item, index++);
        }
      }
      return queue;
    });
  }

  int get count =>
      _db.select('SELECT count(*) FROM $_table').single.values.single as int;

  bool contains(String id, ComicType type) => _db.select(
    'SELECT 1 FROM $_table WHERE id=? AND type=?',
    [id, type.value],
  ).isNotEmpty;

  FavoriteItem? get(String id, ComicType type) => _db
      .select('SELECT * FROM $_table WHERE id=? AND type=?', [id, type.value])
      .map(_decode)
      .firstOrNull;

  List<FavoriteItem> comics({int? limit}) => _db
      .select('SELECT * FROM $_table ORDER BY read_later_position LIMIT ?', [
        limit ?? -1,
      ])
      .map(_decode)
      .toList();

  static FavoriteItem _decode(Row row) => FavoriteItem.withTime(
    id: row['id'],
    type: ComicType(row['type']),
    name: row['name'],
    author: row['author'],
    tags: List<String>.from(jsonDecode(row['tags'])),
    coverPath: row['cover_path'],
    time: row['time'],
  );

  void _insert(FavoriteItem item, int? position) => _db.execute(
    '''
    INSERT INTO $_table (read_later_position,id,type,name,author,tags,cover_path,time)
    VALUES (COALESCE(?, (SELECT MIN(read_later_position)-1 FROM $_table), 0),?,?,?,?,?,?,?)
    ON CONFLICT(id,type) DO NOTHING
    ''',
    [
      position,
      item.id,
      item.type.value,
      item.name,
      item.author,
      jsonEncode(item.tags),
      item.coverPath,
      item.time,
    ],
  );

  bool set(FavoriteItem item, {required bool included}) {
    if (included) {
      _insert(item, null);
    } else {
      _db.execute('DELETE FROM $_table WHERE id=? AND type=?', [
        item.id,
        item.type.value,
      ]);
    }
    return _db.updatedRows != 0;
  }
}
