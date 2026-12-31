import 'package:venera_next/features/history/history_api.dart';

import 'type.dart';

/// Work on a fresh list. Chapter lists are mutable, so sort keys only live
/// for this pass and never survive a refresh or a change in selection.
List<ImageFavoritesComic> sortedImageFavorites(
  List<ImageFavoritesComic> loaded, {
  required ImageFavoriteSortType sort,
  required TimeRange range,
  required int minimum,
}) {
  final byCount = sort == ImageFavoriteSortType.maxFavorites;
  final byRatio = sort == ImageFavoriteSortType.favoritesCompareComicPages;
  final filterCount = minimum != numFilterList.first;

  // Preserve the existing number filter's precedence over the time range.
  final candidates = filterCount || range == TimeRange.all
      ? loaded
      : loaded.where((comic) => range.contains(comic.time));
  if (byCount || byRatio) {
    final ranked = <(ImageFavoritesComic, num)>[];
    for (final comic in candidates) {
      final count = comic.imageCount;
      if (filterCount && count <= minimum) continue;
      ranked.add((comic, byRatio ? count / comic.maxPageFromEp : count));
    }
    ranked.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final entry in ranked) entry.$1];
  }

  final result = filterCount
      ? candidates.where((comic) => comic.imageCount > minimum).toList()
      : candidates.toList();
  if (sort == ImageFavoriteSortType.title) {
    result.sort((a, b) => a.title.compareTo(b.title));
  } else if (sort == ImageFavoriteSortType.timeAsc) {
    result.sort((a, b) => a.time.compareTo(b.time));
  } else {
    result.sort((a, b) => b.time.compareTo(a.time));
  }
  return result;
}
