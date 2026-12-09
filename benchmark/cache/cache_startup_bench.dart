import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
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

class _ReopenProbe {
  final clock = Stopwatch()..start();
  late int requested, lookup;

  int get us => clock.elapsedMicroseconds;
}

class _ObservedCache extends CacheManager {
  _ObservedCache(Directory root, this.probe)
    : super.open(
        dataPath: root.path,
        cacheRoot: root.path,
        openDatabase: (path) =>
            _ObservedDatabase(openSqliteDatabase(path), probe),
      );

  final _ReopenProbe probe;

  @override
  Future<Uint8List?> readCache(String key) {
    probe.requested = probe.us;
    return super.readCache(key);
  }
}

class _ObservedDatabase implements Database {
  _ObservedDatabase(this.inner, this.probe);

  final Database inner;
  final _ReopenProbe probe;

  @override
  ResultSet select(String sql, [List<Object?> parameters = const []]) {
    if (sql.contains('WHERE key = ?') &&
        parameters.single == '$_thumbnail@null') {
      probe.lookup = probe.us;
    }
    return inner.select(sql, parameters);
  }

  @override
  void execute(String sql, [List<Object?> parameters = const []]) =>
      inner.execute(sql, parameters);

  @override
  void dispose() => inner.dispose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<
  ({int openUs, int scanUs, int queueUs, int hitUs, int firstUs, int peakBytes})
>
_reopen(Directory root) async {
  final probe = _ReopenProbe();
  final previous = CacheManager.instance;
  final manager = CacheManager.instance = _ObservedCache(root, probe);
  final opened = probe.us;
  final rssBefore = ProcessInfo.currentRss;
  var peak = rssBefore;
  final sampler = Timer.periodic(const Duration(milliseconds: 4), (_) {
    final rss = ProcessInfo.currentRss;
    if (rss > peak) peak = rss;
  });
  try {
    final scan = manager.start().then((_) => probe.us - opened);
    final image = await ImageDownloader.loadThumbnail(_thumbnail, null).first;
    final first = probe.us;
    expect(image.imageBytes, _payload);
    return (
      openUs: opened,
      scanUs: await scan,
      queueUs: probe.lookup - probe.requested,
      hitUs: first - probe.lookup,
      firstUs: first - opened,
      peakBytes: peak - rssBefore,
    );
  } finally {
    sampler.cancel();
    await manager.dispose();
    CacheManager.instance = previous;
  }
}

enum _StatMode { asyncLength, syncLength }

enum _OwnershipMode { indexed, snapshot }

Future<
  ({
    int openUs,
    int setupUs,
    int listUs,
    int statUs,
    int pathUs,
    int queryUs,
    int totalUs,
    int bytes,
  })
>
_profile(String root, _StatMode mode, _OwnershipMode ownership) =>
    Isolate.run(() async {
      final clock = Stopwatch()..start();
      final db = openSqliteDatabase('$root/cache.db');
      final open = clock.elapsedMicroseconds;
      final ownsPath = ownership == _OwnershipMode.indexed
          ? db.prepare('SELECT 1 FROM cache WHERE dir = ? AND name = ? LIMIT 1')
          : null;
      final paths = ownership == _OwnershipMode.snapshot
          ? {
              for (final row in db.select('SELECT dir, name FROM cache'))
                (row['dir'] as String, row['name'] as String),
            }
          : null;
      final setupUs = clock.elapsedMicroseconds - open;
      final files = StreamIterator(
        Directory('$root/cache').list(recursive: true),
      );
      var listUs = 0, statUs = 0, pathUs = 0, queryUs = 0, bytes = 0;
      try {
        while (true) {
          var start = clock.elapsedMicroseconds;
          final next = await files.moveNext();
          listUs += clock.elapsedMicroseconds - start;
          if (!next) break;
          final file = files.current;
          if (file is! File) continue;
          start = clock.elapsedMicroseconds;
          final size = switch (mode) {
            _StatMode.asyncLength => await file.length(),
            _StatMode.syncLength => file.lengthSync(),
          };
          statUs += clock.elapsedMicroseconds - start;
          start = clock.elapsedMicroseconds;
          final path = file.uri.pathSegments;
          final dir = path[path.length - 2];
          final name = path.last;
          pathUs += clock.elapsedMicroseconds - start;
          start = clock.elapsedMicroseconds;
          final owned =
              paths?.contains((dir, name)) ??
              ownsPath!.select([dir, name]).isNotEmpty;
          queryUs += clock.elapsedMicroseconds - start;
          if (owned) bytes += size;
        }
        return (
          openUs: open,
          setupUs: setupUs,
          pathUs: pathUs,
          listUs: listUs,
          statUs: statUs,
          queryUs: queryUs,
          totalUs: clock.elapsedMicroseconds,
          bytes: bytes,
        );
      } finally {
        await files.cancel();
        ownsPath?.dispose();
        db.dispose();
      }
    });

void main() {
  test('indexed cache reopen breakdown and first image', () async {
    const count = int.fromEnvironment(
      'VENERA_CACHE_FILE_COUNT',
      defaultValue: 10000,
    );
    final root = Directory.systemTemp.createTempSync('venera-cache-reopen-');
    addTearDown(() => root.delete(recursive: true));
    _seed(root, count);
    final db = openSqliteDatabase('${root.path}/cache.db');
    db.execute('CREATE INDEX $_index ON cache (dir, name)');
    db.dispose();

    await _reopen(root);
    final samples = [for (var i = 0; i < _samples; i++) await _reopen(root)];
    print(
      'cache reopen files=$count '
      'open_ms=${_medianMs(samples.map((s) => s.openUs))} '
      'scan_ms=${_medianMs(samples.map((s) => s.scanUs))} '
      'foreground_queue_ms=${_medianMs(samples.map((s) => s.queueUs))} '
      'foreground_lookup_read_ms=${_medianMs(samples.map((s) => s.hitUs))} '
      'first_bytes_ms=${_medianMs(samples.map((s) => s.firstUs))} '
      'sampled_rss_delta_kib=${samples.map((s) => s.peakBytes ~/ 1024).join('/')}',
    );
    if (const bool.fromEnvironment('VENERA_CACHE_REOPEN_ONLY')) return;
    for (final (mode, ownership) in [
      (_StatMode.asyncLength, _OwnershipMode.indexed),
      (_StatMode.syncLength, _OwnershipMode.indexed),
      (_StatMode.syncLength, _OwnershipMode.snapshot),
    ]) {
      await _profile(root.path, mode, ownership);
      final profiles = [
        for (var i = 0; i < _samples; i++)
          await _profile(root.path, mode, ownership),
      ];
      expect(profiles.map((p) => p.bytes).toSet(), {count * _payload.length});
      print(
        'cache breakdown files=$count mode=${mode.name} ownership=${ownership.name} '
        'worker_open_ms=${_medianMs(profiles.map((p) => p.openUs))} '
        'directory_ms=${_medianMs(profiles.map((p) => p.listUs))} '
        'file_stat_ms=${_medianMs(profiles.map((p) => p.statUs))} '
        'ownership_setup_ms=${_medianMs(profiles.map((p) => p.setupUs))} '
        'path_ms=${_medianMs(profiles.map((p) => p.pathUs))} '
        'ownership_lookup_ms=${_medianMs(profiles.map((p) => p.queryUs))} '
        'total_ms=${_medianMs(profiles.map((p) => p.totalUs))}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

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
