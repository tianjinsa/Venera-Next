import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/sqlite_connection.dart';
import 'package:venera_next/network/images.dart';

const _thumbnail = 'https://cache-benchmark.invalid/cover';
const _payload = [1, 2, 3, 4];
const _index = 'cache_dir_name';
const _samples = 5;

void _seed(Directory root, int count) {
  final db = openSqliteDatabase('${root.path}/cache.db');
  try {
    db.execute('''
      CREATE TABLE cache (
        key TEXT PRIMARY KEY NOT NULL,
        dir TEXT NOT NULL,
        name TEXT NOT NULL,
        expires INTEGER NOT NULL,
        type TEXT
      )
    ''');
    final insert = db.prepare(
      'INSERT INTO cache (key, dir, name, expires) VALUES (?, ?, ?, ?)',
    );
    try {
      db.execute('BEGIN');
      final expires = DateTime.now()
          .add(const Duration(days: 7))
          .millisecondsSinceEpoch;
      for (var i = 0; i < count; i++) {
        final dir = '${i % 100}';
        final name = 'image-$i';
        final folder = Directory('${root.path}/cache/$dir');
        if (i < 100) folder.createSync(recursive: true);
        File('${folder.path}/$name').writeAsBytesSync(_payload);
        insert.execute([
          i == 0 ? '$_thumbnail@null' : name,
          dir,
          name,
          expires,
        ]);
      }
      db.execute('COMMIT');
    } finally {
      insert.dispose();
    }
  } finally {
    db.dispose();
  }
}

Future<({int scanUs, int firstBytesUs})> _sample(Directory root) async {
  final previous = CacheManager.instance;
  final manager = CacheManager.instance = CacheManager.open(
    dataPath: root.path,
    cacheRoot: root.path,
  );
  try {
    final timer = Stopwatch()..start();
    final scan = manager.start().then((_) => timer.elapsedMicroseconds);
    // Bootstrap starts the scan without waiting. The first thumbnail uses
    // the same queue through the normal image loader.
    final events = await ImageDownloader.loadThumbnail(_thumbnail, null)
        .map(
          (event) => (us: timer.elapsedMicroseconds, bytes: event.imageBytes),
        )
        .toList();
    final first = events.single;
    expect(first.bytes, _payload);
    return (scanUs: await scan, firstBytesUs: first.us);
  } finally {
    await manager.dispose();
    CacheManager.instance = previous;
  }
}

String _medianMs(Iterable<int> values) {
  final sorted = values.toList()..sort();
  return (sorted[sorted.length ~/ 2] / 1000).toStringAsFixed(2);
}

void main() {
  for (final count in [1000, 5000, 10000]) {
    test('cache startup with $count files', () async {
      final root = Directory.systemTemp.createTempSync('venera-cache-bench-');
      addTearDown(() => root.delete(recursive: true));
      _seed(root, count);
      final db = openSqliteDatabase('${root.path}/cache.db');
      addTearDown(db.dispose);

      // Warm up the Dart path and filesystem. Each measured pair starts with
      // the original schema, then reopens whatever schema the scan produced.
      await _sample(root);
      final legacy = <({int scanUs, int firstBytesUs})>[];
      final reopened = <({int scanUs, int firstBytesUs})>[];
      final indexUs = <int>[];
      for (var i = 0; i < _samples; i++) {
        db.execute('DROP INDEX IF EXISTS $_index');
        legacy.add(await _sample(root));
        reopened.add(await _sample(root));

        // Measure the migration statement in isolation on the same database.
        db.execute('DROP INDEX IF EXISTS $_index');
        final timer = Stopwatch()..start();
        db.execute('CREATE INDEX $_index ON cache (dir, name)');
        indexUs.add(timer.elapsedMicroseconds);
      }
      print(
        'files=$count median_ms '
        'legacy_scan=${_medianMs(legacy.map((row) => row.scanUs))} '
        'legacy_first_bytes=${_medianMs(legacy.map((row) => row.firstBytesUs))} '
        'reopen_scan=${_medianMs(reopened.map((row) => row.scanUs))} '
        'reopen_first_bytes=${_medianMs(reopened.map((row) => row.firstBytesUs))} '
        'create_index=${_medianMs(indexUs)}',
      );
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
