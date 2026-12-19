import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/menu.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/features/comic_widgets/keyword_hidden_notice.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/routing/app_navigation.dart';

Comic _result(String title) =>
    Comic(title, '', title, null, null, '', 'search-source', null, null);

void _prepareSelection(String listMode) {
  final settings = appdata.settings;
  final values = {
    'language': 'en-US',
    'comicListDisplayMode': listMode,
    'comicDisplayMode': 'brief',
    'blockedWords': ['Hidden'],
    'showFavoriteStatusOnTile': false,
    'showHistoryStatusOnTile': false,
    'showUpdateStatusOnTile': false,
  };
  final previous = {for (final key in values.keys) key: settings[key]};
  values.forEach((key, value) => settings[key] = value);
  addTearDown(() {
    configureComicWidgets();
    previous.forEach((key, value) => settings[key] = value);
  });
}

Widget _selectionHost(ComicList list, Brightness brightness) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: const TextScaler.linear(2), disableAnimations: true),
    child: child!,
  ),
  home: Scaffold(body: list),
);

Widget _selectionEntry(VoidCallback? selectComics) => SliverToBoxAdapter(
  child: Align(
    alignment: AlignmentDirectional.centerEnd,
    child: IconButton(
      tooltip: 'Select comics',
      icon: const Icon(Icons.checklist),
      onPressed: selectComics,
    ),
  ),
);

class _TrackedComic extends Comic {
  _TrackedComic(int index)
    : super('Item $index', '', '$index', null, null, '', 'fixture', null, null);

  int reads = 0;

  @override
  String get sourceKey {
    reads++;
    return super.sourceKey;
  }
}

Widget _gridHost(GlobalKey<SliverGridComicsState> key, List<Comic> rows) =>
    MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            SliverGridComics(
              key: key,
              comics: rows,
              filterBlockedComics: false,
            ),
          ],
        ),
      ),
    );

