import 'dart:async';
import 'dart:convert';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/network/request_scope.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/app_dialog.dart';
import 'package:venera_next/components/mobile_dock_inset.dart';
import 'package:venera_next/components/mobile_global_search_bar.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/comic_widgets/comic_tile.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/features/history/history_model.dart';
import 'package:venera_next/features/history/history_page.dart';
import 'package:venera_next/features/history/history_paging.dart';
import 'package:venera_next/features/search/search.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/res.dart';

const _author = 'An Author With a Long Name';

class _SearchSource extends Fake implements ComicSource {
  _SearchSource(this.enableTagsSuggestions, this.fixturePage);
  final SearchPageData? fixturePage;

  @override
  String get key => 'fixture';

  @override
  String get name => 'Fixture source';

  @override
  RegExp? get idMatcher => null;

  @override
  bool get enableTagsTranslate => false;

  @override
  final bool enableTagsSuggestions;

  @override
  SearchPageData get searchPageData =>
      fixturePage ??
      SearchPageData(
        null,
        (_, _, _) async => Res([
          for (var i = 0; i < 8; i++)
            Comic(
              'Result ${i + 1}',
              '',
              '$i',
              i == 1 ? _author : null,
              null,
              '',
              key,
              null,
              null,
            ),
        ], subData: 1),
        null,
      );
}

class _History extends HistoryManager {
  _History() : super.create();

  @override
  Future<HistoryPageResult> getPage({
    HistoryCursor? cursor,
    int limit = 60,
    String query = '',
  }) async => HistoryPageResult([
    for (var index = 0; index < 8; index++)
      History(
        id: '$index',
        type: ComicType.local,
        title: 'History ${index + 1}',
        subtitle: index == 1 ? _author : '',
        cover: '',
        time: DateTime(2026),
        ep: 1,
        page: 1,
        readEpisode: const {},
        maxPage: 4,
        readDurationMs: 0,
      ),
  ]);
}

void _configureSource({bool suggestions = false, SearchPageData? data}) {
  final source = _SearchSource(suggestions, data);
  configureComicSourceRegistry(
    all: () => [source],
    find: (key) => key == source.key ? source : null,
    fromIntKey: (_) => null,
    isEmpty: () => false,
  );
  addTearDown(
    () => configureComicSourceRegistry(
      all: () => [],
      find: (_) => null,
      fromIntKey: (_) => null,
      isEmpty: () => true,
    ),
  );
}

Future<void> _mount(
  WidgetTester tester,
  Widget page, {
  required Size size,
  double keyboard = 0,
  double dock = 0,
  double textScale = 1,
  bool settle = true,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      localizationsDelegates: const [MobileUiLocalizations.delegate],
      theme: ThemeData(platform: TargetPlatform.android),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: EdgeInsets.fromLTRB(14, 24, 12, keyboard == 0 ? 20 : 0),
          viewPadding: const EdgeInsets.fromLTRB(14, 24, 12, 20),
          viewInsets: EdgeInsets.only(bottom: keyboard),
          textScaler: TextScaler.linear(textScale),
        ),
        child: MobileUiTheme(glass: 'off', child: child!),
      ),
      home: Scaffold(
        body: MobileDockInset(clearance: dock, child: page),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  final deadline = Stopwatch()..start();
  while (!ready() && deadline.elapsed.inSeconds < 5) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  expect(ready(), isTrue);
}

Future<void> _finishWrites(WidgetTester tester) async {
  var done = false;
  final barrier = AppDataOperations.instance
      .run(() {})
      .then((_) => done = true);
  await _waitFor(tester, () => done);
  await barrier;
}

