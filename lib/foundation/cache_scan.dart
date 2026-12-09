import 'dart:isolate';
import 'dart:io';
import 'sqlite_connection.dart';

class CacheScanResult {
  const CacheScanResult(this.totalSize, this.unmanagedFiles);
  final int totalSize;
  final List<String> unmanagedFiles;
}

typedef CacheScanner =
    Future<CacheScanResult> Function(String dbPath, String directory);

// Bound the snapshot on appliances with limited RAM. Larger caches keep
// using the prepared index one file at a time.
const _maxSnapshotRows = 20000;

Future<CacheScanResult> scanCacheDirectory(String dbPath, String dir) {
  return Isolate.run(
    () => withDatabase(dbPath, (db) async {
      // Older databases can contain more than one key for a path.
      db.execute(
        'CREATE INDEX IF NOT EXISTS cache_dir_name ON cache (dir, name)',
      );
      int dataVersion() =>
          db.select('PRAGMA data_version').single['data_version'] as int;

      final version = dataVersion();
      // These are normally binary text columns. Leave any legacy collation
      // to SQLite rather than imposing Dart string equality on it.
      final binary = db
          .select("PRAGMA index_xinfo('cache_dir_name')")
          .where((column) => column['key'] == 1)
          .every((column) => column['coll'] == 'BINARY');
      final rowCount =
          db.select('SELECT count(*) AS n FROM (SELECT 1 FROM cache LIMIT ?)', [
                _maxSnapshotRows + 1,
              ]).single['n']
              as int;
      if (binary && rowCount <= _maxSnapshotRows) {
        final paths = {
          for (final row in db.select('SELECT dir, name FROM cache LIMIT ?', [
            _maxSnapshotRows + 1,
          ]))
            if ((row['dir'], row['name']) case (
              final String folder,
              final String name,
            ))
              (folder, name),
        };
        final result = await _scanFiles(dir, paths.contains);
        // The normal CacheManager queue serializes mutations. A separate
        // SQLite writer must not invalidate the captured ownership silently.
        if (dataVersion() == version) return result;
      }

      final ownsPath = db.prepare(
        'SELECT 1 FROM cache WHERE dir = ? AND name = ? LIMIT 1',
      );
      try {
        return await _scanFiles(
          dir,
          (path) => ownsPath.select([path.$1, path.$2]).isNotEmpty,
        );
      } finally {
        ownsPath.dispose();
      }
    }),
  );
}

Future<CacheScanResult> _scanFiles(
  String dir,
  bool Function((String, String)) owns,
) async {
  var totalSize = 0;
  final unmanagedFiles = <String>[];
  await for (final file in Directory(dir).list(recursive: true)) {
    if (file is! File) continue;
    // The worker reads metadata directly without one async job per file.
    final size = file.lengthSync();
    final segments = file.uri.pathSegments;
    final path = (
      segments.elementAtOrNull(segments.length - 2) ?? '*',
      segments.last,
    );
    if (owns(path)) {
      totalSize += size;
    } else {
      unmanagedFiles.add(file.path);
    }
  }
  return CacheScanResult(totalSize, unmanagedFiles);
}
