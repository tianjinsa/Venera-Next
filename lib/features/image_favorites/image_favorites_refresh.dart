/// One in-flight read per view. More changes invalidate its result and request
/// one follow-up using the current query. The manager still owns every read
/// until the database connection is released.
class ImageFavoritesRefresh {
  Object? _active;
  bool _pending = false;

  /// Detach the old manager or a disposed view without blocking its successor.
  void reset() => _active = null;

  Future<void> run<T>({
    required Future<T> Function() read,
    required void Function(T) publish,
    required void Function(Object, StackTrace) onError,
  }) async {
    if (_active != null) {
      _pending = true;
      return;
    }
    final token = _active = Object();
    try {
      do {
        _pending = false;
        try {
          final value = await read();
          if (identical(_active, token) && !_pending) publish(value);
        } catch (error, stack) {
          if (identical(_active, token) && !_pending) onError(error, stack);
        }
      } while (identical(_active, token) && _pending);
    } finally {
      if (identical(_active, token)) _active = null;
    }
  }
}
