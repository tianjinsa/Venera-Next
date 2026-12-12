// Run with flutter test --no-pub -r expanded benchmark/lists/search_append_bench.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/features/comic_widgets/keyword_hidden_notice.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/res.dart';

List<Comic> _page(int page) => [
  for (int i = 0; i < 30; i++)
    Comic(
      i % 5 == 0 ? 'Hidden $page-$i' : 'Chapter $page-$i',
      '',
      '$page-$i',
      i % 5 == 1 ? 'Filtered author' : 'Artist $i',
      ['genre:fiction', 'series:series $i'],
      'An in-memory search result.',
      'fixture',
      null,
      null,
    ),
];

double _median(List<int> values) {
  values.sort();
  return values[values.length ~/ 2] / 1000;
}

void main() {
  testWidgets('in-memory continuous search response through grid layout', (
    tester,
  ) async {
    final settings = appdata.settings;
    final changes = {
      'language': 'en-US',
      'comicListDisplayMode': 'continuous',
      'comicDisplayMode': 'brief',
      'blockedWords': ['Hidden', 'Not present', 'No match'],
      'blockedAuthors': ['Filtered author'],
      'showFavoriteStatusOnTile': false,
      'showHistoryStatusOnTile': false,
      'showUpdateStatusOnTile': false,
    };
    final old = {for (final key in changes.keys) key: settings[key]};
    changes.forEach((key, value) => settings[key] = value);
    addTearDown(() {
      old.forEach((key, value) => settings[key] = value);
      tester.view.reset();
    });
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    final data = List.generate(40, _page);
    final single = <int>[], first = <int>[], last = <int>[], total = <int>[];
    for (var round = -2; round < 7; round++) {
      for (final count in [1, 40]) {
        final responses = List.generate(
          count,
          (_) => Completer<Res<List<Comic>>>(),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ComicList(
                key: UniqueKey(),
                loadPage: (page) => responses[page - 1].future,
                buildFavoriteSelectionLeading: (_) =>
                    const SliverToBoxAdapter(child: SizedBox(height: 44)),
              ),
            ),
          ),
        );
        var elapsed = 0;
        for (int i = 0; i < count; i++) {
          final grid = find.byType(SliverGridComics);
          if (i != 0) tester.widget<SliverGridComics>(grid).onLastItemBuild!();
          final timer = Stopwatch()..start();
          responses[i].complete(Res(data[i], subData: count));
          await tester.idle();
          await tester.pump();
          final micros = timer.elapsedMicroseconds;
          final state = tester.state<SliverGridComicsState>(grid);
          expect(state.comics, hasLength(18 * (i + 1)));
          expect(
            tester
                .widget<KeywordHiddenNotice>(find.byType(KeywordHiddenNotice))
                .count,
            12 * (i + 1),
          );
          elapsed += micros;
          if (round >= 0 && count == 40 && i == 0) first.add(micros);
          if (round >= 0 && i == 39) last.add(micros);
        }
        if (round >= 0) (count == 1 ? single : total).add(elapsed);
      }
    }
    debugPrint(
      'Search append (ms) single=${_median(single)} first=${_median(first)} last=${_median(last)} total=${_median(total)}',
    );
  });
}
