import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/sync/app_data_archive.dart';
import 'package:venera_next/features/sync/data_sync_archive_hash.dart';

import '../../support/zip_fixture.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('app-data-archive-'));
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'upload bytes and streaming readback agree across chunk boundaries',
    () async {
      final file = File('${root.path}/binary.venera');
      final data = Uint8List(1024 * 1024 + 19);
      for (var i = 0; i < data.length; i++) {
        data[i] = i % 251;
      }
      file.writeAsBytesSync(data);
      final request = await DataSyncArchiveHash.prepare(file.path);
      expect(request.hash, sha256.convert(data).toString());
      expect(await DataSyncArchiveHash.read(file.path), request.hash);
      // A retry must still have the exact body which was verified.
      file.writeAsBytesSync([0, 1]);
      expect(request.bytes.length, data.length);
      expect(sha256.convert(request.bytes).toString(), request.hash);
      expect(await DataSyncArchiveHash.read(file.path), isNot(request.hash));
      file.deleteSync();
      await expectLater(
        DataSyncArchiveHash.read(file.path),
        throwsA(isA<FileSystemException>()),
      );
      await expectLater(
        DataSyncArchiveHash.prepare(file.path),
        throwsA(isA<FileSystemException>()),
      );
    },
  );

  test(
    'archive service round trips explicit paths without app globals',
    () async {
      final source = Directory('${root.path}/source')..createSync();
      final cache = Directory('${root.path}/cache')..createSync();
      final output = '${root.path}/backup.venera';
      for (final name in ['history.db', 'local_favorite.db', 'cookie.db']) {
        final db = sqlite3.open('${source.path}/$name');
        try {
          db.execute('CREATE TABLE content (value TEXT);');
          db.execute('INSERT INTO content VALUES (?);', [name]);
        } finally {
          db.dispose();
        }
      }
      Directory('${source.path}/comic_source').createSync();
      File(
        '${source.path}/comic_source/source.js',
      ).writeAsStringSync('// source');
      File('${source.path}/implicitData.json').writeAsStringSync(
        '{"discoveryPageSwitching":{"version":1,"explore":"tabs"}}',
      );
      await AppDataArchive.create(
        dataPath: source.path,
        cachePath: cache.path,
        destinationPath: output,
        settingsJson: '{"settings":{"language":"en-US"}}',
      );
      expect(cache.listSync(), isEmpty);
      final extracted = '${root.path}/extracted';
      await AppDataArchive.extract(output, extracted);
      expect(File('$extracted/implicitData.json').existsSync(), isFalse);
      expect(jsonDecode(File('$extracted/appdata.json').readAsStringSync()), {
        'settings': {'language': 'en-US'},
      });
      expect(
        File('$extracted/comic_source/source.js').readAsStringSync(),
        '// source',
      );
      final db = sqlite3.open('$extracted/history.db');
      try {
        expect(
          db.select('SELECT value FROM content;').single['value'],
          'history.db',
        );
      } finally {
        db.dispose();
      }
    },
  );

  test('creation does not overwrite an existing archive', () async {
    final target = File('${root.path}/existing.venera')
      ..writeAsStringSync('keep');
    await expectLater(
      AppDataArchive.create(
        dataPath: root.path,
        cachePath: root.path,
        destinationPath: target.path,
        settingsJson: '{}',
      ),
      throwsStateError,
    );
    expect(target.readAsStringSync(), 'keep');
    expect(root.listSync(), hasLength(1));
  });

  test('all paths are validated before extraction writes any file', () async {
    final input = File('${root.path}/invalid.picadata');
    final archive = Archive()
      ..addFile(ArchiveFile.string('appdata.json', '{}'))
      ..addFile(ArchiveFile.string('../escape', 'invalid'));
    input.writeAsBytesSync(ZipEncoder().encode(archive));
    await expectLater(
      AppDataArchive.extract(input.path, '${root.path}/extracted'),
      throwsFormatException,
    );
    expect(File('${root.path}/extracted/appdata.json').existsSync(), isFalse);
    expect(File('${root.path}/escape').existsSync(), isFalse);
    input.renameSync('${input.path}.released');
  });

  for (final damage in ZipFixtureDamage.values) {
    test('rejects $damage instead of accepting partial archive data', () async {
      final input = File('${root.path}/damaged.venera')
        ..writeAsBytesSync(
          zipFixture([
            ZipFixtureEntry(utf8.encode('appdata.json'), utf8.encode('{}')),
            ZipFixtureEntry(
              utf8.encode('local_favorite.db'),
              List.filled(4096, 42),
            ),
          ], damage: damage),
        );
      await expectLater(
        AppDataArchive.extract(input.path, '${root.path}/extracted'),
        throwsFormatException,
      );
      input.renameSync('${input.path}.released');
    });
  }

  for (final compress in [false, true]) {
    test(
      'checks the CRC of stored and deflated members; compress=$compress',
      () async {
        final input = File('${root.path}/checksum.picadata')
          ..writeAsBytesSync(
            zipFixture([
              ZipFixtureEntry(
                utf8.encode('data.json'),
                utf8.encode('{}'),
                compress: compress,
              ),
            ], damage: ZipFixtureDamage.checksum),
          );
        await expectLater(
          AppDataArchive.extract(input.path, '${root.path}/extracted'),
          throwsA(isA<ArchiveChecksumException>()),
        );
      },
    );
  }
}
