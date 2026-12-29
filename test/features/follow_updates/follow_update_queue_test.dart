import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/follow_updates/follow_update_queue.dart';
import 'package:venera_next/network/request_scope.dart';

void main() {
  testWidgets('100 instant checks have source spacing without batch pauses', (
    tester,
  ) async {
    final clock = tester.binding.clock;
    final start = clock.now();
    final scope = RequestScope();
    Duration? finished;
    var keysRead = 0;
    runFollowUpdateTasks(
      List.generate(100, (i) => i),
      sourceKey: (_) {
        keysRead++;
        return 'same';
      },
      run: (_) async {},
      scope: scope,
      now: clock.now,
    ).then((_) => finished = clock.now().difference(start));
    await tester.pump();
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(finished, const Duration(milliseconds: 49500));
    expect(keysRead, 100);
    scope.dispose();
  });

  testWidgets('eligible source heads follow input order after each interval', (
    tester,
  ) async {
    final scope = RequestScope();
    addTearDown(scope.dispose);
    final started = <String>[];
    final done = runFollowUpdateTasks(
      ['a1', 'a2', 'b1', 'b2', 'a3', 'c1', 'c2'],
      sourceKey: (key) => key[0],
      scope: scope,
      concurrency: 2,
      now: tester.binding.clock.now,
      run: (key) async {
        started.add(key);
      },
    );
    await tester.pump();
    expect(started, ['a1', 'b1', 'c1']);
    await tester.pump(const Duration(milliseconds: 499));
    expect(started, hasLength(3));
    await tester.pump(const Duration(milliseconds: 1));
    expect(started, ['a1', 'b1', 'c1', 'a2', 'b2', 'c2']);
    await tester.pump(const Duration(milliseconds: 500));
    await done;
    expect(started.last, 'a3');
  });

  test(
    'slow sources do not monopolize slots and limits are respected',
    () async {
      final scope = RequestScope();
      final started = <String>[];
      final blockers = <Completer<void>>[];
      final tasks = ['a', 'a', 'a', 'a', 'a', 'b', 'c', 'd', 'e'];
      final result = runFollowUpdateTasks(
        tasks,
        sourceKey: (key) => key,
        scope: scope,
        sourceInterval: Duration.zero,
        run: (key) async {
          started.add(key);
          final blocker = Completer<void>();
          blockers.add(blocker);
          await scope.run(() => blocker.future);
        },
      );
      final assertion = expectLater(result, throwsA(isA<RequestCancelled>()));
      await pumpEventQueue();
      expect(started, ['a', 'a', 'b', 'c', 'd']);
      scope.cancel();
      await assertion;
      expect(started, hasLength(5));
      scope.dispose();
    },
  );
}
