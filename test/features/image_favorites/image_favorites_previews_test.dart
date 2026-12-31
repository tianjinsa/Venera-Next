import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/image.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/image_favorites/image_favorites_gallery_page.dart';
import 'package:venera_next/features/image_favorites/image_favorites_item.dart';

import '../../support/comic_image_fixture.dart';
import '../history/image_favorites_repository_test.dart' show comic;

class _Manager extends ChangeNotifier implements ImageFavoriteManager {
  ImageFavoritesComic? result;

  @override
  Future<ImageFavoritesComic?> find(String id, String sourceKey) async =>
      result;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'a reused list slot displays the current book and refreshed pages',
    (tester) async {
      final fixture = ComicImageFixture();
      addTearDown(fixture.dispose);
      final first = comic('one');
      final second = comic('two');
      final refreshed = comic('two');
      refreshed.images.single.page = 3;
      for (final book in [first, second, refreshed]) {
        fixture.cacheProvider(
          ImageFavoritesProvider(book.images.single, thumbnailWidth: 192),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(devicePixelRatio: 2),
              child: Scaffold(
                body: ImageFavoritesItem(
                  imageFavoritesComic: book,
                  multiSelectMode: false,
                  selectedImageFavorites: const {},
                  addSelected: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final provider =
            tester.widget<AnimatedImage>(find.byType(AnimatedImage)).image
                as ImageFavoritesProvider;
        expect(provider.thumbnailWidth, 192);
        expect(provider.imageFavorite, same(book.images.single));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'gallery keeps grid thumbnails sized for the slot and refreshes the pages',
    (tester) async {
      final fixture = ComicImageFixture();
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(800, 600);
      addTearDown(tester.view.reset);
      final manager = _Manager();
      addTearDown(fixture.dispose);
      addTearDown(manager.dispose);
      final original = comic('one');
      final updated = comic('one');
      updated.images.single.page = 5;
      for (final book in [original, updated]) {
        fixture.cacheProvider(
          ImageFavoritesProvider(book.images.single, thumbnailWidth: 144),
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImageFavoritesGalleryPage(comic: original, manager: manager),
          ),
        ),
      );
      await tester.pumpAndSettle();
      ImageFavoritesProvider provider() =>
          tester.widget<AnimatedImage>(find.byType(AnimatedImage)).image
              as ImageFavoritesProvider;
      expect(provider().thumbnailWidth, 144);
      expect(provider().page, 1);
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.select_all));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      manager.result = updated;
      manager.notifyListeners();
      await tester.pumpAndSettle();
      expect(provider().page, 5);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('scrolling reuses visible pages and resizing updates columns', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    final manager = _Manager();
    final fixture = ComicImageFixture();
    addTearDown(manager.dispose);
    addTearDown(fixture.dispose);
    final book = comic('grid');
    final first = book.images.single;
    book.imageFavoritesEp.single.imageFavorites = List.generate(
      90,
      (index) => first.copyWith(page: index + 1),
    );
    for (final image in book.images) {
      fixture.cacheProvider(ImageFavoritesProvider(image, thumbnailWidth: 144));
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImageFavoritesGalleryPage(comic: book, manager: manager),
        ),
      ),
    );
    await tester.pumpAndSettle();
    int columns() =>
        (tester.widget<SliverGrid>(find.byType(SliverGrid)).gridDelegate
                as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;
    AnimatedImage pageAt(int page) => tester
        .widgetList<AnimatedImage>(
          find.byType(AnimatedImage, skipOffstage: false),
        )
        .firstWhere(
          (widget) => (widget.image as ImageFavoritesProvider).page == page,
        );
    final controller = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    expect(columns(), 6);
    final retained = pageAt(7);
    controller.jumpTo(80);
    await tester.pump();
    expect(pageAt(7), same(retained));
    tester.view.physicalSize = const Size(400, 600);
    await tester.pumpAndSettle();
    expect(columns(), 3);
    expect(controller.offset, 80);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'horizontal jumps preserve the thumbnail spacing and reach both ends',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(800, 600);
      addTearDown(tester.view.reset);
      final fixture = ComicImageFixture();
      addTearDown(fixture.dispose);
      final book = comic('row');
      final first = book.images.single;
      book.imageFavoritesEp.single.imageFavorites = List.generate(
        180,
        (index) => first.copyWith(page: index + 1),
      );
      for (final image in book.images) {
        fixture.cacheProvider(
          ImageFavoritesProvider(image, thumbnailWidth: 96),
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImageFavoritesItem(
              imageFavoritesComic: book,
              multiSelectMode: false,
              selectedImageFavorites: const {},
              addSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tiles = find.byType(AnimatedImage);
      final spacing =
          tester.getTopLeft(tiles.at(1)).dx - tester.getTopLeft(tiles.at(0)).dx;
      expect(spacing, 106);
      expect(
        tester.widget<ListView>(find.byType(ListView)).itemExtent,
        spacing,
      );
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      int page(Finder tile) =>
          (tester.widget<AnimatedImage>(tile).image as ImageFavoritesProvider)
              .page;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(page(tiles.last), 180);
      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(page(tiles.first), 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
