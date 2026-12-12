import 'history_paging.dart';
import 'history_cache.dart';
import 'history_repository.dart';
import 'history_model.dart';
import 'history_retention_change.dart';
import 'package:venera_next/foundation/reading_statistic.dart';
import 'package:venera_next/foundation/batched_notifications.dart';
import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/features/favorites/favorites_manager.dart';
import 'image_favorites_repository.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/sqlite_connection.dart';
import 'package:venera_next/foundation/sqlite_transaction.dart';
import 'package:venera_next/foundation/persistence_failure.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/throttled_task_runner.dart';

typedef HistoryMetadataUpdater =
    Future<bool> Function({String? title, String? subtitle, String? cover});

/// Persists one increment on its owned connection. Failures carry an explicit
/// commit state; an unclassified failure is treated as an unknown outcome.
typedef HistoryDurationStorageWriter =
    Future<void> Function(
      String databasePath,
      History snapshot,
      int durationMs,
    );

/// Owns progress for one reader and its original history connection.
class ReaderHistory {
  ReaderHistory._(this._manager, this._item, this._order)
    : _key = (_item.id, _item.type.value),
      _generation = _manager.connectionGeneration;

  final HistoryManager _manager;
  final History _item;
  final int _order;
  final (String, int) _key;
  final int _generation;
  bool _retired = false;
  bool _superseded = false;

  bool get _isCurrent =>
      !_retired && _generation == _manager.connectionGeneration;

  Future<void> writeProgress() => _manager._writeReaderProgress(this);

  Future<void> addDuration(Duration duration) =>
      _manager.addReadDuration(_item, duration, shouldWrite: () => _isCurrent);

  void release() {
    _retired = true;
    _manager._readers.remove(this);
    if (identical(_manager._readerProgress[_key]?.reader, this)) {
      _manager._readerProgress.remove(_key);
    }
  }
}

class HistoryManager with ChangeNotifier, BatchedNotifications {
  static HistoryManager? _cache;

  static HistoryManager? get cache => _cache;

  HistoryManager.create({
    HistoryDurationStorageWriter? writeDuration,
    AppDataOperations? operations,
  }) : _writeDuration = writeDuration ?? _addReadDurationAsync,
       _operations = operations ?? AppDataOperations.instance;

  final HistoryDurationStorageWriter _writeDuration;
  final AppDataOperations _operations;

  @override
  void notifyListeners() => _operations.publish(super.notifyListeners);

  @override
  void publishBatchedNotification() =>
      _operations.publish(super.publishBatchedNotification);

  /// Image favorites share this database lifetime and ordered access queue.
  /// The callback may own a background reader, and must await its actual close.
  Future<T> accessImageFavorites<T>(
    FutureOr<T> Function(ImageFavoritesRepository repository, String path)
    action,
  ) => _enqueueAsyncWrite(() {
    if (!isInitialized) throw StateError('History database is closed');
    final path = _dbPath;
    final generation = _generation;
    return () async {
      if (!isInitialized || generation != _generation) {
        throw StateError('Image favorites belong to a closed connection');
      }
      return action(ImageFavoritesRepository(_db), path);
    };
  });

  /// Notifications from either table must not lend data access to listeners.
  void publishChange(void Function() notify) => _operations.publish(notify);

  factory HistoryManager() => _cache ??= HistoryManager.create();

  Database? _database;
  Database get _db =>
      _database ?? (throw StateError('History database is closed'));

  Database get imageFavoritesDatabase => _db;

  late String _dbPath;

  HistoryRepository get _repository => HistoryRepository(_db);

  int get length => _repository.count();

  late final _historyCache = HistoryCache(
    identities: ({String? id}) => _repository.identities(id: id),
    load: (id, type) => _repository.find(id, type),
  );

  bool isInitialized = false;
  int _generation = 0;
  int get connectionGeneration => _generation;

  _HistoryInitialization? _initialization;

