import 'package:venera_next/features/comic_storage/comic_storage.dart';

class WebDavLibraryEntry {
  const WebDavLibraryEntry({
    required this.name,
    required this.isDirectory,
    this.eTag,
    this.modifiedAt,
  });

  final String name;
  final bool isDirectory;
  final String? eTag;
  final int? modifiedAt;
}

const webDavRootChapterId = '__root__';
const webDavRootChapterTitle = 'Images';
const webDavMetadataFileName = 'metadata.json';
const webDavMetadataChapterPrefix = '__cbz_range_';

List<WebDavLibraryEntry> webDavSortedDirectories(
  List<WebDavLibraryEntry> entries,
) {
  return sortedComicFileEntries(
    entries.where(webDavIsDirectory),
    nameOf: (entry) => entry.name,
  );
}

bool webDavIsDirectory(WebDavLibraryEntry entry) =>
    entry.isDirectory && !_isIgnoredEntry(entry.name);

bool webDavIsImage(WebDavLibraryEntry entry) =>
    !entry.isDirectory &&
    !isIgnoredComicStorageEntry(entry.name) &&
    isComicImageFileName(entry.name);

List<WebDavLibraryEntry> webDavImageEntries(List<WebDavLibraryEntry> entries) {
  return sortedComicImageEntries(
    entries.where((entry) => !entry.isDirectory),
    nameOf: (entry) => entry.name,
  );
}

WebDavLibraryEntry? webDavFindNamedCover(List<WebDavLibraryEntry> entries) {
  // Keep the same deterministic choice when several cover extensions exist.
  WebDavLibraryEntry? best;
  for (final entry in entries) {
    if (entry.isDirectory ||
        !isNamedComicCover(entry.name) ||
        isIgnoredComicStorageEntry(entry.name)) {
      continue;
    }
    if (best == null || compareComicFileNames(entry.name, best.name) < 0) {
      best = entry;
    }
  }
  return best;
}

bool _isIgnoredEntry(String name) {
  return isIgnoredComicStorageEntry(name) || isComicArchiveFileName(name);
}
