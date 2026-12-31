import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:venera_next/components/image.dart';
import 'package:venera_next/components/mobile_search_route.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_details/comic_page.dart';
import 'package:venera_next/features/comic_details/cover_viewer.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/features/comic_widgets/comic_tile.dart';
import 'package:venera_next/features/comic_widgets/keyword_hidden_notice.dart';
import 'package:venera_next/features/discovery/category_comics_page.dart';
import 'package:venera_next/features/favorites/favorites_manager.dart';
import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/history/history_scope.dart';
import 'package:venera_next/features/search/search_result_page.dart';
import 'package:venera_next/foundation/app_page_route.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/routing/app_navigation.dart';

class _Routes extends NavigatorObserver {
  final pushed = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
  }
}

const _tags = {
  'tag': ['Sample tag'],
  'author': ['Sample author'],
  'category': ['Sample category'],
  'listing': ['Sample listing'],
  'views': ['500'],
};

class _TagSource extends Fake implements ComicSource {
  _TagSource({this.cover = '', this.tags = _tags});

  final String cover;
  final Map<String, List<String>> tags;

  @override
  String get key => 'tags';
  @override
  String get name => 'Test source';
  @override
  CategoryData get categoryData => const CategoryData(
    title: 'Categories',
    categories: [],
    enableRankingPage: false,
    key: 'tags-categories',
  );
  @override
  FavoriteData? get favoriteData => null;
  @override
  CommentsLoader? get commentsLoader => null;
  @override
  ComicThumbnailLoader? get loadComicThumbnail => null;
  @override
  Map<String, Map<String, String>>? get translations => null;
  @override
  bool get enableTagsTranslate => false;
  @override
  LoadComicFunc get loadComicInfo =>
      (id) async => Res(
        ComicDetails.fromJson({
          'title': 'Comic details',
          'cover': cover,
          'sourceKey': key,
          'comicId': id,
          'tags': tags,
          'recommend': [
            {'title': 'Suggested comic', 'cover': '', 'id': 'suggested'},
          ],
        }),
      );
  @override
  HandleClickTagEvent get handleClickTagEvent =>
      (namespace, tag) => namespace == 'listing'
      ? PageJumpTarget(key, 'category', {
          'category': tag,
          'options': ['all'],
          'param': 'sort',
        })
      : PageJumpTarget(key, 'search', {
          'text': '$namespace:$tag',
          'options': ['all'],
        });
}

class _Favorites extends Fake
    with ChangeNotifier
    implements LocalFavoritesManager {
  @override
  bool isExist(String id, ComicType type) => false;
  @override
  bool hasNewUpdate(String id, ComicType type) => false;
  @override
  bool isInReadLater(String id, ComicType type) => false;
}

class _History extends Fake implements HistoryManager {
  @override
  History? find(String id, ComicType type) => null;
}

