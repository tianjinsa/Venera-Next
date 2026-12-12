import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:venera_next/components/gesture.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/mobile_content_surface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/favorites/favorites.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/translations.dart';

FavoriteItem _comic(String id, {ComicType type = ComicType.local}) =>
    FavoriteItem(
      id: id,
      name: 'Comic $id',
      coverPath: '',
      author: '',
      type: type,
      tags: [],
    );

void main() {
  late Directory root;
  late LocalFavoritesManager manager;
  late Map<String, dynamic> settings;
  setUp(() async {
    settings = Map<String, dynamic>.from(appdata.toJson()['settings'] as Map);
    root = Directory.systemTemp.createTempSync('read-later-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    _favoritesOwner = null;
    appdata.settings['readLaterFolder'] = null;
    manager = _favoritesForView();
    await manager.init();
  });
  tearDown(() async {
    await manager.debugWaitForHashedIdsRefresh();
    await appdata.saveData(false);
    manager.close();
    _favoritesOwner = null;
    for (final entry in settings.entries) {
      appdata.settings[entry.key] = entry.value;
    }
    root.deleteSync(recursive: true);
  });

  test(
    'read later keeps quick favorites independent and uses comic identity',
    () async {
      final quick = appdata.settings['quickFavorite'];
      await manager.setReadLater(_comic('1'), included: true);
      await manager.setReadLater(_comic('1'), included: true);
      await manager.setReadLater(
        _comic('1', type: const ComicType(17)),
        included: true,
      );
      expect(manager.getReadLaterComics(), hasLength(2));
      expect(appdata.settings['quickFavorite'], quick);
      await manager.setReadLater(_comic('1'), included: false);
      expect(manager.isInReadLater('1', ComicType.local), isFalse);
      expect(manager.isInReadLater('1', const ComicType(17)), isTrue);
    },
  );

  test(
    'collisions, rename, deletion and recreation preserve user folders',
    () async {
      await manager.createFolder('Later');
      await manager.addComic('Later', _comic('1'));
      expect(manager.isInReadLater('1', ComicType.local), isFalse);
      await manager.setReadLater(_comic('1'), included: true);
      await manager.setReadLater(_comic('1'), included: false);
      expect(manager.isExist('1', ComicType.local), isTrue);
      await manager.setReadLater(_comic('1'), included: true);
      await manager.rename('Later', 'My queue');
      await manager.deleteFolder('My queue');
      expect(manager.isInReadLater('1', ComicType.local), isTrue);
      await manager.createFolder('Later');
      expect(manager.count('Later'), 0);
      expect(manager.isExist('1', ComicType.local), isFalse);
    },
  );

  test(
    'reading preserves queue membership and order; queue survives reload',
    () async {
      await manager.setReadLater(_comic('1'), included: true);
      await manager.setReadLater(_comic('2'), included: true);
      appdata.settings['moveFavoriteAfterRead'] = 'start';
      await manager.onRead('1', ComicType.local);
      expect(manager.getReadLaterComics().map((c) => c.id), ['2', '1']);
      final saved = {
        'settings': Map<String, dynamic>.from(
          appdata.toJson()['settings'] as Map,
        ),
      };
      await manager.debugWaitForHashedIdsRefresh();
      manager.close();
      _favoritesOwner = null;
      appdata.settings['readLaterFolder'] = null;
      manager = _favoritesForView();
      await manager.init();
      await appdata.syncData(saved);
      expect(manager.readLaterCount, 2);
      expect(manager.getReadLaterComics(limit: 1).single.id, '2');
    },
  );

  for (final adding in [true, false]) {
    test(
      'queue change ($adding) bypasses tracking and survives clearing favorites',
      () async {
        await manager.createFolder('tracked');
        await manager.prepareTableForFollowUpdates('tracked');
        appdata.settings['followUpdatesFolder'] = 'tracked';
        appdata.settings['readLaterFolder'] = 'tracked';
        await manager.addComic('tracked', _comic('1'));
        await manager.setReadLater(_comic('2'), included: true);
        if (!adding) await manager.setReadLater(_comic('1'), included: true);
        var called = false;
        registerFollowUpdatesChangeListener(() => called = true);
        try {
          expect(
            await manager.setReadLater(_comic('1'), included: adding),
            isTrue,
          );
          expect(called, isFalse);
          expect(manager.getFolderComics('tracked'), [_comic('1')]);
        } finally {
          registerFollowUpdatesChangeListener(null);
        }
        await manager.clearAll();
        expect(manager.getReadLaterComics().map((e) => e.id), [
          if (adding) '1',
          '2',
        ]);
        expect(manager.totalComics, 0);
      },
    );
  }

  testWidgets('summary updates and detail action toggles queue membership', (
    tester,
  ) async {
    await tester.pumpWidget(
      _libraryView(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                const ReadLaterSummary(),
                SliverToBoxAdapter(child: ReadLaterButton(comic: _comic('1'))),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Read later · 0'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Read later'));
      await appdata.saveData(false);
    });
    await tester.pump();
    expect(find.text('Read later · 1'), findsOneWidget);
    expect(find.text('Remove from read later'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Remove from read later'));
      await appdata.saveData(false);
      await manager.debugWaitForHashedIdsRefresh();
    });
    await tester.pump();
    expect(find.text('Read later · 0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'mobile read later press paints the card and horizontal drag cancels navigation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        for (var i = 0; i < 6; i++) {
          await manager.setReadLater(_comic('$i'), included: true);
        }
      });
      final key = GlobalKey();
      await tester.pumpWidget(
        _libraryView(
          MaterialApp(
            localizationsDelegates: const [MobileUiLocalizations.delegate],
            theme: ThemeData(
              highlightColor: Colors.red,
              splashFactory: NoSplash.splashFactory,
            ),
            builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
            home: Scaffold(
              body: RepaintBoundary(
                key: key,
                child: const CustomScrollView(slivers: [ReadLaterSummary()]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final header = find.text('Read later · 6');
      final ink = find.ancestor(
        of: header,
        matching: find.byType(ClickInkWell),
      );
      final rect = tester.getRect(ink);
      final shape = tester.widget<ClickInkWell>(ink).customBorder;
      expect(
        shape,
        MobileContentSurface.inkShapeOf(
          tester.element(ink),
          MobileContentStyle.summary,
        ),
      );
      expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNull);
      final sample = rect.bottomRight - const Offset(42, 4);
      Future<int?> pixel() => tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final point = boundary.globalToLocal(sample);
          return bytes.getUint32(
            (point.dy.floor() * image.width + point.dx.floor()) * 4,
          );
        } finally {
          image.dispose();
        }
      });
      final normal = await pixel();
      final press = await tester.startGesture(tester.getCenter(header));
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump(const Duration(milliseconds: 200));
      expect(await pixel(), isNot(normal));
      await press.up();
      await tester.pumpAndSettle();
      expect(find.byType(ReadLaterPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await pixel(), normal);
      final strip = find.byType(ListView);
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: strip, matching: find.byType(Scrollable)),
      );
      await tester.drag(strip, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(scroll.position.pixels, greaterThan(0));
      expect(find.byType(ReadLaterPage), findsNothing);
      expect(await pixel(), normal);
      configureComicWidgets(
        comicPageBuilder:
            ({required id, required sourceKey, cover, title, heroID}) =>
                Scaffold(body: Text('Opened comic $id')),
      );
      addTearDown(() => configureComicWidgets());
      final tile = find.byType(SimpleComicTile).hitTestable().first;
      final id = tester.widget<SimpleComicTile>(tile).comic.id;
      await tester.longPress(tile);
      await tester.pumpAndSettle();
      expect(find.text('Opened comic $id'), findsOneWidget);
      expect(find.byType(ReadLaterPage), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final size in [const Size(375, 667), const Size(1024, 768)]) {
    for (final language in ['en-US', 'zh-CN']) {
      testWidgets('read later fits $size in $language with large text', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        appdata.settings['language'] = language;
        await AppTranslation.init();
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _libraryView(
            MaterialApp(
              theme: ThemeData(
                colorSchemeSeed: Colors.indigo,
                useMaterial3: true,
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: RepaintBoundary(
                key: boundaryKey,
                child: Scaffold(
                  body: CustomScrollView(
                    slivers: [
                      const ReadLaterSummary(),
                      SliverToBoxAdapter(
                        child: ReadLaterButton(comic: _comic('1')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final output = Platform.environment['VENERA_ISSUE_QA_DIR'];
        if (output != null) {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            Directory(output).createSync(recursive: true);
            File(
              '$output/read-later-${size.width.toInt()}-$language.png',
            ).writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}

LocalFavoritesManager? _favoritesOwner;
LocalFavoritesManager _favoritesForView() =>
    _favoritesOwner ??= LocalFavoritesManager.independent();
Widget _libraryView(Widget child) {
  return FavoritesScope(manager: _favoritesForView(), child: child);
}
