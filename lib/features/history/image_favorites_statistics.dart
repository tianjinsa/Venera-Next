import 'package:venera_next/foundation/extensions.dart';
import 'image_favorites_models.dart';
import 'image_favorites_repository.dart';

/// Uses a read-only, operation-owned connection without application bootstrap.
Future<ImageFavoritesComputed> readImageFavoritesStatistics(String path) =>
    readImageFavoritesSnapshot(path, (repository) {
      final ranking = _ImageFavoritesRanking();
      repository.forEachComic(ranking.add);
      return ranking.finish();
    });

ImageFavoritesComputed computeImageFavorites(List<ImageFavoritesComic> comics) {
  final ranking = _ImageFavoritesRanking();
  comics.forEach(ranking.add);
  return ranking.finish();
}

class _ImageFavoritesRanking {
  final tagCount = <String, int>{};
  final authorCount = <String, int>{};
  // Retain identity and display text, never the full chapter and image graph.
  final comicImageCount = <(String, String), TextWithCount>{};
  int count = 0;

  void add(ImageFavoritesComic comic) {
    final images = comic.imageCount;
    count += images;
    for (final tag in comic.tags) {
      final name = tag.substring(tag.lastIndexOf(':') + 1);
      tagCount[name] = (tagCount[name] ?? 0) + 1;
    }
    if (comic.author.isNotEmpty) {
      authorCount[comic.author] = (authorCount[comic.author] ?? 0) + images;
    }
    if (comic.maxPageFromEp < 10) return;
    final key = (comic.id, comic.sourceKey);
    final previous = comicImageCount[key];
    comicImageCount[key] = TextWithCount(
      previous?.text ?? comic.title,
      (previous?.count ?? 0) + images,
    );
  }

  ImageFavoritesComputed finish() {
    const maxLength = 20;

    // 去掉这些没有意义的标签
    const List<String> exceptTags = [
      '連載中',
      '',
      'translated',
      'chinese',
      'sole male',
      'sole female',
      'original',
      'doujinshi',
      'manga',
      'multi-work series',
      'mosaic censorship',
      'dilf',
      'bbm',
      'uncensored',
      'full censorship',
    ];

    // 按数量排序标签
    List<String> sortedTags = tagCount.keys.toList()
      ..sort((a, b) => tagCount[b]!.compareTo(tagCount[a]!));

    // 按数量排序作者
    List<String> sortedAuthors = authorCount.keys.toList()
      ..sort((a, b) => authorCount[b]!.compareTo(authorCount[a]!));

    // 按收藏数量排序漫画
    final sortedComicsByNum = comicImageCount.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    bool validateTag(String tag) =>
        !exceptTags.contains(tag.toLowerCase()) && !tag.isNum;

    return ImageFavoritesComputed(
      sortedTags
          .where(validateTag)
          .map((tag) => TextWithCount(tag, tagCount[tag]!))
          .take(maxLength)
          .toList(),
      sortedAuthors
          .map((author) => TextWithCount(author, authorCount[author]!))
          .take(maxLength)
          .toList(),
      sortedComicsByNum.take(maxLength).toList(),
      count,
    );
  }
}
