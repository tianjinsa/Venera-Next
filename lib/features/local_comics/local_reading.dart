import 'package:venera_next/features/comic_source/comic_source_api.dart';

typedef LocalReadingStart = ({int? chapter, int? page, int? group});

/// Resolve persisted history and downloaded chapter IDs without navigating.
LocalReadingStart resolveLocalReadingStart({
  required ComicChapters? chapters,
  required Iterable<String> downloadedChapters,
  int? historyChapter,
  int? historyPage,
  int? historyGroup,
}) {
  if (chapters == null ||
      (historyChapter != null &&
          (!chapters.isGrouped || historyGroup != null))) {
    return (chapter: historyChapter, page: historyPage, group: historyGroup);
  }

  late final downloaded = downloadedChapters.toSet();
  int? firstMatch(Iterable<String> ids) {
    var index = 0;
    for (final id in ids) {
      index++;
      if (downloaded.contains(id)) return index;
    }
    return null;
  }

  int? firstDownloadedChapter;
  int? firstDownloadedGroup;
  if (downloadedChapters.isNotEmpty) {
    if (chapters.isGrouped) {
      // Preserve the first downloaded chapter in the last matching group.
      for (final (index, name) in chapters.groups.indexed) {
        final match = firstMatch(chapters.getGroup(name).keys);
        if (match != null) {
          firstDownloadedChapter = match;
          firstDownloadedGroup = index + 1;
        }
      }
    } else {
      final ids = chapters.allChapters.keys;
      // Most complete books start on the first page. Avoid indexing every
      // download for a single successful lookup.
      firstDownloadedChapter =
          ids.isNotEmpty && downloadedChapters.contains(ids.first)
          ? 1
          : firstMatch(ids);
    }
  }
  return (
    chapter: historyChapter ?? firstDownloadedChapter,
    page: historyPage,
    group: historyGroup ?? firstDownloadedGroup,
  );
}
