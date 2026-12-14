import 'dart:async';

import 'cache_scan.dart';
import 'cover_cache_record.dart';
import 'log.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/foundation/file_system.dart';
import 'package:venera_next/foundation/sqlite_connection.dart';

import 'app.dart';

class CacheManager {
  static CacheManager? instance;

  /// The compatibility singleton resolves paths once; owned instances can use
  /// independent directories and scanners without global test overrides.
  factory CacheManager() => instance ??= CacheManager.open(
    dataPath: App.dataPath,
    cacheRoot: App.cachePath,
  );

  late final Database _db;
  final String _dbPath;
  final String _cachePath;
  final CacheScanner _scan;
  Future<void> _operations = Future.value();
  Map<String, Completer<Uint8List?>>? _thumbnailReads;
  Future<void>? _initialScanTask;
  Future<void>? _disposal;
  bool _closing = false;
  bool get isClosing => _closing;
  int _currentSize = 0;
  int get currentSize => _currentSize;
  int _directoryIndex = 0;
  int _writesSincePrune = 0;
  int _limitSize = 2 * 1024 * 1024 * 1024;

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    if (_closing) return Future.error(StateError('CacheManager is closing'));
    // A new operation separates reads admitted before and after it.
    _thumbnailReads = null;
    final next = _operations.then((_) => operation());
    _operations = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  /// Start one initial scan. Later operations are ordered after it.
  Future<void> start() {
    if (_closing) return Future.error(StateError('CacheManager is closing'));
    return _initialScanTask ??= _enqueue(_runInitialScan);
  }

  /// Finish accepted operations before closing SQLite. No new work is accepted.
  Future<void> dispose() {
    _closing = true;
    return _disposal ??= _operations.then((_) {
      _db.dispose();
      // Do not reopen the singleton while accepted writes are still draining.
      if (identical(instance, this)) instance = null;
    });
  }

  CacheManager.open({
    required String dataPath,
    required String cacheRoot,
    CacheScanner scanner = scanCacheDirectory,
    Database Function(String)? openDatabase,
  }) : _dbPath = '$dataPath/cache.db',
       _cachePath = '$cacheRoot/cache',
       _scan = scanner {
    Directory(_cachePath).createSync(recursive: true);
    // The manager owns the returned connection, even if schema setup fails.
    final database = (openDatabase ?? openSqliteDatabase)(_dbPath);
    try {
      database.execute('''
      CREATE TABLE IF NOT EXISTS cache (
        key TEXT PRIMARY KEY NOT NULL,
        dir TEXT NOT NULL,
        name TEXT NOT NULL,
        expires INTEGER NOT NULL,
        type TEXT
      )
      ''');
      database.execute('''
        CREATE TABLE IF NOT EXISTS cover_validation (
          identity TEXT PRIMARY KEY NOT NULL,
          url TEXT NOT NULL,
          thumbnail_key TEXT NOT NULL UNIQUE,
          cache_key TEXT NOT NULL,
          checked_at INTEGER NOT NULL,
          request_key TEXT NOT NULL,
          etag TEXT,
          last_modified TEXT
        );
      ''');
      database.execute(
        'CREATE INDEX IF NOT EXISTS cover_checked ON cover_validation(checked_at)',
      );
      _db = database;
    } catch (_) {
      database.dispose();
      rethrow;
    }
  }

  Future<void> _runInitialScan() async {
    try {
      final result = await _scan(_dbPath, _cachePath);
      _currentSize = result.totalSize;
      for (final path in result.unmanagedFiles) {
        final file = File(path);
        final segments = file.uri.pathSegments;
        final name = segments.last;
        final directory = segments.elementAtOrNull(segments.length - 2) ?? '*';
        // Recheck ownership before deleting a file reported by the scan.
        if (_db.select('SELECT key FROM cache WHERE dir = ? AND name = ?', [
          directory,
          name,
        ]).isNotEmpty) {
          continue;
        }
        if (await file.exists()) await file.delete();
      }
      await _checkCache();
    } catch (error, stack) {
      // Preserve the size tracked by accepted writes when scanning fails.
      Log.error('Cache scan', error, stack);
    }
  }

  /// set cache size limit in MB
  void setLimitSize(int size) {
    if (_closing) throw StateError('CacheManager is closing');
    _limitSize = size * 1024 * 1024;
  }