void main() {
  setUpAll(() => App.dataPath = App.cachePath = Directory.systemTemp.path);
  late Directory directory;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('mobile-search-results-');
    final oldPath = App.dataPath;
    final values = <String, Object>{
      'language': 'en-US',
      'searchSources': ['fixture'],
      'defaultSearchTarget': 'fixture',
      'comicDisplayMode': 'detailed',
      'comicTileScale': 1,
      'comicListDisplayMode': 'continuous',
      'blockedAuthors': <String>[],
      'blockedWords': <String>[],
      'blockedWordRules': <String, String>{},
      'disableSyncFields': '',
    };
    final oldValues = {
      for (final key in values.keys) key: appdata.settings[key],
    };
    final previousHistory = List.of(appdata.searchHistory);
    App.dataPath = directory.path;
    values.forEach((key, value) => appdata.settings[key] = value);
    configureComicWidgets(
      tileImageProviderResolver: (_) => const AssetImage('assets/app_icon.png'),
    );
    addTearDown(() {
      App.dataPath = oldPath;
      appdata.searchHistory = previousHistory;
      oldValues.forEach((key, value) => appdata.settings[key] = value);
      configureComicWidgets();
      directory.deleteSync(recursive: true);
    });
  });

  for (final (width, mode) in [(390.0, 'continuous'), (1024.0, 'paging')]) {
    testWidgets('search keeps filters and single-item actions at $width', (
      tester,
    ) async {
      _configureSource();
      appdata.settings['comicListDisplayMode'] = mode;
      await _mount(
        tester,
        const SearchResultPage(text: 'fixture', sourceKey: 'fixture'),
        size: Size(width, 844),
      );
      expect(find.byTooltip('Select comics'), findsNothing);
      expect(find.byIcon(Icons.checklist), findsNothing);
      expect(find.byIcon(Icons.tune), findsOneWidget);
      await tester.longPress(find.byType(ComicTile).first);
      await tester.pumpAndSettle();
      expect(find.text('Add to favorites'), findsOneWidget);
      expect(find.text('Select all'), findsNothing);
      expect(find.byIcon(Icons.select_all), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _finishWrites(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final mode in ['detailed', 'brief', 'gallery']) {
    testWidgets('Prism follows two points on a $mode result', (tester) async {
      _configureSource();
      appdata.settings['comicDisplayMode'] = mode;
      await _mount(
        tester,
        const SearchResultPage(text: 'fixture', sourceKey: 'fixture'),
        size: const Size(590, 800),
      );
      final tile = find.byWidgetPredicate(
        (widget) => widget is ComicTile && widget.comic.id == '0',
      );
      final bounds = tester.getRect(tile);
      for (final point in [
        bounds.topLeft + const Offset(22, 20),
        bounds.topLeft + const Offset(72, 46),
      ]) {
        await tester.longPressAt(point);
        await tester.pumpAndSettle();
        final menu = find
            .ancestor(
              of: find.text('Copy Title'),
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        expect(tester.getTopLeft(menu), point);
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        navigator.pop();
        await tester.pumpAndSettle();
      }
      await _finishWrites(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final history in [false, true]) {
    testWidgets(
      'bottom comic long press can block its author in ${history ? 'history' : 'source results'}',
      (tester) async {
        final manager = history ? _History() : null;
        if (manager != null) addTearDown(manager.dispose);
        if (!history) _configureSource();
        final size = history ? const Size(580, 380) : const Size(360, 435);
        final keyboard = history ? 0.0 : 132.0;
        final dock = history ? 73.0 : 0.0;
        await _mount(
          tester,
          history
              ? HistoryPage(manager: manager)
              : const SearchResultPage(text: 'fixture', sourceKey: 'fixture'),
          size: size,
          keyboard: keyboard,
          dock: dock,
          textScale: 1.8,
        );
        final availableBottom = size.height - math.max(dock, keyboard);
        final tile = find.byWidgetPredicate(
          (widget) => widget is ComicTile && widget.comic.id == '1',
        );
        expect(tile, findsOneWidget);
        final bounds = tester.getRect(tile);
        final y = math.min(bounds.bottom, availableBottom) - 18;
        expect(y, greaterThan(bounds.top + 8));
        final press = Offset(bounds.center.dx, y);
        await tester.longPressAt(press);
        await tester.pumpAndSettle();

        final author = find.text('Author: $_author');
        expect(author, findsOneWidget);
        final scroller = find
            .ancestor(of: author, matching: find.byType(SingleChildScrollView))
            .first;
        final menu = tester.getRect(scroller);
        expect(menu.bottom, lessThanOrEqualTo(availableBottom - 8 + .01));
        expect(
          menu.bottom,
          closeTo(math.min(press.dy, availableBottom - 8), .01),
        );
        expect(menu.width, greaterThan(242));
        expect(
          find.ancestor(of: scroller, matching: find.byType(Scrollbar)),
          findsOneWidget,
        );
        bool wholeActionVisible() {
          final bounds = tester.getRect(author);
          return menu.intersect(bounds).height >= bounds.height - .01;
        }

        for (var swipe = 0; swipe < 5 && !wholeActionVisible(); swipe++) {
          await tester.drag(scroller, Offset(0, -menu.height * .65));
          await tester.pumpAndSettle();
        }
        expect(wholeActionVisible(), isTrue);
        await tester.tap(author);
        await tester.pumpAndSettle();
        expect(author, findsNothing);
        await _finishWrites(tester);
        expect(appdata.settings['blockedAuthors'], [_author]);
        final saved = jsonDecode(
          File('${directory.path}/appdata.json').readAsStringSync(),
        );
        expect(saved['settings']['blockedAuthors'], [_author]);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'source result starts below the bar and can be tapped through its gap',
    (tester) async {
      _configureSource();
      final opened = <String>[];
      configureComicWidgets(
        tileImageProviderResolver: (_) =>
            const AssetImage('assets/app_icon.png'),
        comicPageBuilder:
            ({required id, required sourceKey, cover, title, heroID}) {
              opened.add(id);
              return const Scaffold(body: Text('Comic details'));
            },
      );
      await _mount(
        tester,
        const SearchResultPage(text: 'entry', sourceKey: 'fixture'),
        size: const Size(390, 844),
        textScale: 2.2,
      );
      final bar = find.byType(MobileGlobalSearchBar);
      final field = find.byKey(const ValueKey('mobile-global-search-field'));
      final first = find.byType(ComicTile).first;
      final barBounds = tester.getRect(bar);
      expect(tester.getTopLeft(find.byType(EditableText)).dy, greaterThan(24));
      expect(tester.getRect(field).left, greaterThan(14));
      expect(tester.getRect(field).right, lessThan(390 - 12));
      expect(tester.getRect(first).top, greaterThanOrEqualTo(barBounds.bottom));
      await tester.tap(find.text('Result 1'));
      await tester.pumpAndSettle();
      expect(opened, ['0']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(75);
      await tester.pumpAndSettle();
      expect(tester.getRect(bar), barBounds);
      final gap = Offset(6, barBounds.bottom - 10);
      expect(tester.getRect(first).contains(gap), isTrue);
      await tester.tapAt(gap);
      await tester.pumpAndSettle();
      expect(opened, ['0', '0']);
      await _finishWrites(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'source suggestions align below the scaled field and above the keyboard',
    (tester) async {
      _configureSource(suggestions: true);
      await tester.runAsync(TagsTranslation.readData);
      await _mount(
        tester,
        const SearchResultPage(text: 'initial', sourceKey: 'fixture'),
        size: const Size(390, 620),
        keyboard: 184,
        textScale: 2.2,
      );
      await tester.enterText(find.byType(EditableText), 'big breasts');
      await tester.pumpAndSettle();
      final panel = find.byType(MobileFloatingSurface);
      expect(panel, findsOneWidget);
      expect(
        tester.getRect(panel).top,
        closeTo(tester.getRect(find.byType(MobileGlobalSearchBar)).bottom, .01),
      );
      expect(tester.getRect(panel).bottom, closeTo(620 - 184 - 8, .01));
      final navigator = Navigator.of(
        tester.element(find.byType(SearchResultPage)),
      );
      await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(find.byType(SearchResultPage), findsOneWidget);
      await _finishWrites(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'aggregate uses the same live word and author filters without refetching',
    (tester) async {
      var calls = 0;
      _configureSource(
        data: SearchPageData(null, null, (query, cursor, options) async {
          calls++;
          expect(cursor, isNull);
          return const Res([
            Comic('RED item', '', '1', null, null, '', 'fixture', null, null),
            Comic(
              'credited',
              '',
              '2',
              null,
              ['artist: Painter'],
              '',
              'fixture',
              null,
              null,
            ),
            Comic('credit', '', '3', null, null, '', 'fixture', null, null),
          ]);
        }),
      );
      // Stale preferences can include removed or duplicate source keys.
      appdata.settings['searchSources'] = ['missing', 'fixture', 'fixture'];
      appdata.settings['blockedWords'] = ['red'];
      appdata.settings['blockedWordRules'] = {'red': 'wholeWord:insensitive'};
      appdata.settings['blockedAuthors'] = ['Painter'];
      await _mount(
        tester,
        const AggregatedSearchPage(keyword: 'query'),
        size: const Size(390, 844),
      );
      expect(find.text('RED item'), findsNothing);
      expect(find.text('credited'), findsNothing);
      expect(find.text('credit'), findsOneWidget);
      expect(
        find.textContaining('Hidden by keyword filters: 2'),
        findsOneWidget,
      );
      appdata.settings['blockedWords'] = <String>[];
      appdata.settings['blockedAuthors'] = <String>[];
      await tester.pumpAndSettle();
      expect(find.text('RED item'), findsOneWidget);
      expect(find.text('credited'), findsOneWidget);
      expect(find.textContaining('Hidden by keyword filters'), findsNothing);
      expect(calls, 1);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('aggregate retires requests on a new query and disposal', (
    tester,
  ) async {
    final requests = <RequestScope>[];
    final responses = <Completer<Res<List<Comic>>>>[];
    _configureSource(
      data: SearchPageData(null, (query, page, options) {
        requests.add(RequestScope.current!);
        responses.add(Completer<Res<List<Comic>>>());
        return responses.last.future;
      }, null),
    );
    await _mount(
      tester,
      const AggregatedSearchPage(keyword: 'first'),
      size: const Size(390, 844),
      settle: false,
    );
    expect(requests.single.isCancelled, isFalse);
    tester
        .widget<SliverSearchBar>(find.byType(SliverSearchBar))
        .controller
        .onSearch!('second');
    await tester.pump();
    expect(requests, hasLength(2));
    expect(requests.first.isCancelled, isTrue);
    expect(requests.last.isCancelled, isFalse);
    responses.first.complete(const Res.error('stale result'));
    await tester.pump();
    expect(find.text('stale result'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(requests.last.isCancelled, isTrue);
    responses.last.completeError(StateError('late'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final missing in [false, true]) {
    testWidgets('aggregate stops loading on source errors missing=$missing', (
      tester,
    ) async {
      _configureSource(
        data: SearchPageData(
          null,
          missing ? null : (_, _, _) async => throw 'fixture error',
          null,
        ),
      );
      await _mount(
        tester,
        const AggregatedSearchPage(keyword: 'query'),
        size: const Size(1100, 800),
      );
      expect(
        find.text(missing ? 'Unknown error' : 'fixture error'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'the global entry keeps keyboard handoff and opens aggregate results',
    (tester) async {
      _configureSource();
      appdata.settings['defaultSearchTarget'] = '_aggregated_';
      await _mount(
        tester,
        const CustomScrollView(slivers: [SearchEntry()]),
        size: const Size(390, 844),
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsOneWidget);
      final editor = find.byType(EditableText);
      expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
      await tester.enterText(editor, 'query');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.byType(AggregatedSearchPage), findsOneWidget);
      final source = find.text('Fixture source');
      expect(
        tester.getRect(source).top,
        greaterThanOrEqualTo(
          tester.getRect(find.byType(MobileGlobalSearchBar)).bottom,
        ),
      );
      await tester.tap(source);
      await tester.pumpAndSettle();
      expect(find.byType(SearchResultPage), findsOneWidget);
      expect(find.text('Result 1'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AggregatedSearchPage), findsOneWidget);
      await _finishWrites(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
