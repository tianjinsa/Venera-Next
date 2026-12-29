import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/foundation/sqlite_connection.dart';

import 'webdav_library_snapshot.dart';

List<String> _readTags(String text) {
  final tags = jsonDecode(text);
  return tags is List ? tags.whereType<String>().toList() : const [];
}

// A cache miss can be rebuilt from the remote directory. One interrupted or
// incompatible snapshot must not prevent the rest of the library from loading.
Map<String, dynamic>? _readSnapshot(String? text) {
  if (text == null) return null;
  try {
    final value = jsonDecode(text);
    return value is Map<String, dynamic> ? value : null;
  } on FormatException {
    return null;
  }
}

class WebDavLibrarySummary {
  const WebDavLibrarySummary({
    required this.id,
    required this.title,
    required this.author,
    required this.tags,
    required this.cover,
  });

  final String id;
  final String title;
  final String author;
  final List<String> tags;
  final String cover;
}

class WebDavLibraryCachedComic extends WebDavLibrarySummary {
  const WebDavLibraryCachedComic({
    required super.id,
    required this.sortIndex,
    required super.title,
    required super.author,
    required super.tags,
    required super.cover,
    required this.snapshot,
    required this.remoteETag,
    required this.remoteModifiedAt,
  });

  factory WebDavLibraryCachedComic.fromRow(Row row) {
    return WebDavLibraryCachedComic(
      id: row['id'] as String,
      sortIndex: row['sort_index'] as int,
      title: row['title'] as String,
      author: row['author'] as String,
      tags: _readTags(row['tags'] as String),
      cover: row['cover'] as String,
      snapshot: _readSnapshot(row['snapshot_json'] as String?),
      remoteETag: row['remote_etag'] as String?,
      remoteModifiedAt: row['remote_modified_at'] as int?,
    );
  }

  final int sortIndex;
  final Map<String, dynamic>? snapshot;
  final String? remoteETag;
  final int? remoteModifiedAt;

  bool get isReady =>
      snapshot?['formatVersion'] == webDavLibrarySnapshotFormatVersion;

  bool hasSameRemoteVersion({String? eTag, int? modifiedAt}) =>
      _sameVersion(remoteETag, remoteModifiedAt, eTag, modifiedAt);
}

bool _sameVersion(String? cachedTag, int? cachedTime, String? tag, int? time) {
  if ((tag == null || tag.isEmpty) && time == null) return true;
  return cachedTag == tag && cachedTime == time;
}

class WebDavLibraryRemoteDirectory {
  const WebDavLibraryRemoteDirectory({
    required this.id,
    required this.sortIndex,
    this.eTag,
    this.modifiedAt,
  });

  final String id;
  final int sortIndex;
  final String? eTag;
  final int? modifiedAt;

  factory WebDavLibraryRemoteDirectory._fromRow(Row row) =>
      WebDavLibraryRemoteDirectory(
        id: row['id'] as String,
        sortIndex: row['sort_index'] as int,
        eTag: row['remote_etag'] as String?,
        modifiedAt: row['remote_modified_at'] as int?,
      );

  bool hasSameRemoteVersion({String? eTag, int? modifiedAt}) =>
      _sameVersion(this.eTag, this.modifiedAt, eTag, modifiedAt);
}

class WebDavLibraryCache {
  WebDavLibraryCache(this.path);

  final String path;
  bool _disposed = false;

  Database? _db;

  Database get _database {
    if (_disposed) throw StateError('WebDAV cache is disposed');
    if (_db != null) return _db!;
    final db = openSqliteDatabase(path);
    try {
      db.execute('''
      CREATE TABLE IF NOT EXISTS webdav_library_comics (
        config_key TEXT NOT NULL,
        id TEXT NOT NULL,
        sort_index INTEGER NOT NULL,
        title TEXT NOT NULL,
        author TEXT NOT NULL,
        tags TEXT NOT NULL,
        cover TEXT NOT NULL,
        snapshot_json TEXT,
        remote_etag TEXT,
        remote_modified_at INTEGER,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (config_key, id)
      );
    ''');
      db.execute('''
      CREATE INDEX IF NOT EXISTS webdav_library_comics_page
      ON webdav_library_comics(config_key, sort_index);
    ''');
      db.execute('''
      CREATE TABLE IF NOT EXISTS webdav_library_state (
        config_key TEXT PRIMARY KEY,
        last_successful_sync INTEGER NOT NULL DEFAULT 0,
        index_initialized INTEGER NOT NULL DEFAULT 0
      );
    ''');
      final stateColumns = db.select(
        'PRAGMA table_info(webdav_library_state);',
      );
      if (!stateColumns.any((row) => row['name'] == 'index_initialized')) {
        db.execute(
          'ALTER TABLE webdav_library_state ADD COLUMN index_initialized INTEGER NOT NULL DEFAULT 0;',
        );
      }
    } catch (_) {
      db.dispose();
      rethrow;
    }
    _db = db;
    return db;
  }

