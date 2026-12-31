import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/foundation/keyword_filter.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/reader_preference_settings.dart';

/// Shared immutable rules; Next's per-rule match modes remain authoritative.
class ComicBlockFilter {
  ComicBlockFilter({
    required Iterable<String> words,
    required Iterable<String> authors,
    KeywordFilter? keywordFilter,
  }) : words = List.unmodifiable(words),
       authors = List.unmodifiable(authors),
       _keywords = keywordFilter ?? KeywordFilter(words);
  final List<String> words;
  final List<String> authors;
  final KeywordFilter _keywords;
  // Keep the earliest rule (including its original spelling) for editing.
  late final _authors = _indexAuthors();
  Map<String, int> _indexAuthors() {
    final indexes = <String, int>{};
    for (final (index, author) in authors.indexed) {
      final name = author.trim();
      if (name.isNotEmpty) indexes[name] ??= index;
    }
    return indexes;
  }

  static Map<String, String>? _options;
  static ComicBlockFilter? _snapshot;
  static ComicBlockFilter fromSettings(ReaderPreferenceSettings settings) {
    final preferences = GlobalPreferenceStore(settings);
    final words = preferences.read(KeywordPreferences.comics);
    final authors = preferences.read(KeywordPreferences.authors);
    final options = preferences.read(KeywordPreferences.comicRules);
    final previous = _snapshot;
    if (previous != null &&
        listEquals(previous.words, words) &&
        listEquals(previous.authors, authors) &&
        mapEquals(_options, options)) {
      return previous;
    }
    _options = options;
    return _snapshot = ComicBlockFilter(
      words: words,
      authors: authors,
      keywordFilter: KeywordFilter.rules(
        words.map((word) => KeywordRule.read(word, options[word])),
      ),
    );
  }

  bool blocks(Comic comic, {bool filterBlockedWords = true}) {
    final checkKeywords = filterBlockedWords && words.isNotEmpty;
    if (_authors.isEmpty && !checkKeywords) return false;
    return _blocks(_BlockingData(comic), checkKeywords);
  }

  bool _blocks(_BlockingData data, bool checkKeywords) {
    if (_findAuthor(data, anyMatch: true) != null) return true;
    return checkKeywords &&
        _keywords.blocksComic(
          title: data.title,
          subtitle: data.subtitle,
          description: data.description,
          tags: data.tags,
        );
  }

  String? firstReason(Comic comic, {bool filterBlockedWords = true}) {
    if (_authors.isEmpty && (!filterBlockedWords || words.isEmpty)) return null;
    final data = _BlockingData(comic);
    return _findAuthor(data) ??
        (filterBlockedWords && words.isNotEmpty
            ? _keywordMatch(data)?.rule.keyword
            : null);
  }

  KeywordMatch? keywordMatch(Comic comic) =>
      _keywordMatch(_BlockingData(comic));

  KeywordMatch? _keywordMatch(_BlockingData data) => _keywords.comicMatch(
    title: data.title,
    subtitle: data.subtitle,
    description: data.description,
    tags: data.tags,
  );

  String? firstAuthorReason(Comic comic) => _findAuthor(_BlockingData(comic));

  // List filtering stops on the first hit. The reason view needs the first
  // matching rule in settings order, independent of the source's tag order.
  String? _findAuthor(_BlockingData data, {bool anyMatch = false}) {
    if (_authors.isEmpty) return null;
    var first = _authors[data.subtitle?.trim()];
    for (final tag in data.tags) {
      if (first != null && (anyMatch || first == 0)) break;
      final index = _authors[authorFromTag(tag)];
      if (index != null && (first == null || index < first)) first = index;
    }
    return first == null ? null : authors[first];
  }

  static Set<String> authorsOf(Comic comic) => _BlockingData(comic).authors;
  static String? authorFromTag(String tag) => _BlockingData._authorFromTag(tag);
}

/// Decisions belong to one result list. Two rows with equal Comic IDs can
/// have different metadata, and a source can edit tags in place.
class ComicBlockCache {
  final _rows = <_BlockDecision>[];
  ComicBlockFilter? _filter;

  void clear() {
    _filter = null;
    _rows.clear();
  }

  List<Comic> visible(List<Comic> comics, ComicBlockFilter? filter) {
    if (!identical(_filter, filter)) {
      _rows.clear();
      _filter = filter;
    }
    if (filter == null || filter._authors.isEmpty && filter.words.isEmpty) {
      return comics;
    }
    if (_rows.length > comics.length) _rows.length = comics.length;
    final visible = <Comic>[];
    for (var i = 0; i < comics.length; i++) {
      final comic = comics[i];
      if (i == _rows.length) {
        _rows.add(_BlockDecision.check(comic, filter));
      } else if (!_rows[i].matches(comic)) {
        _rows[i] = _BlockDecision.check(comic, filter);
      }
      if (!_rows[i].blocked) visible.add(comic);
    }
    return visible;
  }
}

class _BlockDecision {
  _BlockDecision._(
    this.title,
    this.subtitle,
    this.description,
    this.tags,
    this.blocked,
  );

  factory _BlockDecision.check(Comic comic, ComicBlockFilter filter) {
    final data = _BlockingData(comic);
    final keywords = filter.words.isNotEmpty;
    return _BlockDecision._(
      keywords ? data.title : null,
      data.subtitle,
      keywords ? data.description : null,
      data.tags.isEmpty ? const [] : List.of(data.tags, growable: false),
      filter._blocks(data, keywords),
    );
  }

  final String? title;
  final String? subtitle;
  final String? description;
  final List<String> tags;
  final bool blocked;

  bool matches(Comic comic) =>
      (title == null ||
          title == comic.title && description == comic.description) &&
      subtitle == comic.subtitle &&
      listEquals(tags, comic.tags ?? const <String>[]);
}

class _BlockingData {
  _BlockingData(this.comic);

  final Comic comic;
  late final String title = comic.title;
  late final String? subtitle = comic.subtitle;
  late final String description = comic.description;
  late final List<String> tags = comic.tags ?? const [];
  late final Set<String> authors = {
    if (subtitle?.trim().isNotEmpty ?? false) subtitle!.trim(),
    for (final tag in tags)
      if (_authorFromTag(tag) case final String author) author,
  };
  static String? _authorFromTag(String tag) {
    final separator = tag.indexOf(':');
    if (separator < 0) return null;
    if (!isAuthorNamespace(tag.substring(0, separator))) return null;
    final author = tag.substring(separator + 1).trim();
    return author.isEmpty ? null : author;
  }
}
