import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/image_favorites/image_favorites_page.dart';
import 'package:venera_next/features/image_favorites/image_favorites_summary.dart';

class _Manager extends ChangeNotifier implements ImageFavoriteManager {
  final queries = <String?>[];
  final results = <Completer<List<ImageFavoritesComic>>>[];
  final summaries = <Completer<ImageFavoritesComputed>>[];

  @override
  Future<List<ImageFavoritesComic>> getAll([String? keyword]) {
    queries.add(keyword);
    final result = Completer<List<ImageFavoritesComic>>();
    results.add(result);
    return result.future;
  }

  @override
  Future<ImageFavoritesComputed> compute() {
    final result = Completer<ImageFavoritesComputed>();
    summaries.add(result);
    return result.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a burst of queries only starts the last pending search', (
    tester,
  ) async {
    final manager = _Manager();
    addTearDown(manager.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImageFavoritesPage(manager: manager, initialKeyword: 'initial'),
        ),
      ),
    );
    await tester.pump();
    for (final text in ['n', 'ne', 'new']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }
    expect(manager.queries, ['initial']);
    manager.results.first.completeError(StateError('stale search'));
    await tester.pump();
    expect(manager.queries, ['initial', 'new']);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    manager.results.last.complete([]);
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('replacing or closing the list discards old pending reads', (
    tester,
  ) async {
    final old = _Manager(), next = _Manager();
    addTearDown(old.dispose);
    addTearDown(next.dispose);
    Widget view(_Manager owner) => MaterialApp(
      home: Scaffold(body: ImageFavoritesPage(manager: owner)),
    );
    await tester.pumpWidget(view(old));
    old.notifyListeners();
    await tester.pumpWidget(view(next));
    expect(next.queries, [null]);
    old.results.first.complete([]);
    await tester.pump();
    expect(old.queries, hasLength(1));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    next.notifyListeners();
    await tester.pumpWidget(const SizedBox());
    next.results.first.complete([]);
    await tester.pump();
    expect(next.queries, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('only the latest summary is shown after repeated notifications', (
    tester,
  ) async {
    final manager = _Manager();
    addTearDown(manager.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [ImageFavoritesSummary(manager: manager)],
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      manager.notifyListeners();
    }
    expect(manager.summaries, hasLength(1));
    manager.summaries.first.complete(
      const ImageFavoritesComputed([TextWithCount('Old', 1)], [], [], 1),
    );
    await tester.pump();
    expect(find.text('Old'), findsNothing);
    expect(manager.summaries, hasLength(2));
    manager.summaries.last.complete(
      const ImageFavoritesComputed([TextWithCount('New', 2)], [], [], 2),
    );
    await tester.pumpAndSettle();
    expect(find.text('New'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
