import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/history/history.dart';

class _SlowStats extends HistoryManager {
  _SlowStats() : super.create();
  final requests = <Completer<ReadingStats>>[];
  @override
  Future<ReadingStats> getReadingStats() {
    final result = Completer<ReadingStats>();
    requests.add(result);
    return result.future;
  }
}

void main() {
  testWidgets(
    'statistics animate, coalesce refreshes, retry and remain dismissible while waiting',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 740);
      addTearDown(tester.view.reset);
      final owner = _SlowStats();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          home: const Scaffold(body: Text('home')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => ReadingStatsPage(manager: owner),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final progress = find.byType(LinearProgressIndicator).hitTestable();
      CustomPainter painter() => tester
          .widget<CustomPaint>(
            find.descendant(of: progress, matching: find.byType(CustomPaint)),
          )
          .painter!;
      final prior = painter();
      await tester.pump(const Duration(milliseconds: 60));
      expect(painter().shouldRepaint(prior), isTrue);
      owner
        ..notifyListeners()
        ..notifyListeners();
      expect(owner.requests, hasLength(1));
      const ReadingStats empty = (totalMs: 0, comics: []);
      owner.requests.first.complete(empty);
      await tester.pump();
      expect(owner.requests, hasLength(2));
      expect(progress, findsOneWidget);
      expect(find.byType(ReadingStatsSummary), findsNothing);
      owner.requests.last.completeError(StateError('busy'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(progress, findsOneWidget);
      owner.requests.last.complete((
        totalMs: 120000,
        comics: [
          (
            title: 'Most read',
            subtitle: 'long subtitle ' * 12,
            readDurationMs: 120000,
          ),
        ],
      ));
      await tester.pumpAndSettle();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(owner.requests, hasLength(3));
      final time = find.descendant(
        of: find.byType(ListTile),
        matching: find.text('2 min'),
      );
      await tester.scrollUntilVisible(time, 180);
      await tester.pumpAndSettle();
      expect(time.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      owner.notifyListeners();
      await tester.pump();
      expect(progress, findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      owner.requests.last.completeError(StateError('closed'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reading stats summary keeps the tracked label on one line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReadingStatsSummary(
            totalDuration: Duration(hours: 12, minutes: 36),
            comicCount: 18,
            mostReadTitle: 'A very long comic title used for compact layout',
          ),
        ),
      ),
    );

    final labelSize = tester.getSize(find.text('Comics tracked'));
    expect(labelSize.height, lessThan(24));
    expect(tester.takeException(), isNull);
  });
}