  /// Write cache to disk.
  Future<void> writeCache(
    String key,
    List<int> data, [
    int duration = 7 * 24 * 60 * 60 * 1000,
  ]) {
    // Snapshot accepted writes without retaining a word-sized list per byte.
    // The caller can reuse/mutate its buffer while this write is queued.
    final bytes = Uint8List.fromList(data);
    return _enqueue(() => _writeCache(key, bytes, duration));
  }

  // Keep the actual cache key with the delivered buffer. It can differ from
  // both the Flutter resize key and the URL due to a validated cover alias.
  final _thumbnailOrigins = Expando<({String key, bool disk})>();
  ({String key, bool disk})? thumbnailOrigin(Uint8List bytes) =>
      _thumbnailOrigins[bytes];

  /// A late decoder error must never evict a successful racing replacement.
  Future<void> discardCorruptThumbnail(String key, Uint8List bytes) => _enqueue(
    () async {
      final file = await _findCache(key);
      if (file == null || !listEquals(await file.readAsBytes(), bytes)) return;
      await _delete(key);
      _db.execute('DELETE FROM cover_validation WHERE cache_key = ?', [key]);
    },
  );

  /// A thumbnail that started on a miss must not replace a newer cache entry.
  Future<void> writeCacheIfMissing(
    String key,
    Uint8List data, {
    ThumbnailValidators? validators,
  }) {
    _thumbnailOrigins[data] = (key: key, disk: false);
    return _enqueue(() async {
      if (await _findCache(key) == null) {
        await _writeCache(key, data, 7 * 24 * 60 * 60 * 1000, validators);
      }
    });
  }