  int count(String configKey) {
    return _database.select(
          'SELECT COUNT(*) AS count FROM webdav_library_comics WHERE config_key = ?;',
          [configKey],
        ).single['count']
        as int;
  }

  // A listing does not need chapter metadata or the per-image manifest.
  List<WebDavLibrarySummary> summaryPage(
    String configKey, {
    required int page,
    required int pageSize,
  }) => [
    for (final row in _database.select(
      '''
      SELECT id, title, author, cover, tags FROM webdav_library_comics
      WHERE config_key = ? ORDER BY sort_index LIMIT ? OFFSET ?;
      ''',
      [configKey, pageSize, (page - 1) * pageSize],
    ))
      WebDavLibrarySummary(
        id: row['id'] as String,
        title: row['title'] as String,
        author: row['author'] as String,
        cover: row['cover'] as String,
        tags: _readTags(row['tags'] as String),
      ),
  ];

  List<WebDavLibraryCachedComic> page(
    String configKey, {
    required int page,
    required int pageSize,
  }) {
    final offset = (page - 1) * pageSize;
    return _database
        .select(
          '''
          SELECT * FROM webdav_library_comics
          WHERE config_key = ?
          ORDER BY sort_index
          LIMIT ? OFFSET ?;
          ''',
          [configKey, pageSize, offset],
        )
        .map(WebDavLibraryCachedComic.fromRow)
        .toList();
  }

  Map<String, WebDavLibraryCachedComic> all(String configKey) {
    return {
      for (final row in _database.select(
        'SELECT * FROM webdav_library_comics WHERE config_key = ?;',
        [configKey],
      ))
        row['id'] as String: WebDavLibraryCachedComic.fromRow(row),
    };
  }

  WebDavLibraryRemoteDirectory? directory(String configKey, String id) {
    final rows = _database.select(
      '''
      SELECT id, sort_index, remote_etag, remote_modified_at
      FROM webdav_library_comics WHERE config_key = ? AND id = ?;
      ''',
      [configKey, id],
    );
    return rows.isEmpty
        ? null
        : WebDavLibraryRemoteDirectory._fromRow(rows.single);
  }

  /// Return only usable snapshots. The remote version on a placeholder or an
  /// older format is not sufficient evidence for skipping a directory read.
  Map<String, WebDavLibraryRemoteDirectory> readyDirectories(String configKey) {
    final db = _database;
    try {
      final rows = db.select(
        r'''
        SELECT id, sort_index, remote_etag, remote_modified_at
        FROM webdav_library_comics WHERE config_key = ?
          AND CASE WHEN json_valid(snapshot_json)
                   THEN json_extract(snapshot_json, '$.formatVersion') END = ?;
        ''',
        [configKey, webDavLibrarySnapshotFormatVersion],
      );
      return {
        for (final row in rows)
          row['id'] as String: WebDavLibraryRemoteDirectory._fromRow(row),
      };
    } on SqliteException catch (e) {
      if (!e.message.contains('no such function: json_')) rethrow;
    }

    // Older SQLite builds may omit JSON functions. Decode one manifest at
    // a time, retaining only its directory metadata in the result.
    final statement = db.prepare('''
      SELECT id, sort_index, remote_etag, remote_modified_at, snapshot_json
      FROM webdav_library_comics WHERE config_key = ? AND snapshot_json IS NOT NULL;
    ''');
    try {
      final result = <String, WebDavLibraryRemoteDirectory>{};
      final cursor = statement.selectCursor([configKey]);
      while (cursor.moveNext()) {
        final row = cursor.current;
        final snapshot = _readSnapshot(row['snapshot_json'] as String);
        if (snapshot?['formatVersion'] == webDavLibrarySnapshotFormatVersion) {
          result[row['id'] as String] = WebDavLibraryRemoteDirectory._fromRow(
            row,
          );
        }
      }
      return result;
    } finally {
      statement.dispose();
    }
  }

