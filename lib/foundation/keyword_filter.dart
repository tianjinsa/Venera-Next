import 'application_preferences.dart';
import 'global_preference_store.dart';
import 'keyword_rule.dart';
import 'literal_substring_matcher.dart';
import 'reader_preference_settings.dart';
import 'unicode_simple_case_folding.dart';

export 'keyword_rule.dart';

/// Immutable matching snapshots shared by lists, comments and rule previews.
/// User text is always literal; no user-supplied regular expression is run.
class KeywordFilter {
  KeywordFilter(Iterable<String> words)
    : this.rules(words.map((word) => KeywordRule.legacy(word)));

  KeywordFilter.rules(Iterable<KeywordRule> rules)
    : rules = List.unmodifiable(rules);

  factory KeywordFilter.fromSettings(
    ReaderPreferenceSettings settings, {
    bool comments = false,
  }) {
    final preferences = GlobalPreferenceStore(settings);
    final words = preferences.read(
      comments ? KeywordPreferences.comments : KeywordPreferences.comics,
    );
    final options = preferences.read(
      comments
          ? KeywordPreferences.commentRules
          : KeywordPreferences.comicRules,
    );
    return KeywordFilter.rules([
      for (final word in words)
        KeywordRule.read(word, options[word], comments: comments),
    ]);
  }

  final List<KeywordRule> rules;
  late final List<String> words = List.unmodifiable(
    rules.map((rule) => rule.keyword),
  );
  late final _compiled = rules.map(_CompiledRule.new).toList(growable: false);
  late final _comicPlan = _ComicMatchPlan(_compiled);

  late final _commentPlan = _CommentMatchPlan(_compiled);

  bool blocksComment(String content) {
    // With just a few rules, direct matching avoids building a trie.
    if (rules.length < 8) return commentMatch(content) != null;
    return _commentPlan.matches(content);
  }

  KeywordMatch? commentMatch(String content) {
    for (final rule in _compiled) {
      final match = rule.rule.isLegacy
          ? rule.legacyCommentMatch(content)
          : rule.textMatch(content, KeywordMatchField.comment);
      if (match != null) return match;
    }
    return null;
  }

  /// Fast membership test for lists. Only review and preview need a rule and
  /// the original field offsets.
  bool blocksComic({
    required String title,
    String? subtitle,
    required String description,
    Iterable<String> tags = const [],
  }) {
    if (rules.isEmpty) return false;
    final plan = _comicPlan;
    return plan.matchesText(title) ||
        (subtitle != null && plan.matchesText(subtitle)) ||
        plan.matchesText(description) ||
        tags.any(plan.matchesTag);
  }

  String? firstComicMatch({
    required String title,
    String? subtitle,
    required String description,
    Iterable<String> tags = const [],
  }) => comicMatch(
    title: title,
    subtitle: subtitle,
    description: description,
    tags: tags,
  )?.rule.keyword;

  KeywordMatch? comicMatch({
    required String title,
    String? subtitle,
    required String description,
    Iterable<String> tags = const [],
  }) {
    for (final rule in _compiled) {
      final match =
          rule.textMatch(title, KeywordMatchField.title) ??
          (subtitle == null
              ? null
              : rule.textMatch(subtitle, KeywordMatchField.subtitle)) ??
          rule.textMatch(description, KeywordMatchField.description);
      if (match != null) return match;
      for (final tag in tags) {
        final match = rule.tagMatch(tag);
        if (match != null) return match;
      }
    }
    return null;
  }
}

typedef _TextShape = ({bool caseSensitive, bool wholeWord});

List<_TextBatch> _compileTextBatches(Iterable<_CompiledRule> rules) {
  final groups = <_TextShape, List<_CompiledRule>>{};
  for (final compiled in rules) {
    if (compiled.textShape case final shape?) {
      (groups[shape] ??= []).add(compiled);
    }
  }
  // Bound rule batches and the fallback regex for other Unicode versions.
  const batchSize = 128;
  return [
    for (final MapEntry(key: shape, value: group) in groups.entries)
      for (var start = 0; start < group.length; start += batchSize)
        _TextBatch(
          shape,
          group.sublist(start, (start + batchSize).clamp(0, group.length)),
        ),
  ];
}

