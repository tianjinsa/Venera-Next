import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/comic_source/models.dart' show ComicID;
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/history/history_repository.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/comic_type.dart';

History _history(String id) {
  return History.fromMap({
    'type': ComicType.local.value,
    'time': DateTime(2026, 1, 1).millisecondsSinceEpoch,
    'title': 'Title $id',
    'subtitle': 'Author',
    'cover': 'cover.jpg',
    'ep': 1,
    'page': 2,
    'id': id,
    'readEpisode': ['1'],
    'max_page': 10,
  });
}

void main() {
  late Directory directory;
  late HistoryManager manager;
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('reader-history-');
    App.dataPath = directory.path;
    App.cachePath = directory.path;
    manager = HistoryManager.create();
    await manager.init();
  });
  tearDown(() async {
    await manager.waitForAsyncWrites();
    manager.close();
    manager.dispose();
    directory.deleteSync(recursive: true);
  });

  test(
    'reader reopens at pending progress while SQLite cannot write',
    () async {
      final item = _history('pending');
      await manager.addHistory(item);
      final reader = manager.openReaderHistory(item);
      final lock = sqlite3.open('${directory.path}/history.db');
      lock.execute('BEGIN IMMEDIATE');
      late Future<void> save;
      try {
        item.page = 7;
        save = reader.writeProgress();
        expect(manager.find(item.id, item.type)?.page, 7);
        expect(HistoryRepository(lock).find(item.id, item.type.value)?.page, 2);
      } finally {
        lock.execute('ROLLBACK');
        lock.dispose();
      }
      await save;
      expect(manager.find(item.id, item.type)?.page, 7);
      reader.release();
    },
  );

  test('completion uses pending progress in both directions', () async {
    final first = _history('newly-complete');
    final second = _history('no-longer-complete')..page = 10;
    await manager.addHistory(first);
    await manager.addHistory(second);
    final firstKey = (first.id, first.type.value);
    final secondKey = (second.id, second.type.value);
    final firstReader = manager.openReaderHistory(first);
    final secondReader = manager.openReaderHistory(second);
    final lock = sqlite3.open('${directory.path}/history.db');
    lock.execute('BEGIN IMMEDIATE');
    late Future<void> firstSave, secondSave;
    try {
      first.page = 10;
      second.page = 4;
      firstSave = firstReader.writeProgress();
      secondSave = secondReader.writeProgress();
      expect(manager.completedIdentities([firstKey, secondKey]), {firstKey});
      expect(
        HistoryRepository(lock).completedIdentities([firstKey, secondKey]),
        {secondKey},
      );
    } finally {
      lock.execute('ROLLBACK');
      lock.dispose();
    }
    await Future.wait([firstSave, secondSave]);
    expect(manager.completedIdentities([firstKey, secondKey]), {firstKey});
    firstReader.release();
    secondReader.release();
  });

  test(
    'older reader retries cannot replace progress, undo or deletion',
    () async {
      final firstItem = _history('retry');
      final first = manager.openReaderHistory(firstItem);
      await first.writeProgress();
      final laterItem = firstItem.copy()..page = 8;
      final later = manager.openReaderHistory(laterItem);
      await later.writeProgress();
      await first.writeProgress();
      expect(manager.find(firstItem.id, firstItem.type)?.page, 8);

      final ignoredUndo = firstItem.copy()..page = 5;
      await manager.restoreHistory(ignoredUndo);
      laterItem.page = 9;
      await later.writeProgress();
      expect(manager.find(firstItem.id, firstItem.type)?.page, 9);

      await manager.remove(firstItem.id, firstItem.type);
      final olderThanUndo = manager.openReaderHistory(laterItem.copy());
      await manager.restoreHistory(ignoredUndo);
      await olderThanUndo.writeProgress();
      expect(manager.find(firstItem.id, firstItem.type)?.page, 5);

      final reopened = manager.openReaderHistory(laterItem.copy());
      await manager.batchDeleteHistories([
        ComicID(firstItem.type, firstItem.id),
      ]);
      await reopened.writeProgress();
      await reopened.addDuration(const Duration(seconds: 1));
      expect(manager.find(firstItem.id, firstItem.type), isNull);
    },
  );
}
