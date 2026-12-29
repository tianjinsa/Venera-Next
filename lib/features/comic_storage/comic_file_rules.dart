const comicImageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'webp',
  'gif',
  'jpe',
  'avif',
};

const comicArchiveExtensions = {'cbz', 'zip', '7z', 'cb7'};

String comicFileExtension(String name) {
  final baseName = _baseName(name);
  final dot = baseName.lastIndexOf('.');
  if (dot <= 0 || dot == baseName.length - 1) return '';
  return baseName.substring(dot + 1).toLowerCase();
}

String comicFileStem(String name) {
  final baseName = _baseName(name);
  final dot = baseName.lastIndexOf('.');
  return dot <= 0 ? baseName : baseName.substring(0, dot);
}

bool isComicImageFileName(String name) {
  return comicImageExtensions.contains(comicFileExtension(name));
}

bool isComicArchiveFileName(String name) {
  return comicArchiveExtensions.contains(comicFileExtension(name));
}

bool isNamedComicCover(String name) {
  return isComicImageFileName(name) &&
      comicFileStem(name).toLowerCase() == 'cover';
}

bool isIgnoredComicStorageEntry(String name) {
  final baseName = _baseName(name);
  return baseName == '__MACOSX' ||
      baseName == '.DS_Store' ||
      baseName.startsWith('.');
}

List<T> sortedComicImageEntries<T>(
  Iterable<T> entries, {
  required String Function(T entry) nameOf,
  bool includeCover = true,
}) {
  final images = <(T, _ComicFileName)>[];
  for (final entry in entries) {
    final name = nameOf(entry);
    if (isIgnoredComicStorageEntry(name) ||
        !isComicImageFileName(name) ||
        (!includeCover && isNamedComicCover(name))) {
      continue;
    }
    images.add((entry, _ComicFileName(name)));
  }
  return _sortParsedEntries(images);
}

/// Use the same natural order for directories and images without parsing both
/// sides again for each comparison. The caller controls which entries qualify.
List<T> sortedComicFileEntries<T>(
  Iterable<T> entries, {
  required String Function(T entry) nameOf,
}) => _sortParsedEntries([
  for (final entry in entries) (entry, _ComicFileName(nameOf(entry))),
]);

List<T> _sortParsedEntries<T>(List<(T, _ComicFileName)> entries) {
  entries.sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final entry in entries) entry.$1];
}

T? findNamedComicCover<T>(
  Iterable<T> entries, {
  required String Function(T entry) nameOf,
}) {
  for (final entry in entries) {
    if (isNamedComicCover(nameOf(entry))) return entry;
  }
  return null;
}

int compareComicFileNames(String a, String b) =>
    _ComicFileName(a).compareTo(_ComicFileName(b));

/// Parse each image name once for a batch sort. Keep the original spelling
/// for the legacy tie-breaker (case and leading zeros).
class _ComicFileName {
  static final _runs = RegExp(r'\d+|\D+');
  static final _leadingZeros = RegExp(r'^0+');
  final String name;
  late final parts = [
    for (final match in _runs.allMatches(name.toLowerCase()))
      _part(match.group(0)!),
  ];

  _ComicFileName(String path) : name = _baseName(path);

  static (String, String?) _part(String text) {
    final first = text.codeUnitAt(0);
    final digits = first >= 48 && first <= 57;
    return (text, digits ? text.replaceFirst(_leadingZeros, '') : null);
  }

  int compareTo(_ComicFileName other) {
    for (var i = 0; i < parts.length && i < other.parts.length; i++) {
      final (left, leftDigits) = parts[i];
      final (right, rightDigits) = other.parts[i];
      if (leftDigits != null && rightDigits != null) {
        // Significant digit counts also order IDs too large for an int.
        final length = leftDigits.length.compareTo(rightDigits.length);
        if (length != 0) return length;
        final value = leftDigits.compareTo(rightDigits);
        if (value != 0) return value;
      } else {
        final value = left.compareTo(right);
        if (value != 0) return value;
      }
    }
    final length = parts.length.compareTo(other.parts.length);
    return length != 0 ? length : compareLegacyComicFileNames(name, other.name);
  }
}

/// Used to locate saved pages when upgrading from lexical page ordering.
int compareLegacyComicFileNames(String a, String b) {
  final aName = _baseName(a);
  final bName = _baseName(b);
  final aIndex = int.tryParse(comicFileStem(aName));
  final bIndex = int.tryParse(comicFileStem(bName));
  if (aIndex != null && bIndex != null) {
    final numericComparison = aIndex.compareTo(bIndex);
    if (numericComparison != 0) return numericComparison;
  }
  final insensitiveComparison = aName.toLowerCase().compareTo(
    bName.toLowerCase(),
  );
  return insensitiveComparison != 0
      ? insensitiveComparison
      : aName.compareTo(bName);
}

String _baseName(String name) {
  final slash = name.lastIndexOf('/');
  final backslash = name.lastIndexOf('\\');
  final separator = slash > backslash ? slash : backslash;
  return separator < 0 ? name : name.substring(separator + 1);
}