class _CommentMatchPlan {
  _CommentMatchPlan(List<_CompiledRule> rules)
    : _texts = _compileTextBatches(rules.where((r) => !r.rule.isLegacy)) {
    // Legacy comments use lowercase substring matching, distinct from the
    // Unicode case folding of explicit rules. Fold the comment just once.
    final words = rules
        .where((r) => r.rule.isLegacy)
        .map((r) => r.foldedKeyword);
    _legacy = words.isEmpty ? null : LiteralSubstringMatcher(words);
  }

  final List<_TextBatch> _texts;
  late final LiteralSubstringMatcher? _legacy;

  bool matches(String text) =>
      (_legacy?.hasMatch(text.toLowerCase()) ?? false) ||
      _texts.any((batch) => batch.matches(text));
}

class _ComicMatchPlan {
  _ComicMatchPlan(List<_CompiledRule> rules)
    : _texts = _compileTextBatches(rules) {
    for (final compiled in rules) {
      // Text rules also match exact tag values.
      if (compiled.rule.caseSensitive) {
        _tags.add(compiled.rule.keyword);
      } else {
        _foldedTags.add(compiled.foldedKeyword);
      }
    }
  }

  final _tags = <String>{};
  final _foldedTags = <String>{};
  final List<_TextBatch> _texts;

  bool matchesText(String text) => _texts.any((batch) => batch.matches(text));

  bool _matchesTagKey(String text) =>
      _tags.contains(text) ||
      (_foldedTags.isNotEmpty && _foldedTags.contains(text.toLowerCase()));

  bool matchesTag(String tag) {
    if (_matchesTagKey(tag)) return true;
    final range = _tagValueRange(tag);
    return range != null && _matchesTagKey(tag.substring(range.$1, range.$2));
  }
}

class _TextBatch {
  _TextBatch(this.shape, this.rules) : _probe = _compileProbe(shape, rules);

  final _TextShape shape;
  final List<_CompiledRule> rules;
  final bool Function(String) _probe;

  static bool Function(String) _compileProbe(
    _TextShape shape,
    List<_CompiledRule> rules,
  ) {
    final words = rules.map((rule) => rule.rule.keyword).toSet();
    if (shape.caseSensitive || hasCompatibleUnicodeCaseFolding) {
      return LiteralSubstringMatcher(
        words,
        unicodeIgnoreCase: !shape.caseSensitive,
      ).hasMatch;
    }
    // Keep a different engine's Unicode behavior for insensitive searches.
    return RegExp(
      '(?:${words.map(RegExp.escape).join('|')})',
      caseSensitive: false,
      unicode: true,
    ).hasMatch;
  }

  bool matches(String text) {
    if (!_probe(text)) return false;
    // Only verify boundaries for batches that could contain a whole word.
    // Use the same offsets/Unicode boundary check as the reason view.
    return !shape.wholeWord ||
        rules.any((rule) => rule.textRange(text) != null);
  }
}

(int, int)? _tagValueRange(String tag) {
  final colon = tag.indexOf(':');
  if (colon < 0) return null;
  final next = tag.indexOf(':', colon + 1);
  return (colon + 1, next < 0 ? tag.length : next);
}

class _CompiledRule {
  _CompiledRule(this.rule);
  final KeywordRule rule;
  late final foldedKeyword = rule.keyword.toLowerCase();
  late final _TextShape? textShape = switch (rule.mode) {
    KeywordMatchMode.exactTag => null,
    KeywordMatchMode.contains => (
      caseSensitive: rule.caseSensitive,
      wholeWord: false,
    ),
    KeywordMatchMode.wholeWord =>
      rule.keyword.isEmpty
          ? null
          : (caseSensitive: rule.caseSensitive, wholeWord: true),
  };
  // Escaping keeps user text literal, including regex metacharacters.
  late final _insensitive = RegExp(
    RegExp.escape(rule.keyword),
    caseSensitive: false,
    unicode: true,
  );
  static final _wordCharacter = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