  Future<void> init() {
    if (_initialization == null && isInitialized) return Future.value();
    final attempt = _initialization ??= _HistoryInitialization(++_generation);
    // Every caller offers its own admission, while sharing one initialization.
    // An exclusive importer can start a pending attempt itself instead of
    // awaiting the external caller queued behind that same importer.
    _operations
        .access(() => attempt.work ??= _initialize(attempt.generation))
        .then(
          (_) {
            if (identical(_initialization, attempt)) {
              _initialization = null;
            }
            if (!attempt.result.isCompleted) attempt.result.complete();
          },
          onError: (Object error, StackTrace stack) {
            if (identical(_initialization, attempt)) {
              _initialization = null;
            }
            if (!attempt.result.isCompleted) {
              attempt.result.completeError(error, stack);
            }
          },
        );
    return attempt.result.future;
  }

  void _checkInitialization(int generation) {
    if (generation != _generation || _database == null) {
      throw StateError('History initialization was closed');
    }
  }

  Future<void> _initialize(int generation) async {
    Database? database;
    try {
      if (generation != _generation) {
        throw StateError('History initialization was closed before admission');
      }
      _dbPath = "${App.dataPath}/history.db";
      database = openSqliteDatabase(_dbPath, writeAheadLog: true);
      _database = database;
      HistoryRepository(database).initialize();
      ImageFavoritesRepository(database).initialize();
      // Retention uses the ordered mutation queue. Even when disabled, drain
      // previously accepted writes before declaring this connection ready.
      await clearExpiredHistory(
        GlobalPreferenceStore(
          appdata.settings,
        ).read(AppPreferences.historyRetentionDays),
      );
      _checkInitialization(generation);
      if (hasPendingWrites) await waitForAsyncWrites();
      _checkInitialization(generation);
      isInitialized = true;
      _closingPageReads = false;
      notifyListeners();
      _checkInitialization(generation);
    } catch (_) {
      // Closing an old attempt must never dispose a replacement connection.
      if (identical(_database, database) && generation == _generation) {
        isInitialized = false;
        _historyCache.clear();
        _database = null;
        database?.dispose();
      }
      rethrow;
    }
  }

  static Future<bool> _addHistoryAsync(
    String dbPath,
    History newItem,
    bool replaceMetadata, {
    bool restoreSnapshot = false,
  }) {
    return Isolate.run(() {
      var db = openSqliteDatabase(dbPath, writeAheadLog: true);
      try {
        final repository = HistoryRepository(db);
        if (restoreSnapshot) {
          repository.restoreHistory(newItem);
          return db.updatedRows != 0;
        } else if (replaceMetadata) {
          repository.importHistory(newItem);
        } else {
          repository.writeProgress(newItem);
        }
        return true;
      } finally {
        db.dispose();
      }
    });
  }

  static Future<void> _addReadDurationAsync(
    String dbPath,
    History item,
    int durationMs,
  ) async {
    try {
      await Isolate.run(() {
        Database? db;
        PersistenceFailure? failure;
        var committed = false;
        try {
          db = openSqliteDatabase(dbPath, writeAheadLog: true);
          // This repository call owns a complete transaction on this fresh
          // connection. A rollback failure leaves its commit state uncertain.
          HistoryRepository(db).addReadDuration(item, durationMs);
          committed = true;
        } catch (error, stack) {
          failure = PersistenceFailure(
            commitState: error is SqliteTransactionRollbackError
                ? PersistenceCommitState.unknown
                : PersistenceCommitState.notCommitted,
            cause: error,
            stackTrace: stack,
          );
        } finally {
          try {
            db?.dispose();
          } catch (error, stack) {
            final original = failure;
            failure = PersistenceFailure(
              commitState:
                  original?.commitState ??
                  (committed
                      ? PersistenceCommitState.committed
                      : PersistenceCommitState.notCommitted),
              cause: original?.cause ?? error,
              stackTrace: original?.stackTrace ?? stack,
              cleanupFailures: original == null
                  ? const []
                  : [
                      ...original.cleanupFailures,
                      (error: error, stackTrace: stack),
                    ],
            );
          }
        }
        if (failure != null) {
          Error.throwWithStackTrace(failure, failure.stackTrace);
        }
      });
    } on PersistenceFailure {
      rethrow;
    } catch (error, stack) {
      // Losing the worker/result channel does not prove that SQL rolled back.
      throw PersistenceFailure(
        commitState: PersistenceCommitState.unknown,
        cause: error,
        stackTrace: stack,
      );
    }
  }

