import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/history/history_api.dart';
import 'package:venera_next/features/history/image_favorites_statistics.dart';
import 'package:venera_next/features/image_favorites/image_favorites_sort.dart';
import 'package:venera_next/features/image_favorites/type.dart';

import '../history/image_favorites_repository_test.dart' show comic;

class _CountOnly extends ListBase<ImageFavorite> {
  _CountOnly(this.length);

  @override
  int length;

  @override
  ImageFavorite operator [](int index) =>
      throw StateError('Counting must not visit individual images');

  @override
  void operator []=(int index, ImageFavorite value) =>
      throw StateError('Read only');
}

void main() {
  test('ranks use chapter lengths and see edits on the next pass', () {
    final first = comic('a');
    final second = comic('b');
    final pages = _CountOnly(12);
    first.imageFavoritesEp.add(ImageFavoritesEp('two', 2, pages, 'Two', 200));
    second.imageFavoritesEp.single.imageFavorites = _CountOnly(4);
    final loaded = [second, first];
    List<ImageFavoritesComic> sorted(ImageFavoriteSortType sort) =>
        sortedImageFavorites(
          loaded,
          sort: sort,
          range: TimeRange.all,
          minimum: 0,
        );
    expect(sorted(ImageFavoriteSortType.maxFavorites), [first, second]);
    expect(sorted(ImageFavoriteSortType.favoritesCompareComicPages), [
      second,
      first,
    ]);
    expect(loaded, [second, first]);
    final stats = computeImageFavorites(loaded);
    expect(stats.count, 17);
    expect(stats.authors.single.count, 17);
    expect(stats.comics.map((c) => c.count), [13, 4]);
    pages.length = 1;
    expect(sorted(ImageFavoriteSortType.maxFavorites), [second, first]);
  });

  test(
    'matches the original ordering with ties, mixed sources and zero pages',
    () {
      final loaded = List.generate(120, (i) {
        final item = comic('${i % 60}', source: 's${i ~/ 60}');
        final chapter = item.imageFavoritesEp.single;
        chapter.maxPage = i % 13;
        chapter.imageFavorites = List.filled(
          i % 7,
          chapter.imageFavorites.single,
        );
        return item;
      });
      for (final sort in ImageFavoriteSortType.values) {
        for (final minimum in [0, 2]) {
          final expected = loaded
              .where((c) => minimum == 0 || c.images.length > minimum)
              .toList();
          expected.sort(
            (a, b) => switch (sort) {
              ImageFavoriteSortType.title => a.title.compareTo(b.title),
              ImageFavoriteSortType.timeAsc => a.time.compareTo(b.time),
              ImageFavoriteSortType.timeDesc => b.time.compareTo(a.time),
              ImageFavoriteSortType.maxFavorites => b.images.length.compareTo(
                a.images.length,
              ),
              ImageFavoriteSortType.favoritesCompareComicPages =>
                (b.images.length / b.maxPageFromEp).compareTo(
                  a.images.length / a.maxPageFromEp,
                ),
            },
          );
          expect(
            sortedImageFavorites(
              loaded,
              sort: sort,
              range: TimeRange.all,
              minimum: minimum,
            ),
            expected,
          );
        }
      }
    },
  );

  test(
    'preserves the number threshold and existing date filter precedence',
    () {
      final item = comic('out-of-range');
      final range = TimeRange(
        end: DateTime.utc(2026),
        duration: const Duration(days: 1),
      );
      for (final sort in ImageFavoriteSortType.values) {
        List<ImageFavoritesComic> filter(int minimum) => sortedImageFavorites(
          [item],
          sort: sort,
          range: range,
          minimum: minimum,
        );
        item.imageFavoritesEp.single.imageFavorites = _CountOnly(2);
        expect(filter(0), isEmpty);
        expect(filter(1), [item]);
        expect(filter(2), isEmpty);
      }
    },
  );
}