  KeywordMatch? textMatch(String text, KeywordMatchField field) {
    final range = textRange(text);
    if (range == null) return null;
    return KeywordMatch(
      rule: rule,
      field: field,
      text: text,
      start: range.$1,
      end: range.$2,
    );
  }

  (int, int)? textRange(String text) {
    final shape = textShape;
    if (shape == null) return null;
    var from = 0;
    while (from <= text.length) {
      final insensitive = rule.caseSensitive
          ? null
          : _insensitive.allMatches(text, from).firstOrNull;
      final start = rule.caseSensitive
          ? text.indexOf(rule.keyword, from)
          : insensitive?.start ?? -1;
      if (start < 0) return null;
      final end = rule.caseSensitive
          ? start + rule.keyword.length
          : insensitive!.end;
      if (!shape.wholeWord ||
          (!_hasWordCharacterBefore(text, start) &&
              !_hasWordCharacterAfter(text, end))) {
        return (start, end);
      }
      // Check overlapping occurrences too; a later occurrence may have a
      // boundary even when the first one was part of a larger word.
      from = start + 1;
      // A Unicode regex can round an offset inside a surrogate pair back
      // to the start of that pair. Resume at the next complete character.
      if (!shape.caseSensitive &&
          from < text.length &&
          _isHighSurrogate(text.codeUnitAt(start)) &&
          _isLowSurrogate(text.codeUnitAt(from))) {
        from++;
      }
    }
    return null;
  }

  KeywordMatch? tagMatch(String tag) {
    bool equal(String value) => rule.caseSensitive
        ? value == rule.keyword
        : value.toLowerCase() == foldedKeyword;
    if (equal(tag)) {
      return KeywordMatch(
        rule: rule,
        field: KeywordMatchField.tag,
        text: tag,
        start: 0,
        end: tag.length,
      );
    }
    final range = _tagValueRange(tag);
    if (range == null || !equal(tag.substring(range.$1, range.$2))) return null;
    return KeywordMatch(
      rule: rule,
      field: KeywordMatchField.tag,
      text: tag,
      start: range.$1,
      end: range.$2,
    );
  }

  KeywordMatch? legacyCommentMatch(String text) {
    // Preserve the old lowercase/substring semantics, including empty words.
    final folded = text.toLowerCase();
    final keyword = foldedKeyword;
    final start = folded.indexOf(keyword);
    if (start < 0) return null;
    var originalStart = start;
    var originalEnd = start + keyword.length;
    if (folded.length != text.length) {
      var offset = 0;
      var foldedOffset = 0;
      for (final rune in text.runes) {
        final value = String.fromCharCode(rune);
        final next = foldedOffset + value.toLowerCase().length;
        if (foldedOffset <= start && start < next) originalStart = offset;
        if (foldedOffset < start + keyword.length &&
            start + keyword.length <= next) {
          originalEnd = offset + value.length;
          break;
        }
        foldedOffset = next;
        offset += value.length;
      }
    }
    return KeywordMatch(
      rule: rule,
      field: KeywordMatchField.comment,
      text: text,
      start: originalStart,
      end: originalEnd,
    );
  }

  bool _hasWordCharacterBefore(String text, int offset) {
    if (offset == 0) return false;
    var start = offset - 1;
    if (start > 0 && _isLowSurrogate(text.codeUnitAt(start))) start--;
    return _wordCharacter.hasMatch(text.substring(start, offset));
  }

  bool _hasWordCharacterAfter(String text, int offset) {
    if (offset == text.length) return false;
    var end = offset + 1;
    if (end < text.length && _isHighSurrogate(text.codeUnitAt(offset))) end++;
    return _wordCharacter.hasMatch(text.substring(offset, end));
  }

  bool _isLowSurrogate(int value) => value >= 0xdc00 && value <= 0xdfff;
  bool _isHighSurrogate(int value) => value >= 0xd800 && value <= 0xdbff;
}