void main() {
  testWidgets('scroll controls change without rebuilding the detail body', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final source = _TagSource(
      tags: {'tag': List.generate(60, (i) => 'Tag $i')},
    );
    final favorites = _Favorites();
    configureComicSourceRegistry(
      all: () => [source],
      find: (key) => key == source.key ? source : null,
      fromIntKey: (_) => null,
      isEmpty: () => false,
    );
    addTearDown(() {
      configureComicSourceRegistry(
        all: () => [],
        find: (_) => null,
        fromIntKey: (_) => null,
        isEmpty: () => true,
      );
      favorites.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (_, child) => MobileUiTheme(
          glass: 'off',
          child: FavoritesScope(
            manager: favorites,
            child: HistoryScope(manager: _History(), child: child!),
          ),
        ),
        home: const ComicPage(id: 'book', sourceKey: 'tags'),
      ),
    );
    await tester.pumpAndSettle();
    final title = find.widgetWithText(AnimatedOpacity, 'Comic details');
    final top = find.byType(FloatingActionButton);
    final view = find.byType(CustomScrollView).first;
    final body = tester.widget<CustomScrollView>(view);
    final scroll = body.controller!;
    expect(top, findsNothing);
    for (final offset in [40.0, 130.0, 50.0]) {
      scroll.jumpTo(offset);
      await tester.pumpAndSettle();
      expect(top, findsOneWidget);
      expect(
        tester.widget<AnimatedOpacity>(title).opacity,
        offset > 100 ? 1 : 0,
      );
      expect(tester.widget<CustomScrollView>(view), same(body));
    }
    await tester.tap(top);
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(top, findsNothing);
    expect(tester.widget<CustomScrollView>(view), same(body));
  });

  testWidgets(
    'list cover remains the detail and preview image after metadata loads',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('detail-cover-');
      addTearDown(() => directory.deleteSync(recursive: true));
      String coverFile(String name) {
        final file = File('${directory.path}/$name.png');
        file.writeAsBytesSync(img.encodePng(img.Image(width: 4, height: 6)));
        return file.uri.toString();
      }

      final comic = Comic(
        'List comic',
        coverFile('list'),
        'book',
        null,
        null,
        '',
        'tags',
        null,
        null,
      );
      final source = _TagSource(cover: coverFile('details'));
      final favorites = _Favorites();
      final listImage = CachedImageProvider(
        comic.cover,
        sourceKey: source.key,
        cid: comic.id,
      );
      configureComicSourceRegistry(
        all: () => [source],
        find: (key) => key == source.key ? source : null,
        fromIntKey: (_) => null,
        isEmpty: () => false,
      );
      configureComicWidgets(
        comicPageBuilder:
            ({required id, required sourceKey, cover, title, heroID}) =>
                ComicPage(
                  id: id,
                  sourceKey: sourceKey,
                  cover: cover,
                  title: title,
                  heroID: heroID,
                ),
        tileImageProviderResolver: (item) => item.id == comic.id
            ? FileImage(File.fromUri(Uri.parse(comic.cover)))
            : null,
      );
      addTearDown(() {
        configureComicWidgets();
        configureComicSourceRegistry(
          all: () => [],
          find: (_) => null,
          fromIntKey: (_) => null,
          isEmpty: () => true,
        );
        favorites.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => FavoritesScope(
            manager: favorites,
            child: HistoryScope(manager: _History(), child: child!),
          ),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 140,
              child: ComicTile(comic: comic, heroID: 77),
            ),
          ),
        ),
      );
      await tester.tap(find.text('List comic'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(SelectableText, 'Comic details'),
        findsOneWidget,
      );
      final cover = find.byWidgetPredicate(
        (widget) => widget is AnimatedImage && widget.image == listImage,
      );
      expect(cover, findsOneWidget);
      final pixels = find.descendant(
        of: cover,
        matching: find.byType(RawImage),
      );
      for (
        var attempt = 0;
        attempt < 40 && pixels.evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(pixels, findsOneWidget);
      await tester.tap(cover);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester
            .widget<ComicCoverViewer>(find.byType(ComicCoverViewer))
            .imageProvider,
        listImage,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (mobile, review) in const [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'detail author, category and tags use the visible navigator: review=$review phone=$mobile',
      (tester) async {
        if (mobile) {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(390, 844);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
        }
        final oldMain = appNavigation.mainNavigatorKey;
        final oldLanguage = appdata.settings['language'];
        final oldWords = appdata.settings['blockedWords'];
        final oldAuthors = appdata.settings['blockedAuthors'];
        appdata.settings['language'] = 'en-US';
        appdata.settings['blockedWords'] = ['Blocked'];
        appdata.settings['blockedAuthors'] = <String>[];
        final root = GlobalKey<NavigatorState>();
        final main = GlobalKey<NavigatorState>();
        final rootRoutes = _Routes();
        final mainRoutes = _Routes();
        final opened = <String>[];
        final source = _TagSource();
        final favorites = _Favorites();
        final history = _History();
        configureComicSourceRegistry(
          all: () => [source],
          find: (key) => key == source.key ? source : null,
          fromIntKey: (_) => null,
          isEmpty: () => false,
        );
        appNavigation.mainNavigatorKey = main;
        addTearDown(() {
          appNavigation.mainNavigatorKey = oldMain;
          appdata.settings['language'] = oldLanguage;
          appdata.settings['blockedWords'] = oldWords;
          appdata.settings['blockedAuthors'] = oldAuthors;
          configureComicWidgets();
          configureComicSourceRegistry(
            all: () => [],
            find: (_) => null,
            fromIntKey: (_) => null,
            isEmpty: () => true,
          );
          favorites.dispose();
        });
        const comic = Comic(
          'Blocked comic',
          '',
          'book',
          null,
          null,
          '',
          'tags',
          null,
          null,
        );
        configureComicWidgets(
          comicPageBuilder:
              ({required id, required sourceKey, cover, title, heroID}) {
                opened.add(id);
                return ComicPage(id: id, sourceKey: sourceKey, heroID: heroID);
              },
          tileImageProviderResolver: (_) =>
              const AssetImage('assets/app_icon.png'),
        );
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: root,
            navigatorObservers: [rootRoutes],
            localizationsDelegates: const [MobileUiLocalizations.delegate],
            builder: (_, child) => FavoritesScope(
              manager: favorites,
              child: HistoryScope(
                manager: history,
                child: mobile
                    ? MobileUiTheme(glass: 'off', child: child!)
                    : child!,
              ),
            ),
            home: Navigator(
              key: main,
              observers: [mainRoutes],
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () {
                      if (review) {
                        showKeywordFilterReview(context, comics: () => [comic]);
                      } else {
                        openComicPage(
                          context: context,
                          id: comic.id,
                          sourceKey: comic.sourceKey,
                        );
                      }
                    },
                    child: const Text('Open comic'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open comic'));
        await tester.pumpAndSettle();
        if (review) {
          await tester.tap(
            find.descendant(
              of: find.byTooltip('Details'),
              matching: find.byType(InkWell),
            ),
          );
          await tester.pumpAndSettle();
        }
        final owner = review ? root : main;
        final routes = review ? rootRoutes : mainRoutes;
        if (mobile && !review) {
          final temp = Directory.systemTemp.createTempSync('tag-rule-');
          final previous = App.isInitialized
              ? App.dataPath
              : Directory.systemTemp.path;
          final rules = appdata.settings['blockedWordRules'];
          App.dataPath = temp.path;
          addTearDown(() {
            App.dataPath = previous;
            appdata.settings['blockedWordRules'] = rules;
            temp.deleteSync(recursive: true);
          });
          for (var attempt = 0; attempt < 2; attempt++) {
            await tester.longPress(find.text('Sample tag'));
            await tester.pumpAndSettle();
            expect(find.text('Copy'), findsOneWidget);
            await tester.runAsync(() async {
              await tester.tap(find.text('Block'));
              await appdata.saveData(false);
            });
            await tester.pumpAndSettle();
          }
          expect(appdata.settings['blockedWords'], ['Blocked', 'Sample tag']);
          expect(
            appdata.settings['blockedWordRules']['Sample tag'],
            'exactTag:sensitive',
          );
          for (final action in ['Block', 'Unblock']) {
            await tester.longPress(find.text('Sample author'));
            await tester.pumpAndSettle();
            expect(find.text(action), findsOneWidget);
            expect(find.text('Favorite author'), findsOneWidget);
            await tester.runAsync(() async {
              await tester.tap(find.text(action));
              await appdata.saveData(false);
            });
            await tester.pumpAndSettle();
            final expected = [if (action == 'Block') 'Sample author'];
            expect(appdata.settings['blockedAuthors'], expected);
            final saved = jsonDecode(
              File('${temp.path}/appdata.json').readAsStringSync(),
            )['settings'];
            expect(saved['blockedAuthors'], expected);
            expect(saved['blockedWords'], ['Blocked', 'Sample tag']);
            expect(saved['blockedWordRules'], {
              'Sample tag': 'exactTag:sensitive',
            });
          }
        }
        final parentPushes = review
            ? mainRoutes.pushed.length
            : rootRoutes.pushed.length;
        final details = find.byType(ComicPage);
        final readonly = find.ancestor(
          of: find.text('500'),
          matching: find.byType(MobileSearchAnchor),
        );
        expect(find.text('500'), findsOneWidget);
        expect(readonly, findsNothing);
        for (final namespace in ['tag', 'author', 'category', 'listing']) {
          final label = _tags[namespace]!.single;
          final tag = find.text(label);
          final trigger = find.ancestor(
            of: tag,
            matching: find.byType(MobileSearchAnchor),
          );
          expect(trigger, findsOneWidget);
          if (mobile) {
            final entry = tester.widget<MobileSearchAnchor>(trigger);
            expect(entry.cornerRadius, 12);
            expect(
              entry.sourceColor,
              Theme.of(tester.element(trigger)).colorScheme.surfaceContainerLow,
            );
          }
          final pushes = routes.pushed.length;
          await tester.tap(tag);
          expect(routes.pushed.length, pushes + 1);
          final route = routes.pushed.last;
          expect(route.navigator, same(owner.currentState));
          expect(route, isA<AppPageRoute>());
          final pageRoute = route as AppPageRoute;
          expect(
            pageRoute.transitionDuration.inMilliseconds,
            mobile ? 500 : 300,
          );
          if (mobile) {
            expect(pageRoute.reverseTransitionDuration.inMilliseconds, 340);
          }
          // Inspect the destination before mounting its source services.
          final destination = pageRoute.builder(tester.element(details));
          if (namespace == 'listing') {
            final category = destination as CategoryComicsPage;
            expect(category.category, label);
            expect(category.categoryKey, 'tags-categories');
            expect(category.options, ['all']);
            expect(category.param, 'sort');
          } else {
            final search = destination as SearchResultPage;
            expect(search.text, '$namespace:$label');
            expect(search.sourceKey, 'tags');
            expect(search.options, ['all']);
          }
          expect(
            review ? mainRoutes.pushed.length : rootRoutes.pushed.length,
            parentPushes,
          );
          owner.currentState!.removeRoute(route);
          await tester.pumpAndSettle();
          expect(details, findsOneWidget);
        }
        final detailPushes = routes.pushed.length;
        final suggested = find.text('Suggested comic');
        await tester.scrollUntilVisible(
          suggested,
          160,
          scrollable: find
              .descendant(of: details, matching: find.byType(Scrollable))
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(suggested);
        await tester.pumpAndSettle();
        expect(routes.pushed.length, detailPushes + 1);
        expect(opened.last, 'suggested');
        expect(
          review ? mainRoutes.pushed.length : rootRoutes.pushed.length,
          parentPushes,
        );
        owner.currentState!.pop();
        await tester.pumpAndSettle();
        owner.currentState!.pop();
        await tester.pumpAndSettle();
        expect(
          find.text(review ? 'Keyword filter reasons' : 'Open comic'),
          findsOneWidget,
        );
        expect(main.currentState!.canPop(), isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
