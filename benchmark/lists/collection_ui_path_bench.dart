import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/features/favorites/favorite_models.dart';
import 'package:venera_next/features/favorites/favorites_manager.dart';
import 'package:venera_next/features/favorites/favorites_page.dart';
import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/features/favorites/local_favorites_page.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/history/history_repository.dart';
import 'package:venera_next/features/history/history_scope.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/opencc.dart';
import 'package:venera_next/foundation/sqlite_transaction.dart';

const _folder = 'Benchmark favorites';
const _type = ComicType(17);

class _ObservedHistory extends HistoryManager {
  _ObservedHistory() : super.create();

  int finds = 0;
  int fullReads = 0;
  int pageRows = 0;

  @override
  History? find(String id, ComicType type) {
    finds++;
    return super.find(id, type);
  }

  @override
  Future<HistoryPageResult> getPage({
    HistoryCursor? cursor,
    int limit = 60,
    String query = '',
  }) async {
    final result = await super.getPage(
      cursor: cursor,
      limit: limit,
      query: query,
    );
    pageRows += result.items.length;
    return result;
  }

  @override
  List<History> getAll() {
    fullReads++;
    return super.getAll();
  }
}

FavoriteItem _favorite(int index, {String? title}) => FavoriteItem(
  id: 'comic-$index',
  type: _type,
  name: title ?? 'Comic $index',
  author: 'Benchmark author',
  tags: const ['genre:action', 'lang:en'],
  coverPath: '',
);

History _history(int index, {required bool complete, bool update = false}) =>
    History.fromMap({
      'id': 'comic-$index',
      'type': _type.value,
      'title': 'Comic $index',
      'subtitle': '',
      'cover': '',
      'time': update
          ? DateTime.now().millisecondsSinceEpoch
          : 1700000000000 + index,
      'ep': 1,
      'page': complete ? 30 : 15,
      'max_page': 30,
      'readEpisode': List.generate(120, (i) => '${i + 1}'),
    });

class _Fixture {
  final manager = LocalFavoritesManager.independent();
  final history = _ObservedHistory();

  Widget host(Widget page) => FavoritesScope(
    manager: manager,
    child: HistoryScope(
      manager: history,
      child: MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        home: Scaffold(body: page),
      ),
    ),
  );
}

Future<_Fixture> _prepare(WidgetTester tester, int count) async {
  final root = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('lists-ui-bench-'),
  ))!;
  final dataPath = App.dataPath;
  final cachePath = App.cachePath;
  App.dataPath = root.path;
  App.cachePath = root.path;
  final settings = Map<String, dynamic>.from(
    appdata.toJson()['settings'] as Map,
  );
  final implicit = appdata.implicitData;
  appdata.settings['language'] = 'en-US';
  appdata.settings[FavoritePreferences.newFavoriteAddTo.key] = 'end';
  appdata.settings[KeywordPreferences.comics.key] = <String>[];
  appdata.settings['showFavoriteStatusOnTile'] = false;
  appdata.settings['showHistoryStatusOnTile'] = false;
  appdata.settings['showUpdateStatusOnTile'] = false;
  appdata.implicitData = {...implicit};
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1100, 780);
  final fixture = _Fixture();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await fixture.manager.closeAndWait();
      await fixture.history.closeAfterReads();
      await root.delete(recursive: true);
    });
    tester.view.reset();
    settings.forEach((key, value) => appdata.settings[key] = value);
    appdata.implicitData = implicit;
    App.dataPath = dataPath;
    App.cachePath = cachePath;
  });
  await tester.runAsync(() async {
    await OpenCC.init();
    await fixture.manager.init();
    await fixture.history.init();
    await fixture.manager.createFolder(_folder);
    await fixture.manager.addComics(_folder, List.generate(count, _favorite));
    final db = fixture.history.imageFavoritesDatabase;
    final repository = HistoryRepository(db);
    runSqliteTransaction(db, () {
      for (var i = 0; i < count; i++) {
        repository.writeProgress(_history(i, complete: i.isEven));
      }
    });
    fixture.history.notifyChanges();
  });
  return fixture;
}

Future<SliverGridComics> _waitGrid(
  WidgetTester tester,
  bool Function(SliverGridComics) ready,
) async {
  final timer = Stopwatch()..start();
  while (timer.elapsed < const Duration(seconds: 8)) {
    await tester.pump(const Duration(milliseconds: 8));
    final grid = tester
        .widgetList<SliverGridComics>(find.byType(SliverGridComics))
        .firstOrNull;
    if (grid != null && ready(grid)) return grid;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
  }
  fail('The measured grid did not publish its expected snapshot');
}

String _median(Iterable<int> values) {
  final ordered = values.toList()..sort();
  return (ordered[ordered.length ~/ 2] / 1000).toStringAsFixed(3);
}