  Future<void> _asyncHistoryQueue = Future.value();
  int _pendingWrites = 0;

  bool get hasPendingWrites => _pendingWrites != 0;

  /// Submit a detached progress snapshot to the ordered mutation queue.
  Future<void> addHistory(History newItem, {bool Function()? shouldWrite}) =>
      _writeHistory(newItem, replaceMetadata: false, shouldWrite: shouldWrite);

  int _readerSequence = 0;
  final _readers = <ReaderHistory>{};
  final _readerProgress =
      <(String, int), ({ReaderHistory reader, History snapshot})>{};

  ReaderHistory openReaderHistory(History item) {
    final reader = ReaderHistory._(this, item, ++_readerSequence);
    _readers.add(reader);
    return reader;
  }

  Future<void> _writeReaderProgress(ReaderHistory reader) async {
    if (!reader._isCurrent || reader._superseded) return;
    final key = reader._key;
    for (final older in _readers) {
      if (older._key == key && older._order < reader._order) {
        older._superseded = true;
      }
    }
    final snapshot = reader._item.copy();
    _readerProgress[key] = (reader: reader, snapshot: snapshot);
    bool isLatest() =>
        reader._isCurrent &&
        identical(_readerProgress[key]?.snapshot, snapshot);
    await addHistory(snapshot, shouldWrite: isLatest);
    if (isLatest()) _readerProgress.remove(key);
  }

  void _retireReaders(bool Function(ReaderHistory) matches) {
    for (final reader in _readers.where(matches).toList()) {
      reader.release();
    }
  }

  Future<void> importHistory(History newItem) =>
      _writeHistory(newItem, replaceMetadata: true);

  Future<void> restoreHistory(History snapshot) =>
      _writeHistory(snapshot, replaceMetadata: true, restoreSnapshot: true);

  /// Serialize a synchronous external commit with accepted history writes.
  /// The writer must finish its transaction before returning. Cache publication
  /// and completion callbacks run without yielding to later queued mutations.
  Future<void> importStorage(
    void Function(String databasePath) write, {
    required void Function() onCommitted,
    bool useRollbackJournal = false,
    Iterable<(String, int)> deletedHistory = const [],
  }) {
    final deleted = deletedHistory.toSet();
    Future<void> commit() => _enqueueAsyncWrite(() {
      if (!isInitialized) {
        throw StateError('History database is closed');
      }
      final generation = _generation;
      final path = _dbPath;
      return () async {
        if (!isInitialized || generation != _generation) {
          throw StateError('History import belongs to a closed connection');
        }
        if (useRollbackJournal) {
          _importWithRollbackJournal(() => write(path));
        } else {
          write(path);
        }
        if (deleted.isNotEmpty) {
          _retireReaders((reader) => deleted.contains(reader._key));
        }
        _historyCache.refresh(invalidateRecords: true);
        _operations.publish(onCommitted);
        notifyListeners();
      };
    });
    // Acquire exclusive admission before the local queue. Attached-database
    // atomic commits need a rollback journal and no live paging connections.
    return useRollbackJournal ? _operations.run(commit) : commit();
  }

