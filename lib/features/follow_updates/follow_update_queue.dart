import 'dart:async';
import 'dart:collection';

import 'package:venera_next/network/request_scope.dart';

/// Keep unrelated sources moving while spacing requests to the same source.
Future<void> runFollowUpdateTasks<T>(
  List<T> tasks, {
  required Object Function(T) sourceKey,
  required Future<void> Function(T) run,
  required RequestScope scope,
  int concurrency = 5,
  int perSourceConcurrency = 2,
  Duration sourceInterval = const Duration(milliseconds: 500),
  DateTime Function()? now,
}) async {
  if (concurrency < 1 || perSourceConcurrency < 1) {
    throw ArgumentError('Invalid concurrency');
  }
  final clock = now ?? DateTime.now;
  scope.check();
  // Only the first pending item of each source can be eligible. Ordering
  // those heads by input position preserves the original cross-source FIFO.
  final sources = <Object, _SourceQueue<T>>{};
  for (var i = 0; i < tasks.length; i++) {
    final task = tasks[i];
    final source = sources.putIfAbsent(sourceKey(task), _SourceQueue<T>.new);
    source.pending.add((index: i, task: task));
  }
  final pending = SplayTreeMap<int, _SourceQueue<T>>();
  for (final source in sources.values) {
    pending[source.pending.first.index] = source;
  }
  final running = <Future<void>>{};
  var changed = Completer<void>();
  try {
    while (pending.isNotEmpty || running.isNotEmpty) {
      scope.check();
      final now = clock();
      Duration? delay;
      while (pending.isNotEmpty && running.length < concurrency) {
        _SourceQueue<T>? eligible;
        for (final source in pending.values) {
          if (source.active >= perSourceConcurrency) continue;
          final wait = source.nextStart?.difference(now) ?? Duration.zero;
          if (wait > Duration.zero) {
            if (delay == null || wait < delay) delay = wait;
            continue;
          }
          eligible = source;
          break;
        }
        final source = eligible;
        if (source == null) break;
        final (:index, :task) = source.pending.removeFirst();
        pending.remove(index);
        if (source.pending.isNotEmpty) {
          pending[source.pending.first.index] = source;
        }
        source.active++;
        source.nextStart = now.add(sourceInterval);
        late Future<void> future;
        future = scope
            .run(() => run(task))
            .catchError((Object error) {
              scope.cancel(error);
            })
            .whenComplete(() {
              source.active--;
              running.remove(future);
              if (!changed.isCompleted) changed.complete();
            });
        running.add(future);
      }
      if (pending.isEmpty && running.isEmpty) break;
      Timer? timer;
      if (running.length < concurrency && delay != null) {
        timer = Timer(delay, () {
          if (!changed.isCompleted) changed.complete();
        });
      }
      try {
        await scope.run(() => changed.future);
      } finally {
        timer?.cancel();
      }
      changed = Completer<void>();
    }
  } finally {
    await Future.wait(running);
  }
}

class _SourceQueue<T> {
  final pending = Queue<({int index, T task})>();
  int active = 0;
  DateTime? nextStart;
}