Widget _local() => LocalFavoritesPage(
  folder: _folder,
  showFolders: () {},
  onFolderSelected: (_, _) {},
  updateFolderList: () {},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  App.dataPath = Directory.systemTemp.path;
  App.cachePath = Directory.systemTemp.path;

  testWidgets('mobile favorites tab return with unchanged folder', (
    tester,
  ) async {
    const count = 5000;
    final fixture = await _prepare(tester, count);
    tester.view.physicalSize = const Size(390, 844);
    appdata.implicitData['favoriteFolder'] = {
      'name': _folder,
      'isNetwork': false,
    };
    final visible = ValueNotifier(false);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      fixture.host(
        MobileUiTheme(
          glass: 'off',
          child: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (_, active, _) => active
                ? const FavoritesPage(key: PageStorageKey('favorites'))
                : const SizedBox(),
          ),
        ),
      ),
    );
    final opens = <int>[];
    final switches = <int>[];
    for (var run = 0; run < 6; run++) {
      final timer = Stopwatch()..start();
      visible.value = true;
      await tester.pump();
      final firstFrame = timer.elapsedMicroseconds;
      await _waitGrid(tester, (grid) => grid.comics.length == count);
      final duration = timer.elapsedMicroseconds;
      if (run == 0) {
        print('favorites initial first_us=$firstFrame grid_us=$duration');
      } else {
        switches.add(firstFrame);
        opens.add(duration);
      }
      visible.value = false;
      await tester.pump();
    }
    print(
      'favorites return first_ms=${_median(switches)} grid_ms=${_median(opens)}',
    );
  });

  testWidgets(
    'large real collections open and accept a single title or progress change',
    (tester) async {
      const count = 5000;
      final fixture = await _prepare(tester, count);
      final history = fixture.history;
      for (final filter in ['All', 'Completed']) {
        appdata.implicitData['local_favorites_read_filter'] = filter;
        final completed = filter == 'Completed';
        final open = <int>[];
        final update = <int>[];
        final openReads = <int>[];
        final updateReads = <int>[];
        final shared = <int>[];
        for (var run = 0; run < 6; run++) {
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(() async {
            if (completed) {
              await history.addHistory(_history(1, complete: false));
            } else {
              await fixture.manager.updateInfo(
                _folder,
                _favorite(0),
                generation: fixture.manager.connectionGeneration,
              );
            }
          });
          history.finds = 0;
          final timer = Stopwatch()..start();
          await tester.pumpWidget(fixture.host(_local()));
          final initial = await _waitGrid(
            tester,
            (grid) => grid.comics.length == (completed ? count ~/ 2 : count),
          );
          final opened = timer.elapsedMicroseconds;
          final reads = history.finds;
          final before = {for (final item in initial.comics) item.id: item};
          history.finds = 0;
          timer.reset();
          await tester.runAsync(() async {
            if (completed) {
              await history.addHistory(
                _history(1, complete: true, update: true),
              );
            } else {
              await fixture.manager.updateInfo(
                _folder,
                _favorite(0, title: 'Renamed comic'),
                generation: fixture.manager.connectionGeneration,
              );
            }
          });
          final current = await _waitGrid(
            tester,
            (grid) => completed
                ? grid.comics.length == count ~/ 2 + 1
                : grid.comics.any((item) => item.title == 'Renamed comic'),
          );
          final updated = timer.elapsedMicroseconds;
          if (run == 0) continue;
          open.add(opened);
          update.add(updated);
          openReads.add(reads);
          updateReads.add(history.finds);
          shared.add(
            current.comics
                .where((item) => identical(before[item.id], item))
                .length,
          );
        }
        print(
          'collection ui comics=$count filter=$filter '
          'open_ms=${_median(open)} update_ms=${_median(update)} '
          'open_history_finds=$openReads update_history_finds=$updateReads '
          'shared_item_instances=$shared',
        );
      }

      await tester.pumpWidget(const SizedBox());
      history.pageRows = 0;
      final stopwatch = Stopwatch()..start();
      await tester.pumpWidget(fixture.host(HistoryPage(manager: history)));
      await _waitGrid(tester, (grid) => grid.comics.isNotEmpty);
      final first = stopwatch.elapsedMicroseconds;
      final openRows = history.pageRows;
      stopwatch.reset();
      await tester.runAsync(
        () => history.addHistory(_history(3, complete: true, update: true)),
      );
      await _waitGrid(
        tester,
        (grid) => grid.comics.firstOrNull?.id == 'comic-3',
      );
      print(
        'history ui records=$count open_ms=${(first / 1000).toStringAsFixed(3)} '
        'notify_to_grid_ms=${(stopwatch.elapsedMicroseconds / 1000).toStringAsFixed(3)} '
        'open_rows=$openRows refresh_rows=${history.pageRows - openRows} full_reads=${history.fullReads}',
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
