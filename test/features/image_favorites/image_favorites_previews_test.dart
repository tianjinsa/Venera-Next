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
}