  void _importWithRollbackJournal(void Function() write) {
    ({Object error, StackTrace stackTrace})? failure;
    var committed = false;
    try {
      final mode = _db
          .select('PRAGMA journal_mode = DELETE;')
          .first
          .values
          .single;
      if (mode != 'delete') {
        throw StateError('Cannot enable rollback journal for history import');
      }
      write();
      committed = true;
    } catch (error, stackTrace) {
      failure = (error: error, stackTrace: stackTrace);
    }
    try {
      final mode = _db.select('PRAGMA journal_mode = WAL;').first.values.single;
      if (mode != 'wal') throw StateError('Cannot restore history WAL');
    } catch (error, stackTrace) {
      throw PersistenceFailure(
        commitState: committed
            ? PersistenceCommitState.committed
            : PersistenceCommitState.unknown,
        cause: failure?.error ?? error,
        stackTrace: failure?.stackTrace ?? stackTrace,
        cleanupFailures: failure == null
            ? const []
            : [(error: error, stackTrace: stackTrace)],
      );
    }
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  Future<void> _writeHistory(
    History newItem, {
    required bool replaceMetadata,
    bool restoreSnapshot = false,
    bool Function()? shouldWrite,
  }) {
    final snapshot = newItem.copy();
    return _enqueueAsyncWrite(() {
      if (shouldWrite?.call() == false) return () async {};
      if (_database == null) throw StateError('History database is closed');
      final path = _dbPath;
      final generation = _generation;
      return () async {
        if (shouldWrite?.call() == false) return;
        final applied = await _addHistoryAsync(
          path,
          snapshot,
          replaceMetadata,
          restoreSnapshot: restoreSnapshot,
        );
        if (isInitialized && generation == _generation) {
          if (restoreSnapshot && applied) {
            final key = (snapshot.id, snapshot.type.value);
            _retireReaders((reader) => reader._key == key);
          }
          _cachePersistedHistory(snapshot.id, snapshot.type.value);
          notifyListeners();
        }
      };
    });
  }

  Future<T> _enqueueAsyncWrite<T>(Future<T> Function() Function() prepare) {
    _pendingWrites++;
    // Acquire before appending to the local queue. An import already holding
    // exclusive access must not wait for writes queued behind that import.
    return _operations
        .access(() {
          // Capture connection ownership at global admission, before waiting
          // for older local writes. Direct close/reopen cannot retarget work
          // already accepted; a replacement queued earlier is allowed to finish.
          final write = prepare();
          final next = _asyncHistoryQueue.then((_) => write());
          _asyncHistoryQueue = next.then<void>(
            (_) {},
            onError: (Object error, StackTrace stackTrace) {
              try {
                Log.error("History", error, stackTrace);
              } catch (_) {
                // The caller still receives the original error through next.
              }
            },
          );
          return next;
        })
        .whenComplete(() => _pendingWrites--);
  }

  void _cachePersistedHistory(String id, int type) {
    final stored = _repository.find(id, type);
    if (stored == null) {
      updateCache();
    } else {
      _cacheHistory(stored);
    }
  }

  /// Atomically adds foreground reading time without replacing progress data.
  Future<void> addReadDuration(
    History item,
    Duration duration, {
    bool Function()? shouldWrite,
  }) {
    final durationMs = duration.inMilliseconds;
    if (durationMs <= 0) return Future.value();
    final snapshot = item.copy();
    return _enqueueAsyncWrite(() {
      if (shouldWrite?.call() == false) return () async {};
      if (!isInitialized) {
        throw PersistenceFailure(
          commitState: PersistenceCommitState.notCommitted,
          cause: StateError('History database is closed'),
          stackTrace: StackTrace.current,
        );
      }
      final path = _dbPath;
      final generation = _generation;
      return () async {
        if (shouldWrite?.call() == false) return;
        PersistenceFailure? committedFailure;
        try {
          await _writeDuration(path, snapshot, durationMs);
        } on PersistenceFailure catch (error) {
          if (error.commitState != PersistenceCommitState.committed) rethrow;
          committedFailure = error;
        } catch (error, stack) {
          throw PersistenceFailure(
            commitState: PersistenceCommitState.unknown,
            cause: error,
            stackTrace: stack,
          );
        }
        try {
          if (item.id == snapshot.id && item.type == snapshot.type) {
            item.readDurationMs += durationMs;
          }
          if (isInitialized && generation == _generation) {
            _cachePersistedHistory(snapshot.id, snapshot.type.value);
            notifyListeners();
          }
        } catch (error, stack) {
          final original = committedFailure;
          throw PersistenceFailure(
            commitState: PersistenceCommitState.committed,
            cause: original?.cause ?? error,
            stackTrace: original?.stackTrace ?? stack,
            cleanupFailures: original == null
                ? const []
                : [
                    ...original.cleanupFailures,
                    (error: error, stackTrace: stack),
                  ],
          );
        }
        if (committedFailure != null) {
          Error.throwWithStackTrace(
            committedFailure,
            committedFailure.stackTrace,
          );
        }
      };
    });
  }

  Future<void> waitForAsyncWrites() => _operations.access(_waitForLocalWrites);

  Future<void> _waitForLocalWrites() async {
    do {
      final accepted = _asyncHistoryQueue;
      await accepted;
      if (identical(accepted, _asyncHistoryQueue)) return;
    } while (true);
  }

  /// Capture this before starting a metadata request. Late responses cannot
  /// target a reopened database or follow mutation of the caller's identity.
  HistoryMetadataUpdater metadataUpdaterFor(
    History item, {
    String? expectedCover,
    void Function()? checkActive,
  }) {
    final id = item.id;
    final type = item.type.value;
    final generation = _generation;
    final path = isInitialized ? _dbPath : null;
    return ({String? title, String? subtitle, String? cover}) {
      checkActive?.call();
      if (path == null || !isInitialized || generation != _generation) {
        return Future.value(false);
      }
      return _enqueueAsyncWrite(
        () => () async {
          checkActive?.call();
          if (!isInitialized || generation != _generation) return false;
          final changed = await _updateMetadataAsync(
            path,
            id,
            type,
            title: title,
            subtitle: subtitle,
            cover: cover,
            expectedCover: expectedCover,
          );
          if (changed && isInitialized && generation == _generation) {
            _cachePersistedHistory(id, type);
            notifyListeners();
          }
          return changed;
        },
      );
    };
  }

  static Future<bool> _updateMetadataAsync(
    String path,
    String id,
    int type, {
    String? title,
    String? subtitle,
    String? cover,
    String? expectedCover,
  }) => Isolate.run(() {
    final db = openSqliteDatabase(path, writeAheadLog: true);
    try {
      return HistoryRepository(db).updateMetadata(
        id,
        type,
        title: title,
        subtitle: subtitle,
        cover: cover,
        expectedCover: expectedCover,
      );
    } finally {
      db.dispose();
    }
  });

  void _cacheHistory(History item) => _historyCache.record(item);

  static Future<void> _mutateDatabase(
    String path,
    void Function(HistoryRepository) mutate,
  ) => Isolate.run(() {
    final db = openSqliteDatabase(path, writeAheadLog: true);
    try {
      mutate(HistoryRepository(db));
    } finally {
      db.dispose();
    }
  });

  Future<void> _delete(
    void Function(HistoryRepository) mutate,
    bool Function(ReaderHistory) matches,
  ) {
    return _enqueueAsyncWrite(() {
      if (_database == null) throw StateError('History database is closed');
      final path = _dbPath;
      final generation = _generation;
      return () async {
        await _mutateDatabase(path, mutate);
        if (isInitialized && generation == _generation) {
          _retireReaders(matches);
          updateCache();
          notifyListeners();
        }
      };
    });
  }

  Future<void> clearHistory() =>
      _delete((repository) => repository.clear(), (_) => true);

  HistoryRetentionChange createRetentionChange(int days) {
    final generation = _generation;
    return HistoryRetentionChange(
      days: days,
      access: (action) => _operations.access(action),
      checkTarget: () {
        if (!isInitialized || generation != _generation) {
          throw StateError('History retention belongs to a closed connection');
        }
      },
      saveDays: (value) => appdata.updateSettings((draft) {
        GlobalPreferenceStore(
          draft,
        ).write(AppPreferences.historyRetentionDays, value);
      }),
      clearBefore: _clearHistoryBefore,
    );
  }

  Future<void> clearExpiredHistory(int retentionDays) {
    if (retentionDays <= 0) return Future.value();
    final cutoff = DateTime.now()
        .subtract(Duration(days: retentionDays))
        .millisecondsSinceEpoch;
    return _clearHistoryBefore(cutoff);
  }

  // Keep the isolate callback outside the edit factory's captured manager scope.
  Future<void> _clearHistoryBefore(int cutoff) => _delete(
    (repository) => repository.clearBefore(cutoff),
    (reader) => reader._item.time.millisecondsSinceEpoch < cutoff,
  );

  Future<void> clearUnfavoritedHistory({LocalFavoritesManager? manager}) {
    // The user's deletion decision uses the favorite identities at submission.
    // Do not read a potentially closed/reopened favorites manager in an isolate.
    final favorites = (manager ?? LocalFavoritesManager())
        .getAllComics()
        .map((item) => (item.id, item.type.value))
        .toSet();
    return _delete(
      (repository) =>
          repository.deleteWhere((id, type) => !favorites.contains((id, type))),
      (reader) => !favorites.contains(reader._key),
    );
  }

  Future<void> remove(String id, ComicType type) {
    final value = type.value;
    return _delete(
      (repository) => repository.remove(id, value),
      (reader) => reader._key == (id, value),
    );
  }

  Future<void> batchDeleteHistories(List<ComicID> ids) {
    final captured = ids.map((id) => (id.id, id.type.value)).toSet();
    return _delete(
      (repository) => runSqliteTransaction(repository.db, () {
        for (final (id, type) in captured) {
          repository.remove(id, type);
        }
      }, immediate: true),
      (reader) => captured.contains(reader._key),
    );
  }

  List<ReadingStatistic> readingStatistics(int days) =>
      _repository.readingStatistics(days);

  void updateCache() => _historyCache.refresh();

  History? find(String id, ComicType type) =>
      _readerProgress[(id, type.value)]?.snapshot.copy() ??
      _historyCache.find(id, type.value);

  /// Reflect the same in-flight reader progress as [find], with a single
  /// history snapshot for the remaining stored entries.
  Set<(String, int)> completedIdentities(Iterable<(String, int)> identities) {
    if (_readerProgress.isEmpty) {
      return _repository.completedIdentities(identities);
    }
    final pendingCompleted = <(String, int)>{};
    Iterable<(String, int)> persisted() sync* {
      for (final id in identities) {
        final pending = _readerProgress[id]?.snapshot;
        if (pending == null) {
          yield id;
        } else if (pending.page == pending.maxPage) {
          pendingCompleted.add(id);
        }
      }
    }

    return _repository.completedIdentities(persisted())
      ..addAll(pendingCompleted);
  }

  List<History> getAll() => _repository.getAll();
  List<History> getRecent() => _repository.getRecent();
  int count() => _repository.count();
  int getTotalReadDurationMs() => _repository.getTotalReadDurationMs();
  int countWithReadDuration() => _repository.countWithReadDuration();
  List<History> getAllByReadDuration() => _repository.getAllByReadDuration();

  final _pendingPageReads = <Future<void>>{};
  bool _closingPageReads = false;

  Future<T> _readPage<T>(Future<T> Function(String path) read) {
    if (_closingPageReads) {
      return Future.error(StateError('History database is closing'));
    }
    final result = _operations.access(() async {
      if (!isInitialized || _closingPageReads) {
        throw StateError('History database is closed');
      }
      final generation = _generation;
      final value = await read(_dbPath);
      if (!isInitialized || generation != _generation) {
        throw StateError('History read belongs to a closed connection');
      }
      return value;
    });
    final settled = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _pendingPageReads.add(settled);
    settled.whenComplete(() => _pendingPageReads.remove(settled));
    return result;
  }

  Map<int, String> _searchSources() => {
    for (final source in ComicSource.all())
      source.key.hashCode: '${source.key}\n${source.name}',
  };

  Future<ReadingStats> getReadingStats() => _readPage(readHistoryStats);

  Future<HistoryPageResult> getPage({
    HistoryCursor? cursor,
    int limit = 60,
    String query = '',
  }) {
    final sources = _searchSources();
    return _readPage(
      (path) =>
          readHistoryPage(path, query, sources, cursor, limit.clamp(1, 500)),
    );
  }

  Future<Set<ComicID>> getMatchingIds({String query = ''}) {
    final sources = _searchSources();
    return _readPage((path) => readHistoryIds(path, query, sources));
  }

  Future<void> closeAfterReads() async {
    _closingPageReads = true;
    await Future.wait(List.of(_pendingPageReads));
    close();
  }

  void close() {
    ++_generation;
    _retireReaders((_) => true);
    isInitialized = false;
    _initialization = null;
    _historyCache.clear();
    final database = _database;
    _database = null;
    database?.dispose();
  }

  void notifyChanges() {
    _retireReaders((_) => true);
    _historyCache.refresh(invalidateRecords: true);
    notifyListeners();
  }

  /// Refresh history info from comic source.
  /// Fetches the latest cover, title and subtitle from the source.
  /// Keeps the reading progress (ep, page, etc.).
  Future<bool> refreshHistoryInfo(
    History history, {
    Future<void> Function(Duration duration)? retryDelay,
  }) async {
    if (history.sourceKey == 'local') {
      // Local comics don't need refresh
      return false;
    }

    return await _refreshSingleHistory(history, retryDelay: retryDelay);
  }

  /// Internal method to refresh a single history
  /// Retries up to 3 times on failure with 2 second delay between retries
  Future<bool> _refreshSingleHistory(
    History history, {
    Future<void> Function(Duration duration)? retryDelay,
  }) async {
    var comicSource = ComicSource.find(history.sourceKey);
    if (comicSource == null || comicSource.loadComicInfo == null) {
      return false;
    }

    final id = history.id;
    final updateMetadata = metadataUpdaterFor(history);
    final waitRetry = retryDelay ?? Future<void>.delayed;
    int retries = 3;
    while (true) {
      try {
        var res = await comicSource.loadComicInfo!(id);
        if (res.error) {
          retries--;
          if (retries == 0) {
            return false;
          }
          await waitRetry(const Duration(seconds: 2));
          continue;
        }

        var comicDetails = res.data;
        return await updateMetadata(
          title: comicDetails.title,
          subtitle: comicDetails.subTitle ?? '',
        );
      } catch (e, s) {
        Log.error("History", "Exception while refreshing history info: $e\n$s");
        retries--;
        if (retries == 0) {
          return false;
        }
        await waitRetry(const Duration(seconds: 2));
      }
    }
  }

  /// Refresh all histories from comic sources.
  /// Returns a stream with progress updates.
  /// From e0ea449c.
  static const _refreshConcurrency = 5;
  static const _refreshThrottleEvery = 5;

  Stream<RefreshProgress> refreshAllHistoriesStream() {
    var cancelled = false;
    final controller = StreamController<RefreshProgress>(
      onCancel: () {
        cancelled = true;
      },
    );
    _refreshAllHistoriesBase(controller, () => cancelled);
    return controller.stream;
  }

  void _refreshAllHistoriesBase(
    StreamController<RefreshProgress> controller,
    bool Function() isCancelled,
  ) async {
    try {
      var histories = getAll();
      int total = histories.length;
      int current = 0;
      int success = 0;
      int failed = 0;
      int skipped = 0;

      controller.add(RefreshProgress(total, current, success, failed, skipped));

      var historiesToRefresh = <History>[];
      for (var history in histories) {
        if (history.sourceKey == 'local') {
          skipped++;
          current++;
          controller.add(
            RefreshProgress(total, current, success, failed, skipped),
          );
          continue;
        }
        historiesToRefresh.add(history);
      }

      total = historiesToRefresh.length;
      current = 0;
      controller.add(RefreshProgress(total, current, success, failed, skipped));

      await runThrottledTasks(
        historiesToRefresh,
        concurrency: _refreshConcurrency,
        throttleEvery: _refreshThrottleEvery,
        isCancelled: isCancelled,
        run: (history) async {
          if (isCancelled()) return;
          var result = await _refreshSingleHistory(history);
          if (isCancelled()) return;
          current++;
          if (result) {
            success++;
          } else {
            failed++;
          }
          controller.add(
            RefreshProgress(total, current, success, failed, skipped),
          );
        },
      );

      if (!isCancelled()) notifyListeners();
    } catch (error, stack) {
      if (!isCancelled()) controller.addError(error, stack);
    } finally {
      await controller.close();
    }
  }
}

class _HistoryInitialization {
  _HistoryInitialization(this.generation);
  final int generation;
  final result = Completer<void>();
  Future<void>? work;
}

class RefreshProgress {
  final int total;
  final int current;
  final int success;
  final int failed;
  final int skipped;

  RefreshProgress(
    this.total,
    this.current,
    this.success,
    this.failed,
    this.skipped,
  );
}