void main() {
  testWidgets('a hidden page retries the same cursor once per tap', (
    tester,
  ) async {
    _prepareSelection('continuous');
    final cursors = <String?>[];
    await tester.pumpWidget(
      _selectionHost(
        ComicList(
          loadNext: (cursor) async {
            cursors.add(cursor);
            return switch (cursors.length) {
              1 => Res([_result('Hidden')], subData: 'second'),
              2 => const Res.error('offline'),
              3 => const Res(<Comic>[], subData: 'third'),
              _ => Res([_result('Hidden last')]),
            };
          },
        ),
        Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();
    final next = find.text('Next page');
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.textContaining('offline'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(cursors, [null, 'second', 'second']);
    expect(next, findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(cursors, [null, 'second', 'second', 'third']);
    expect(next, findsNothing);
    expect(
      tester
          .widget<KeywordHiddenNotice>(find.byType(KeywordHiddenNotice))
          .count,
      2,
    );
    appdata.settings['blockedWords'] = <String>[];
    await tester.pumpAndSettle();
    expect(find.text('Hidden last'), findsOneWidget);
    expect(find.byType(KeywordHiddenNotice), findsNothing);
  });

  testWidgets('unrelated settings leave search results in place', (
    tester,
  ) async {
    _prepareSelection('continuous');
    var builds = 0;
    await tester.pumpWidget(
      _selectionHost(
        ComicList(
          loadPage: (_) async =>
              Res([_result('Alpha'), _result('Hidden')], subData: 1),
          buildFavoriteSelectionLeading: (select) {
            builds++;
            return _selectionEntry(select);
          },
        ),
        Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    final count = builds;
    final settings = appdata.settings;
    final original = settings['enableLongPressToZoom'];
    addTearDown(() => settings['enableLongPressToZoom'] = original);
    settings['enableLongPressToZoom'] = original != true;
    await tester.pumpAndSettle();
    expect(builds, count);
    settings['blockedWords'] = <String>['Alpha'];
    await tester.pumpAndSettle();
    expect(builds, greaterThan(count));
    expect(find.text('Hidden'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
  });

  testWidgets(
    'a hidden append cannot repeatedly trigger the previous last tile',
    (tester) async {
      _prepareSelection('continuous');
      final pages = <int>[];
      await tester.pumpWidget(
        _selectionHost(
          ComicList(
            loadPage: (page) async {
              pages.add(page);
              return Res([
                _result(switch (page) {
                  1 => 'First',
                  2 => 'Hidden',
                  _ => 'Last',
                }),
              ], subData: 3);
            },
          ),
          Brightness.light,
        ),
      );
      await tester.pumpAndSettle();
      expect(pages, [1, 2]);
      expect(find.text('First'), findsOneWidget);
      await tester.tap(find.text('Next page'));
      await tester.pumpAndSettle();
      expect(pages, [1, 2, 3]);
      expect(find.text('Last'), findsOneWidget);
      expect(find.text('Next page'), findsNothing);
    },
  );

  testWidgets('switching to continuous fills gaps in page order', (
    tester,
  ) async {
    _prepareSelection('paging');
    final pages = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: appNavigation.rootNavigatorKey,
        home: Scaffold(
          body: ComicList(
            loadPage: (page) async {
              pages.add(page);
              return Res([_result('Item $page')], subData: 4);
            },
            buildFavoriteSelectionLeading: _selectionEntry,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('1 / 4'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3');
    await tester.tap(find.text('Jump'));
    await tester.pumpAndSettle();
    expect(pages, [1, 3]);
    appdata.settings['comicListDisplayMode'] = 'continuous';
    for (int i = 0; i < 8; i++) {
      await tester.pump();
    }
    expect(pages, [1, 3, 2, 4]);
    final grid = tester.state<SliverGridComicsState>(
      find.byType(SliverGridComics),
    );
    expect(grid.comics.map((c) => c.title), [
      'Item 1',
      'Item 2',
      'Item 3',
      'Item 4',
    ]);
  });

  testWidgets('a numbered jump stops at the terminal cursor', (tester) async {
    _prepareSelection('paging');
    final cursors = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: appNavigation.rootNavigatorKey,
        home: Scaffold(
          body: ComicList(
            loadNext: (cursor) async {
              cursors.add(cursor);
              return switch (cursors.length) {
                1 => Res([_result('Start')], subData: 'last'),
                2 => Res([_result('End')]),
                _ => const Res.error('cursor was already exhausted'),
              };
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('1 / ?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '10');
    await tester.tap(find.text('Jump'));
    await tester.pumpAndSettle();
    expect(cursors, [null, 'last']);
    expect(find.textContaining('2 / 2'), findsOneWidget);
    expect(find.text('End'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Back'));
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(cursors, hasLength(2));
  });

  for (final cursor in [false, true]) {
    testWidgets(
      'fully filtered pages offer a next page without a request loop (cursor=$cursor)',
      (tester) async {
        _prepareSelection('continuous');
        final next = Completer<Res<List<Comic>>>();
        int calls = 0;
        Future<Res<List<Comic>>> load() async {
          calls++;
          if (calls == 1) {
            return Res([_result('Hidden')], subData: cursor ? 'next' : 2);
          }
          return next.future;
        }

        await tester.pumpWidget(
          _selectionHost(
            ComicList(
              loadPage: cursor ? null : (_) => load(),
              loadNext: cursor ? (_) => load() : null,
              buildFavoriteSelectionLeading: cursor ? null : _selectionEntry,
            ),
            Brightness.light,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(calls, 1);
        expect(find.byType(KeywordHiddenNotice), findsOneWidget);
        final button = find.text('Next page');
        expect(button, findsOneWidget);
        await tester.tap(button);
        await tester.pump();
        expect(calls, 2);
        expect(button, findsNothing);
        next.complete(Res([_result('Visible')], subData: cursor ? null : 2));
        await tester.pumpAndSettle();
        expect(find.text('Visible'), findsOneWidget);
        expect(find.byType(KeywordHiddenNotice), findsOneWidget);
        expect(button, findsNothing);
        expect(calls, 2);
      },
    );
  }

  testWidgets(
    'appending rows preserves heroes without resolving old offscreen sources',
    (tester) async {
      _prepareSelection('continuous');
      final rows = List.generate(1200, _TrackedComic.new);
      final grid = GlobalKey<SliverGridComicsState>();
      await tester.pumpWidget(_gridHost(grid, rows));
      await tester.pumpAndSettle();
      final original = List.of(grid.currentState!.heroIDs);
      for (var i = 0; i < 2; i++) {
        final oldRows = rows.skip(50).toList();
        for (final row in oldRows) {
          row.reads = 0;
        }
        rows.add(_TrackedComic(rows.length));
        await tester.pumpWidget(_gridHost(grid, rows));
        final ids = grid.currentState!.heroIDs;
        expect(ids.take(original.length), orderedEquals(original));
        expect(ids.toSet(), hasLength(rows.length));
        expect(oldRows.map((c) => c.reads), everyElement(0));
      }
    },
  );

  testWidgets(
    'two copies of a comic keep distinct tiles through insertions and reorders',
    (tester) async {
      _prepareSelection('continuous');
      final a = _result('Duplicate');
      final b = _result('Duplicate');
      final other = _result('Other');
      final grid = GlobalKey<SliverGridComicsState>();
      Future<void> show(List<Comic> rows) =>
          tester.pumpWidget(_gridHost(grid, rows));

      Element tile(Comic c) => tester.element(
        find.byWidgetPredicate((w) => w is ComicTile && identical(w.comic, c)),
      );
      await show([a, b]);
      final first = tile(a);
      final second = tile(b);
      final heroes = List.of(grid.currentState!.heroIDs);
      await show([a, b, other]);
      expect(tile(a), same(first));
      expect(tile(b), same(second));
      final last = tile(other);
      await show([other, a, b]);
      expect(tile(other), same(last));
      expect(tile(a), same(first));
      expect(tile(b), same(second));
      expect(grid.currentState!.heroIDs.skip(1), orderedEquals(heroes));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('large comic grid prepares row menus only when opened', (
    tester,
  ) async {
    final settings = {
      for (final key in [
        'showFavoriteStatusOnTile',
        'showHistoryStatusOnTile',
        'showUpdateStatusOnTile',
      ])
        key: appdata.settings[key],
    };
    for (final key in settings.keys) {
      appdata.settings[key] = false;
    }
    addTearDown(() {
      for (final entry in settings.entries) {
        appdata.settings[entry.key] = entry.value;
      }
    });
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final comics = [
      for (var i = 0; i < 1000; i++)
        Comic('Comic $i', '', '$i', null, null, '', 'fixture', null, null),
    ];
    final menuRequests = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverGridComics(
                comics: comics,
                filterBlockedComics: false,
                menuBuilder: (comic) {
                  menuRequests.add(comic.id);
                  return [
                    MenuEntry(
                      text: 'Action for ${comic.title}',
                      icon: Icons.check,
                      onClick: () {},
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(ComicTile).evaluate(), hasLength(lessThan(40)));
    expect(menuRequests, isEmpty, reason: 'on the initial grid frame');
    final first = find.byType(ComicTile).hitTestable().first;
    await tester.longPress(first);
    await tester.pumpAndSettle();
    expect(menuRequests, ['0']);
    expect(find.text('Action for Comic 0'), findsOneWidget);
  });

  testWidgets('ComicList can remove rows from unmodifiable results', (
    tester,
  ) async {
    final key = GlobalKey<ComicListState>();
    const comic = Comic(
      'Cat Eye',
      '',
      'cat-eye',
      null,
      null,
      '',
      'webdav_library',
      null,
      null,
    );
    final oldListMode = appdata.settings['comicListDisplayMode'];
    final oldDisplayMode = appdata.settings['comicDisplayMode'];
    final oldBlockedWords = appdata.settings['blockedWords'];
    final oldFavoriteStatus = appdata.settings['showFavoriteStatusOnTile'];
    final oldHistoryStatus = appdata.settings['showHistoryStatusOnTile'];
    final oldUpdateStatus = appdata.settings['showUpdateStatusOnTile'];

    appdata.settings['comicListDisplayMode'] = 'paging';
    appdata.settings['comicDisplayMode'] = 'brief';
    appdata.settings['blockedWords'] = <String>[];
    appdata.settings['showFavoriteStatusOnTile'] = false;
    appdata.settings['showHistoryStatusOnTile'] = false;
    appdata.settings['showUpdateStatusOnTile'] = false;
    addTearDown(() {
      appdata.settings['comicListDisplayMode'] = oldListMode;
      appdata.settings['comicDisplayMode'] = oldDisplayMode;
      appdata.settings['blockedWords'] = oldBlockedWords;
      appdata.settings['showFavoriteStatusOnTile'] = oldFavoriteStatus;
      appdata.settings['showHistoryStatusOnTile'] = oldHistoryStatus;
      appdata.settings['showUpdateStatusOnTile'] = oldUpdateStatus;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageStorage(
            bucket: PageStorageBucket(),
            child: ComicList(
              key: key,
              enablePageStorage: true,
              loadPage: (_) async =>
                  Res(List<Comic>.unmodifiable([comic]), subData: 1),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Cat Eye'), findsOneWidget);
    expect(() => key.currentState!.remove(comic), returnsNormally);
    await tester.pump();
    expect(find.text('Cat Eye'), findsNothing);
  });

  for (final (size, brightness) in [
    (const Size(320, 760), Brightness.light),
    (const Size(812, 390), Brightness.dark),
  ]) {
    testWidgets('batch selection follows the visible current page at $size', (
      tester,
    ) async {
      _prepareSelection('paging');
      final semantics = tester.ensureSemantics();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final first = _result('Alpha');
      final second = _result('Beta');
      final third = _result('Gamma');
      final submitted = <List<Comic>>[];
      bool Function()? stillCurrent;
      configureComicWidgets(
        addFavorite: (_, comics, {isCurrent, onAdded}) async {
          expect(isCurrent!(), isTrue);
          stillCurrent = isCurrent;
          submitted.add(comics);
          if (submitted.length == 2) onAdded!();
        },
      );
      await tester.pumpWidget(
        _selectionHost(
          ComicList(
            loadPage: (page) async => Res(
              page == 1 ? [first, second, _result('Hidden comic')] : [third],
              subData: 2,
            ),
            buildFavoriteSelectionLeading: _selectionEntry,
          ),
          brightness,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hidden comic'), findsNothing);

      await tester.tap(find.byTooltip('Select comics'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Select comics'), findsOneWidget);
      await tester.tap(find.byTooltip('Select comics'));
      await tester.pumpAndSettle();
      final add = find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Add to favorites',
      );
      expect(tester.widget<IconButton>(add).onPressed, isNull);
      final firstTitle = find.text('Alpha');
      expect(
        tester.getSemantics(firstTitle).flagsCollection.isSelected,
        ui.Tristate.isFalse,
      );
      await tester.tapAt(
        tester.getCenter(find.byIcon(Icons.radio_button_unchecked).first),
      );
      await tester.pumpAndSettle();
      expect(find.text('Selected 1 comics'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(
        tester.getSemantics(firstTitle).flagsCollection.isSelected,
        ui.Tristate.isTrue,
      );
      semantics.dispose();

      await tester.tap(find.byTooltip('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('Selected 2 comics'), findsOneWidget);
      await tester.tap(find.byTooltip('Deselect all'));
      await tester.pumpAndSettle();
      expect(find.text('Selected 0 comics'), findsOneWidget);
      await tester.tap(find.byTooltip('Select all'));
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(submitted.single, [first, second]);
      expect(find.text('Selected 2 comics'), findsOneWidget);

      appdata.settings['blockedWords'] = ['Hidden', 'Beta'];
      await tester.pumpAndSettle();
      expect(stillCurrent!(), isFalse);
      expect(find.text('Beta'), findsNothing);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(submitted.last, [first]);
      expect(find.byTooltip('Select comics'), findsOneWidget);

      await tester.tap(find.byTooltip('Select comics'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next').first);
      await tester.pumpAndSettle();
      expect(find.text('Gamma'), findsOneWidget);
      expect(find.byTooltip('Add to favorites'), findsNothing);
      expect(find.byTooltip('Select comics'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'shared selection results track append, removal, rules and refresh',
    (tester) async {
      _prepareSelection('continuous');
      final key = GlobalKey<ComicListState>();
      final duplicate = _result('Duplicate');
      final removed = _result('Remove');
      final first = [
        _result('Hidden first'),
        duplicate,
        removed,
        for (var i = 0; i < 27; i++) _result('Result $i'),
      ];
      final second = [_result('Hidden second'), _result('Duplicate')];
      var changedQuery = false;
      await tester.pumpWidget(
        _selectionHost(
          ComicList(
            key: key,
            loadPage: (page) async => changedQuery
                ? Res([_result('New query')], subData: 1)
                : Res(page == 1 ? first : second, subData: 2),
            buildFavoriteSelectionLeading: _selectionEntry,
          ),
          Brightness.light,
        ),
      );
      await tester.pump();
      await tester.pump();
      final grid = find.byType(SliverGridComics);
      final notice = find.byType(KeywordHiddenNotice);
      SliverGridComicsState current() =>
          tester.state<SliverGridComicsState>(grid);
      KeywordHiddenNotice hidden() =>
          tester.widget<KeywordHiddenNotice>(notice);
      expect(current().comics, hasLength(29));
      expect(hidden().count, 1);
      final hero = current().heroIDs.first;
      tester.widget<SliverGridComics>(grid).onLastItemBuild!();
      await tester.idle();
      await tester.pump();
      expect(current().comics, hasLength(30));
      expect(hidden().count, 2);
      expect(hidden().comics(), [...first, ...second]);
      final other = current().heroIDs.last;
      expect(current().heroIDs.first, hero);
      expect(other, isNot(hero));
      key.currentState!.remove(removed);
      await tester.pump();
      expect(current().comics, hasLength(29));
      expect(current().heroIDs.first, hero);
      expect(current().heroIDs.last, other);
      expect(hidden().comics(), isNot(contains(removed)));
      appdata.settings['blockedWords'] = ['Duplicate'];
      await tester.pump();
      expect(hidden().count, 2);
      expect(
        current().comics.map((c) => c.title),
        containsAll(['Hidden first', 'Hidden second']),
      );
      expect(
        current().comics.map((c) => c.title),
        isNot(contains('Duplicate')),
      );
      await tester.tap(find.byTooltip('Select comics'));
      await tester.pump();
      await tester.tap(find.byTooltip('Select all'));
      await tester.pump();
      expect(find.text('Selected 29 comics'), findsOneWidget);
      changedQuery = true;
      key.currentState!.refresh();
      await tester.pumpAndSettle();
      expect(current().comics.single.title, 'New query');
      expect(notice, findsNothing);
      expect(find.byTooltip('Select comics'), findsOneWidget);
    },
  );

  testWidgets('continuous selection does not select results loaded later', (
    tester,
  ) async {
    _prepareSelection('continuous');
    final first = _result('Alpha');
    final nextPage = Completer<Res<List<Comic>>>();
    await tester.pumpWidget(
      _selectionHost(
        ComicList(
          loadPage: (page) => page == 1
              ? Future.value(Res([first], subData: 2))
              : nextPage.future,
          buildFavoriteSelectionLeading: _selectionEntry,
        ),
        Brightness.light,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byTooltip('Select comics'));
    await tester.pump();
    await tester.tap(find.byTooltip('Select all'));
    await tester.pump();
    expect(find.text('Selected 1 comics'), findsOneWidget);

    nextPage.complete(Res([_result('Beta')], subData: 2));
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Selected 1 comics'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
