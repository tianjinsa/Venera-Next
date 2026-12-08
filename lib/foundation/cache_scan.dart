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

Future<CacheScanResult> scanCacheDirectory(String dbPath, String dir) {
  return Isolate.run(
    () => withDatabase(dbPath, (db) async {
      // Upgrade existing caches on the scan isolate. Older databases can
      // contain more than one key for a path, so the index is non-unique.
      db.execute(
        'CREATE INDEX IF NOT EXISTS cache_dir_name ON cache (dir, name)',
      );
      final ownsPath = db.prepare(
        'SELECT 1 FROM cache WHERE dir = ? AND name = ? LIMIT 1',
      );
      var totalSize = 0;
      final unmanagedFiles = <String>[];
      try {
        await for (final file in Directory(dir).list(recursive: true)) {
          if (file is File) {
            // This scan owns a worker isolate, so metadata reads can run
            // there without scheduling a separate async IO job for each file.
            final size = file.lengthSync();
            final segments = file.uri.pathSegments;
            final name = segments.last;
            final folder = segments.elementAtOrNull(segments.length - 2) ?? '*';
            if (ownsPath.select([folder, name]).isEmpty) {
              unmanagedFiles.add(file.path);
            } else {
              totalSize += size;
            }
          }
        }
      } finally {
        ownsPath.dispose();
      }
      return CacheScanResult(totalSize, unmanagedFiles);
    }),
  );
}