  Future<void> _writeCache(
    String key,
    List<int> data, [
    int duration = 7 * 24 * 60 * 60 * 1000,
    ThumbnailValidators? validators,
  ]) async {
    _directoryIndex = (_directoryIndex + 1) % 100;
    final existing = _db.select('SELECT dir, name FROM cache WHERE key = ?', [
      key,
    ]);
    final old = existing.isEmpty ? null : existing.first;
    if (old?['dir'] == _directoryIndex.toString()) {
      _directoryIndex = (_directoryIndex + 1) % 100;
    }
    final dir = _directoryIndex;
    var name = md5.convert(key.codeUnits).toString();
    var file = File('$_cachePath/$dir/$name');
    try {
      await file.create(recursive: true);
      await file.writeAsBytes(data);
      var expires = DateTime.now().millisecondsSinceEpoch + duration;
      _db.execute(
        '''
      INSERT OR REPLACE INTO cache (key, dir, name, expires, type) VALUES (?, ?, ?, ?, ?)
    ''',
        [
          key,
          dir.toString(),
          name,
          expires,
          validators?.encode(DateTime.now()),
        ],
      );
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
    _currentSize += data.length;
    if (old != null) {
      final previous = File('$_cachePath/${old['dir']}/${old['name']}');
      if (await previous.exists()) {
        final size = await previous.length();
        await previous.delete();
        _currentSize -= size;
      }
    }
    if (_currentSize > _limitSize) await _checkCache();
  }

  /// Find cache by key.
  /// Missing, expired and empty files are discarded before renewal.
  Future<File?> findCache(String key) => _enqueue(() => _findCache(key));

  /// Consecutive thumbnail reads can overlap file I/O. Refresh, eviction and
  /// shutdown still wait for the group before touching its files.
  Future<Uint8List?> readCache(String key) {
    if (_closing) return Future.error(StateError('CacheManager is closing'));
    final reads = _thumbnailReads ?? _queueThumbnailReads();
    final existing = reads[key];
    if (existing != null) {
      return existing.future.then((bytes) {
        if (bytes == null) return null;
        final copy = Uint8List.fromList(bytes);
        _thumbnailOrigins[copy] = _thumbnailOrigins[bytes];
        return copy;
      });
    }
    final result = reads[key] = Completer<Uint8List?>();
    return result.future;
  }

  Map<String, Completer<Uint8List?>> _queueThumbnailReads() {
    final reads = <String, Completer<Uint8List?>>{};
    unawaited(
      _enqueue(() async {
        while (reads.isNotEmpty) {
          final paths = <(Object?, Object?)>{};
          final next = reads.entries.take(6).toList();
          await Future.wait(
            next.map((entry) async {
              var key = entry.key;
              var deferredAlias = false;
              try {
                // On a cold start the provider can beat the visibility check.
                // Use the last validated version before consulting a legacy URL.
                final row = _db
                    .select(
                      '''
                  SELECT * FROM cache WHERE key = COALESCE((
                    SELECT v.cache_key FROM cover_validation v
                    JOIN cache c ON c.key = v.cache_key
                    WHERE v.thumbnail_key = ?
                  ), ?)
                ''',
                      [key, key],
                    )
                    .firstOrNull;
                if (row == null) {
                  entry.value.complete(null);
                  return;
                }
                // Legacy entries can name the same file. An expired alias
                // must not delete a file that an earlier reader still needs.
                if (!paths.add((row['dir'], row['name']))) {
                  deferredAlias = true;
                  return;
                }
                key = row['key'] as String;
                final file = await _usableCacheFile(key, row);
                final bytes = await file?.readAsBytes();
                if (bytes != null) {
                  _thumbnailOrigins[bytes] = (key: key, disk: true);
                }
                entry.value.complete(bytes);
              } catch (error, stack) {
                entry.value.completeError(error, stack);
              } finally {
                if (!deferredAlias) reads.remove(entry.key);
              }
            }),
          );
        }
        if (identical(_thumbnailReads, reads)) _thumbnailReads = null;
      }),
    );
    return _thumbnailReads = reads;
  }

  Row? _cacheRow(String key) =>
      _db.select('SELECT * FROM cache WHERE key = ?', [key]).firstOrNull;

  Future<File?> _findCache(String key) async {
    final row = _cacheRow(key);
    return row == null ? null : _usableCacheFile(key, row);
  }

  Future<File?> _usableCacheFile(String key, Row row) async {
    var dir = row['dir'] as String;
    var name = row['name'] as String;
    var expires = row['expires'] as int;
    var file = File('$_cachePath/$dir/$name');
    var now = DateTime.now().millisecondsSinceEpoch;
    if (expires < now) {
      // expired
      _db.execute(
        '''
        DELETE FROM cache
        WHERE key = ?
      ''',
        [key],
      );
      if (await file.exists()) {
        await file.delete();
      }
      return null;
    }
    final stat = await file.stat();
    if (stat.type == FileSystemEntityType.file) {
      if (stat.size == 0) {
        await _delete(key);
        return null;
      }
      // update time
      var expires = now + 7 * 24 * 60 * 60 * 1000;
      _db.execute(
        '''
        UPDATE cache
        SET expires = ?
        WHERE key = ?
      ''',
        [expires, key],
      );
      return file;
    } else {
      _db.execute(
        '''
        DELETE FROM cache
        WHERE key = ?
      ''',
        [key],
      );
    }
    return null;
  }

  /// Check cache size and delete expired cache.
  /// If current size is greater than limit size,
  /// delete cache until current size is less than limit size.
  Future<void> checkCache() => _enqueue(_checkCache);

  Future<void> _checkCache() async {
    var res = _db.select(
      '''
        SELECT * FROM cache
        WHERE expires < ?
      ''',
      [DateTime.now().millisecondsSinceEpoch],
    );
    for (var row in res) {
      var dir = row['dir'] as String;
      var name = row['name'] as String;
      var file = File('$_cachePath/$dir/$name');
      if (await file.exists()) {
        var size = await file.length();
        _currentSize = _currentSize - size;
        await file.delete();
      }
    }
    if (res.isNotEmpty) {
      _db.execute(
        '''
        DELETE FROM cache
        WHERE expires < ?
      ''',
        [DateTime.now().millisecondsSinceEpoch],
      );
    }

    // Most writes displace few files. Grow the next batch only when the
    // first ten were insufficient, keeping the uncommitted prefix bounded.
    var batchSize = 10;
    while (_currentSize > _limitSize) {
      final res = _db.select(
        '''
          SELECT key, dir, name FROM cache
          ORDER BY expires ASC, rowid ASC
          LIMIT ?
        ''',
        [batchSize],
      );
      if (res.isEmpty) {
        // There are many files unmanaged by the cache manager.
        // Clear all cache.
        await Directory(_cachePath).delete(recursive: true);
        Directory(_cachePath).createSync(recursive: true);
        break;
      }
      final removed = <String>[];
      try {
        for (final row in res) {
          final file = File('$_cachePath/${row['dir']}/${row['name']}');
          final stat = await file.stat();
          if (stat.type == FileSystemEntityType.file) {
            await file.delete();
            _currentSize -= stat.size;
          }
          removed.add(row['key'] as String);
          if (_currentSize <= _limitSize) break;
        }
      } finally {
        // Commit only missing files and completed deletions. If a later file
        // fails, its row survives and the successful prefix is still recorded.
        if (removed.isNotEmpty) {
          final placeholders = List.filled(removed.length, '?').join(',');
          _db.execute(
            'DELETE FROM cache WHERE key IN ($placeholders)',
            removed,
          );
        }
      }
      batchSize = 64;
    }
  }

  /// Delete cache by key.
  Future<void> delete(String key) => _enqueue(() => _delete(key));

  /// Ordinary network misses already paid for the response. Its validators
  /// and fetch time belong to those exact bytes, independent of LRU renewal.
  Future<CoverCacheRecord?> readThumbnailRecord(String url, String key) =>
      _enqueue(() async {
        final row = _cacheRow(key);
        if (row == null) return null;
        final value = row['type'];
        if (value is! String || !value.startsWith('thumbnail:')) return null;
        try {
          final record = ThumbnailValidators.decode(value);
          if (await _usableCacheFile(key, row) == null) return null;
          return CoverCacheRecord(
            url: url,
            cacheKey: key,
            thumbnailKey: key,
            checkedAt: record.time,
            validators: record.validators,
          );
        } on FormatException {
          return null;
        }
      });

  Future<CoverCacheRecord?> readCoverRecord(String identity) =>
      _enqueue(() async {
        final row = _db.select(
          'SELECT * FROM cover_validation WHERE identity = ?;',
          [identity],
        ).firstOrNull;
        if (row == null) return null;
        return CoverCacheRecord(
          url: row['url'] as String,
          cacheKey: row['cache_key'] as String,
          thumbnailKey: row['thumbnail_key'] as String,
          checkedAt: DateTime.fromMillisecondsSinceEpoch(
            row['checked_at'] as int,
            isUtc: true,
          ),
          validators: ThumbnailValidators(
            requestKey: row['request_key'] as String,
            etag: row['etag'] as String?,
            lastModified: row['last_modified'] as String?,
          ),
        );
      });

  Future<void> writeCoverRecord(
    String identity,
    CoverCacheRecord record, {
    void Function()? checkActive,
  }) => _enqueue(() async {
    checkActive?.call();
    _db.execute(
      '''
          INSERT OR REPLACE INTO cover_validation
            (identity, url, thumbnail_key, cache_key, checked_at, request_key, etag, last_modified)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        ''',
      [
        identity,
        record.url,
        record.thumbnailKey,
        record.cacheKey,
        record.checkedAt.millisecondsSinceEpoch,
        record.validators.requestKey,
        record.validators.etag,
        record.validators.lastModified,
      ],
    );
    // Amortize pruning so each validation doesn't walk 4096 index entries.
    if (++_writesSincePrune < 64) return;
    _writesSincePrune = 0;
    _db.execute('''
          DELETE FROM cover_validation WHERE identity IN (
            SELECT identity FROM cover_validation
            ORDER BY checked_at DESC LIMIT -1 OFFSET 4096
          );
        ''');
  });

  Future<void> _delete(String key) async {
    var res = _db.select(
      '''
      SELECT * FROM cache
      WHERE key = ?
    ''',
      [key],
    );
    if (res.isEmpty) {
      return;
    }
    var row = res.first;
    var dir = row['dir'] as String;
    var name = row['name'] as String;
    var file = File('$_cachePath/$dir/$name');
    var fileSize = 0;
    if (await file.exists()) {
      fileSize = await file.length();
      await file.delete();
    }
    _db.execute(
      '''
      DELETE FROM cache
      WHERE key = ?
    ''',
      [key],
    );
    _currentSize -= fileSize;
  }

  /// Delete all cache.
  Future<void> clear() => _enqueue(_clear);

  Future<void> _clear() async {
    await Directory(_cachePath).delete(recursive: true);
    Directory(_cachePath).createSync(recursive: true);
    _db.execute('''
      DELETE FROM cache
    ''');
    _db.execute('DELETE FROM cover_validation;');
    _currentSize = 0;
  }
}
