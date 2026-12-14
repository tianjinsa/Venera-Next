import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/cache_scan.dart';

({CacheManager manager, Directory root}) fixture({
  CacheScanner scanner = scanCacheDirectory,
}) {
  final root = Directory.systemTemp.createTempSync('venera-cache-');
  final manager = CacheManager.open(
    dataPath: root.path,
    cacheRoot: root.path,
    scanner: scanner,
  );
  addTearDown(() async {
    await manager.dispose();
    await root.delete(recursive: true);
  });
  return (manager: manager, root: root);
}

void main() {
  for (final typed in [false, true]) {
    test(
      'queued byte snapshots survive caller mutation: typed=$typed',
      () async {
        final gate = Completer<CacheScanResult>();
        final f = fixture(scanner: (_, _) => gate.future);
        final scanning = f.manager.start();
        final backing = Uint8List.fromList([99, 0, 128, 255, 88]);
        final List<int> bytes = typed
            ? Uint8List.sublistView(backing, 1, 4)
            : [0, 128, 255];
        final writing = f.manager.writeCache('snapshot', bytes);
        bytes.fillRange(0, bytes.length, 42);
        gate.complete(const CacheScanResult(0, []));
        await Future.wait([scanning, writing]);
        final cached = await f.manager.findCache('snapshot');
        expect(await cached!.readAsBytes(), [0, 128, 255]);
        expect(f.manager.currentSize, 3);
      },
    );
  }

  test(
    'thumbnail reads preserve write order and legacy file aliases',
    () async {
      final f = fixture();
      final directory = Directory('${f.root.path}/cache/9')..createSync();
      File('${directory.path}/shared').writeAsBytesSync([7, 8, 9]);
      final db = sqlite3.open('${f.root.path}/cache.db');
      addTearDown(db.dispose);
      final future = DateTime.now()
          .add(const Duration(days: 1))
          .millisecondsSinceEpoch;
      for (final (key, expires) in [('live', future), ('expired', 0)]) {
        db.execute(
          'INSERT INTO cache (key, dir, name, expires) VALUES (?, ?, ?, ?)',
          [key, '9', 'shared', expires],
        );
      }
      final first = f.manager.readCache('live');
      final expired = f.manager.readCache('expired');
      final refresh = f.manager.writeCache('live', [4, 5]);
      final latest = f.manager.readCache('live');
      expect(await first, [7, 8, 9]);
      expect(await expired, isNull);
      await refresh;
      expect(await latest, [4, 5]);
    },
  );

  test('construction does not scan and start shares one scan', () async {
    var scans = 0;
    final gate = Completer<CacheScanResult>();
    final f = fixture(
      scanner: (_, _) {
        scans++;
        return gate.future;
      },
    );
    expect(scans, 0);
    final first = f.manager.start();
    expect(identical(first, f.manager.start()), isTrue);
    await pumpEventQueue();
    expect(scans, 1);
    gate.complete(const CacheScanResult(0, []));
    await first;
  });

  test('scan failure keeps later writes usable', () async {
    final f = fixture(scanner: (_, _) async => throw StateError('scan failed'));
    await f.manager.start();
    await f.manager.writeCache('key', [1, 2, 3]);
    expect(f.manager.currentSize, 3);
    expect(await (await f.manager.findCache('key'))!.readAsBytes(), [1, 2, 3]);
  });

  test(
    'queued clear follows scan and write without restoring stale size',
    () async {
      final gate = Completer<CacheScanResult>();
      final f = fixture(scanner: (_, _) => gate.future);
      final scanning = f.manager.start();
      final bytes = [1, 2, 3];
      final write = f.manager.writeCache('key', bytes);
      bytes[0] = 9;
      final clear = f.manager.clear();
      gate.complete(const CacheScanResult(0, []));
      await Future.wait([scanning, write, clear]);
      expect(f.manager.currentSize, 0);
      expect(await f.manager.findCache('key'), isNull);
    },
  );

  test('dispose drains accepted writes and rejects new work', () async {
    final gate = Completer<CacheScanResult>();
    final f = fixture(scanner: (_, _) => gate.future);
    final scanning = f.manager.start();
    final write = f.manager.writeCache('key', [1, 2]);
    final closing = f.manager.dispose();
    expect(identical(closing, f.manager.dispose()), isTrue);
    await expectLater(f.manager.writeCache('late', [3]), throwsStateError);
    gate.complete(const CacheScanResult(0, []));
    await Future.wait([scanning, write, closing]);
    final reopened = CacheManager.open(
      dataPath: f.root.path,
      cacheRoot: f.root.path,
    );
    try {
      await reopened.start();
      expect(await (await reopened.findCache('key'))!.readAsBytes(), [1, 2]);
      expect(reopened.currentSize, 2);
    } finally {
      await reopened.dispose();
    }
  });

  test('failed file write does not poison queued operations', () async {
    final f = fixture();
    final cache = Directory('${f.root.path}/cache');
    await cache.delete();
    final obstruction = File(cache.path)..writeAsStringSync('blocked');
    await expectLater(
      f.manager.writeCache('key', [1]),
      throwsA(isA<FileSystemException>()),
    );
    await obstruction.delete();
    await cache.create();
    await f.manager.writeCache('key', [1]);
    expect(await (await f.manager.findCache('key'))!.readAsBytes(), [1]);
  });

  test(
    'real scan removes unmanaged files and preserves tracked data',
    () async {
      final f = fixture();
      await f.manager.writeCache('key', [1, 2, 3]);
      final unmanaged = File('${f.root.path}/cache/orphan')
        ..writeAsStringSync('unused');
      await f.manager.start();
      expect(await unmanaged.exists(), isFalse);
      expect(f.manager.currentSize, 3);
      expect(await (await f.manager.findCache('key'))!.readAsBytes(), [
        1,
        2,
        3,
      ]);
    },
  );

  test(
    'initial scan indexes a legacy cache before the first queued read',
    () async {
      final f = fixture();
      final folder = Directory('${f.root.path}/cache/7')..createSync();
      final cached = File('${folder.path}/cover')..writeAsBytesSync([1, 2, 3]);
      final expired = File('${folder.path}/old')..writeAsBytesSync([4, 5]);
      final unmanaged = File('${folder.path}/orphan')..writeAsBytesSync([6]);
      final db = sqlite3.open('${f.root.path}/cache.db');
      addTearDown(db.dispose);
      final future = DateTime.now()
          .add(const Duration(days: 1))
          .millisecondsSinceEpoch;
      for (final (key, name, expires) in [
        ('cover', 'cover', future),
        ('legacy-alias', 'cover', future),
        ('expired', 'old', 0),
        ('missing', 'missing', future),
      ]) {
        db.execute(
          'INSERT INTO cache (key, dir, name, expires) VALUES (?, ?, ?, ?)',
          [key, '7', name, expires],
        );
      }
      expect(db.select("PRAGMA index_info('cache_dir_name')"), isEmpty);

      final scan = f.manager.start();
      final firstRead = f.manager.readCache('cover');
      expect(await firstRead, [1, 2, 3]);
      await scan;
      expect(await cached.exists(), isTrue);
      expect(await expired.exists(), isFalse);
      expect(await unmanaged.exists(), isFalse);
      expect(f.manager.currentSize, 3);
      expect(
        db
            .select('SELECT key FROM cache ORDER BY key')
            .map((row) => row['key']),
        ['cover', 'legacy-alias', 'missing'],
      );

      final plan = db.select(
        'EXPLAIN QUERY PLAN SELECT 1 FROM cache WHERE dir = ? AND name = ? LIMIT 1',
        ['7', 'cover'],
      );
      expect(
        plan.single['detail'],
        contains('USING COVERING INDEX cache_dir_name'),
      );
      expect(
        db
            .select("PRAGMA index_info('cache_dir_name')")
            .map((row) => row['name']),
        ['dir', 'name'],
      );

      await f.manager.dispose();
      final reopened = CacheManager.open(
        dataPath: f.root.path,
        cacheRoot: f.root.path,
      );
      addTearDown(reopened.dispose);
      await reopened.start();
      expect(reopened.currentSize, 3);
      expect(await reopened.readCache('legacy-alias'), [1, 2, 3]);
    },
  );

  test(
    'eviction preserves expiry and insertion order across batches',
    () async {
      final f = fixture();
      final db = sqlite3.open('${f.root.path}/cache.db');
      addTearDown(db.dispose);
      final expiry = DateTime.now()
          .add(const Duration(days: 1))
          .millisecondsSinceEpoch;
      final cache = Directory('${f.root.path}/cache/7')..createSync();
      final bytes = Uint8List(16 * 1024);
      // Evict 75 files (10 + 64 + 1) and stop inside the last batch.
      // Keys deliberately sort in the opposite order to equally old rows.
      for (var index = 78; index >= 0; index--) {
        final key = 'image-$index';
        File('${cache.path}/$key').writeAsBytesSync(bytes);
        db.execute(
          'INSERT INTO cache (key, dir, name, expires) VALUES (?, ?, ?, ?)',
          [key, '7', key, expiry + (index == 78 ? 1 : 0)],
        );
      }
      await f.manager.start();
      f.manager.setLimitSize(1);
      await f.manager.writeCache('visible', Uint8List(960 * 1024));

      expect(f.manager.currentSize, 1024 * 1024);
      expect(
        db
            .select('SELECT key FROM cache ORDER BY rowid')
            .map((row) => row['key']),
        ['image-78', 'image-2', 'image-1', 'image-0', 'visible'],
      );
      expect(
        (await cache.list().map((file) => file.uri.pathSegments.last).toList())
          ..sort(),
        ['image-0', 'image-1', 'image-2', 'image-78'],
      );
    },
  );

  test('eviction counts each file once even with legacy aliases', () async {
    final f = fixture();
    final db = sqlite3.open('${f.root.path}/cache.db');
    addTearDown(db.dispose);
    final folder = Directory('${f.root.path}/cache/7')..createSync();
    final expiry = DateTime.now()
        .add(const Duration(days: 1))
        .millisecondsSinceEpoch;
    for (final name in ['old', 'next', 'keep']) {
      File('${folder.path}/$name').writeAsBytesSync(Uint8List(256 * 1024));
    }
    for (final key in ['missing', 'old', 'alias', 'next', 'keep']) {
      db.execute(
        'INSERT INTO cache (key, dir, name, expires) VALUES (?, ?, ?, ?)',
        [key, '7', key == 'alias' ? 'old' : key, expiry],
      );
    }
    await f.manager.start();
    f.manager.setLimitSize(1);
    await f.manager.writeCache('visible', Uint8List(768 * 1024));
    expect(f.manager.currentSize, 1024 * 1024);
    expect(
      db.select('SELECT key FROM cache ORDER BY rowid').map((r) => r['key']),
      ['keep', 'visible'],
    );
    expect(await File('${folder.path}/keep').exists(), isTrue);
  });

  test('failed eviction persists prior removals and can be retried', () async {
    final f = fixture();
    final bytes = Uint8List(16 * 1024);
    for (final key in [
      for (var i = 0; i < 11; i++) 'before-$i',
      'blocked',
      'last',
    ]) {
      await f.manager.writeCache(key, bytes);
    }
    final db = sqlite3.open('${f.root.path}/cache.db');
    addTearDown(db.dispose);
    final blocked = db
        .select("SELECT dir, name FROM cache WHERE key = 'blocked'")
        .single;
    final path = '${f.root.path}/cache/${blocked['dir']}/${blocked['name']}';
    f.manager.setLimitSize(0);
    await IOOverrides.runWithIOOverrides(
      () => expectLater(
        f.manager.checkCache(),
        throwsA(isA<FileSystemException>()),
      ),
      _FailDelete(path),
    );
    expect(f.manager.currentSize, 2 * bytes.length);
    expect(
      db
          .select('SELECT key FROM cache ORDER BY rowid')
          .map((row) => row['key']),
      ['blocked', 'last'],
    );
    expect(await File(path).exists(), isTrue);
    await f.manager.checkCache();
    expect(f.manager.currentSize, 0);
    expect(db.select('SELECT key FROM cache'), isEmpty);
  });

  test(
    'queued reads preserve initial eviction and same-key replacement',
    () async {
      final f = fixture();
      await f.manager.writeCache(
        'oldest',
        Uint8List(128 * 1024),
        const Duration(days: 1).inMilliseconds,
      );
      await f.manager.writeCache('retained', Uint8List(1024 * 1024));
      f.manager.setLimitSize(1);

      final scan = f.manager.start();
      final evicted = f.manager.readCache('oldest');
      final replace = f.manager.writeCache('retained', [1, 2, 3]);
      final latest = f.manager.readCache('retained');
      await scan;
      expect(await evicted, isNull);
      await replace;
      expect(await latest, [1, 2, 3]);
      expect(f.manager.currentSize, 3);
    },
  );

  test(
    'startup rechecks claims made after the scan before clearing an orphan',
    () async {
      final scanned = Completer<void>();
      final resume = Completer<void>();
      final f = fixture(
        scanner: (path, dir) async {
          final result = await scanCacheDirectory(path, dir);
          scanned.complete();
          await resume.future;
          return result;
        },
      );
      final file = File('${f.root.path}/cache/7/recovered')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      final scanning = f.manager.start();
      await scanned.future;
      final external = sqlite3.open('${f.root.path}/cache.db');
      try {
        external.execute(
          'INSERT INTO cache (key, dir, name, expires) VALUES (?, ?, ?, ?)',
          [
            'key',
            '7',
            'recovered',
            DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
          ],
        );
      } finally {
        external.dispose();
        resume.complete();
      }
      await scanning;
      expect(await f.manager.readCache('key'), [1, 2, 3]);
      expect(await file.exists(), isTrue);
    },
  );

  test('owned cache paths and size limits are independent', () async {
    final first = fixture();
    final second = fixture();
    await first.manager.writeCache('same', [1]);
    await second.manager.writeCache('same', [2, 3]);
    first.manager.setLimitSize(0);
    await first.manager.checkCache();
    expect(await first.manager.findCache('same'), isNull);
    expect(first.manager.currentSize, 0);
    expect(await (await second.manager.findCache('same'))!.readAsBytes(), [
      2,
      3,
    ]);
  });
}

final class _FailDelete extends IOOverrides {
  _FailDelete(this.path);

  final String path;

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path == this.path ? _UndeletableFile(file) : file;
  }
}

class _UndeletableFile implements File {
  _UndeletableFile(this.file);

  final File file;

  @override
  Future<FileStat> stat() => file.stat();

  @override
  Future<bool> exists() => file.exists();

  @override
  Future<int> length() => file.length();

  @override
  Future<File> delete({bool recursive = false}) async =>
      throw FileSystemException('Injected cache deletion failure', file.path);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