  WebDavLibraryCachedComic? find(String configKey, String id) {
    final rows = _database.select(
      '''
      SELECT * FROM webdav_library_comics
      WHERE config_key = ? AND id = ?
      LIMIT 1;
      ''',
      [configKey, id],
    );
    return rows.isEmpty ? null : WebDavLibraryCachedComic.fromRow(rows.single);
  }

  void replaceDirectoryIndex(
    String configKey,
    List<WebDavLibraryRemoteDirectory> directories,
  ) {
    final db = _database;
    db.execute('BEGIN IMMEDIATE;');
    try {
      final remoteIds = directories.map((entry) => entry.id).toSet();
      final positions = {
        for (final row in db.select(
          'SELECT id, sort_index FROM webdav_library_comics WHERE config_key = ?;',
          [configKey],
        ))
          row['id'] as String: row['sort_index'] as int,
      };
      for (final id in positions.keys) {
        if (!remoteIds.contains(id)) {
          db.execute(
            'DELETE FROM webdav_library_comics WHERE config_key = ? AND id = ?;',
            [configKey, id],
          );
        }
      }

      // Preserve the last successfully inspected version until a replacement
      // snapshot is committed. Reordering only updates the sort position.
      final now = DateTime.now().millisecondsSinceEpoch;
      final upsert = db.prepare('''
        INSERT INTO webdav_library_comics (
          config_key, id, sort_index, title, author, tags, cover,
          snapshot_json, remote_etag, remote_modified_at, updated_at
        ) VALUES (?, ?, ?, ?, '', '[]', '', NULL, ?, ?, ?)
        ON CONFLICT(config_key, id) DO UPDATE SET
          sort_index = excluded.sort_index;
      ''');
      try {
        for (final directory in directories) {
          if (positions[directory.id] == directory.sortIndex) continue;
          upsert.execute([
            configKey,
            directory.id,
            directory.sortIndex,
            directory.id,
            directory.eTag,
            directory.modifiedAt,
            now,
          ]);
          positions[directory.id] = directory.sortIndex;
        }
      } finally {
        upsert.dispose();
      }
      db.execute(
        '''
        INSERT INTO webdav_library_state(
          config_key, last_successful_sync, index_initialized
        ) VALUES (?, 0, 1)
        ON CONFLICT(config_key) DO UPDATE SET index_initialized = 1
        WHERE index_initialized != 1;
        ''',
        [configKey],
      );
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void upsertSnapshot(String configKey, WebDavLibraryCachedComic comic) {
    _database.execute(
      '''
      INSERT INTO webdav_library_comics (
        config_key, id, sort_index, title, author, tags, cover,
        snapshot_json, remote_etag, remote_modified_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(config_key, id) DO UPDATE SET
        sort_index = excluded.sort_index,
        title = excluded.title,
        author = excluded.author,
        tags = excluded.tags,
        cover = excluded.cover,
        snapshot_json = excluded.snapshot_json,
        remote_etag = excluded.remote_etag,
        remote_modified_at = excluded.remote_modified_at,
        updated_at = excluded.updated_at;
      ''',
      [
        configKey,
        comic.id,
        comic.sortIndex,
        comic.title,
        comic.author,
        jsonEncode(comic.tags),
        comic.cover,
        jsonEncode(comic.snapshot),
        comic.remoteETag,
        comic.remoteModifiedAt,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
  }

  int lastSuccessfulSync(String configKey) {
    final rows = _database.select(
      'SELECT last_successful_sync FROM webdav_library_state WHERE config_key = ?;',
      [configKey],
    );
    return rows.isEmpty ? 0 : rows.single['last_successful_sync'] as int;
  }

  bool hasDirectoryIndex(String configKey) {
    final rows = _database.select(
      'SELECT index_initialized FROM webdav_library_state WHERE config_key = ?;',
      [configKey],
    );
    return rows.isNotEmpty && rows.single['index_initialized'] == 1;
  }

  void setLastSuccessfulSync(String configKey, int timestamp) {
    _database.execute(
      '''
      INSERT INTO webdav_library_state(config_key, last_successful_sync)
      VALUES (?, ?)
      ON CONFLICT(config_key) DO UPDATE SET
        last_successful_sync = excluded.last_successful_sync;
      ''',
      [configKey, timestamp],
    );
  }

  void clear(String configKey) {
    final db = _database;
    db.execute('BEGIN IMMEDIATE;');
    try {
      db.execute('DELETE FROM webdav_library_comics WHERE config_key = ?;', [
        configKey,
      ]);
      db.execute('DELETE FROM webdav_library_state WHERE config_key = ?;', [
        configKey,
      ]);
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _db?.dispose();
    _db = null;
  }
}
