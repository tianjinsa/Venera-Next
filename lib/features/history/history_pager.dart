import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'history_manager.dart';
import 'history_model.dart';
import 'history_paging.dart';
import 'package:venera_next/foundation/log.dart';

/// Owns one paged query. Old requests cannot replace a newer search or refresh.
class HistoryPager extends ChangeNotifier {
  HistoryPager({required this.manager, this.pageSize = 60});

  final HistoryManager manager;
  final int pageSize;

  List<History> _items = const [];
  List<History> get items => _items;

  // Match History equality without using mutable History objects as set keys.
  Set<(int, String)> _loaded = {};
  static (int, String) _identity(History item) => (item.type.value, item.id);

  String query = '';
  bool loading = false;
  Object? error;
  HistoryCursor? _cursor;
  int _revision = 0;
  bool _disposed = false;
  bool _reloading = false;
  String _requestedQuery = '';

  bool get hasMore => _cursor != null;
  bool get isReloading => loading && _reloading;
  int get revision => _revision;

  bool _isCurrent(int revision) => !_disposed && revision == _revision;

  Future<bool> reload({String? query, bool keepLoaded = true}) async {
    if (_disposed) return false;
    final requestedQuery = query ?? this.query;
    final targetCount = keepLoaded && requestedQuery == this.query
        ? items.length
        : pageSize;
    final revision = ++_revision;
    _requestedQuery = requestedQuery;
    _reloading = true;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final refreshed = <History>[];
      final seen = <(int, String)>{};
      HistoryCursor? cursor;
      do {
        final page = await manager.getPage(
          cursor: cursor,
          limit: pageSize,
          query: requestedQuery,
        );
        if (!_isCurrent(revision)) return false;
        for (final item in page.items) {
          if (seen.add(_identity(item))) refreshed.add(item);
        }
        cursor = page.nextCursor;
      } while (cursor != null && refreshed.length < targetCount);
      // Keep the old tiles during a refresh, then replace the snapshot once.
      // This preserves scroll extent and cover state across history updates.
      _items = UnmodifiableListView(refreshed);
      _loaded = cursor == null ? {} : seen;
      _cursor = cursor;
      this.query = requestedQuery;
      return true;
    } catch (e, s) {
      if (_isCurrent(revision)) {
        error = e;
        Log.error('History', 'Failed to load history: $e', s);
      }
      return false;
    } finally {
      if (_isCurrent(revision)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> loadMore() async {
    if (_disposed || loading || error != null || !hasMore) return false;
    final revision = _revision;
    _reloading = false;
    loading = true;
    notifyListeners();
    try {
      final page = await manager.getPage(
        cursor: _cursor,
        limit: pageSize,
        query: query,
      );
      if (!_isCurrent(revision)) return false;
      // Stage a whole page before publishing its keys so a failed read can
      // retry the same cursor without skipping part of the page.
      final fresh = <(int, String)>{};
      final additions = <History>[];
      for (final item in page.items) {
        final key = _identity(item);
        if (!_loaded.contains(key) && fresh.add(key)) additions.add(item);
      }
      if (additions.isNotEmpty) {
        _items = UnmodifiableListView([...items, ...additions]);
      }
      if (page.nextCursor == null) {
        _loaded = {};
      } else {
        _loaded.addAll(fresh);
      }
      _cursor = page.nextCursor;
      return true;
    } catch (e, s) {
      if (_isCurrent(revision)) {
        error = e;
        Log.error('History', 'Failed to load more history: $e', s);
      }
      return false;
    } finally {
      if (_isCurrent(revision)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> retry() {
    if (_reloading) return reload(query: _requestedQuery);
    error = null;
    return loadMore();
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    super.dispose();
  }
}
