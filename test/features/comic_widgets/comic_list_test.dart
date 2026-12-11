import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/menu.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/res.dart';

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

void main() {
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

  testWidgets('ComicList stores mutable page data from unmodifiable results', (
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
