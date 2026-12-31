import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import 'image_favorites_models.dart';

ImageFavoritesComic imageFavoritesComicFromRow(Row r) {
  final id = r['id'] as String;
  final source = r['source_key'] as String;
  final chapters = <ImageFavoritesEp>[];
  for (final chapter in jsonDecode(r['image_favorites_ep']) as List) {
    final eid = chapter['eid'] as String;
    final ep = chapter['ep'] as int;
    final name = chapter['epName'] as String;
    final images = <ImageFavorite>[
      for (final image in chapter['imageFavorites'] as List)
        ImageFavorite(
          image['page'],
          image['imageKey'],
          image['isAutoFavorite'],
          eid,
          id,
          ep,
          source,
          name,
        ),
    ];
    chapters.add(
      ImageFavoritesEp(eid, ep, images, name, chapter['maxPage'] ?? 1),
    );
  }
  return ImageFavoritesComic(
    id,
    chapters,
    r['title'],
    source,
    r['tags'].split(','),
    r['translated_tags'].split(','),
    DateTime.fromMillisecondsSinceEpoch(r['time']),
    r['author'],
    jsonDecode(r['other']),
    r['sub_title'],
    r['max_page'],
  );
}
