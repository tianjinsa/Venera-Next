import 'package:flutter/foundation.dart' show listEquals;
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/keyword_filter.dart';

import 'models.dart' show Comment;

KeywordFilter? _lastFilter;

/// Keep a single compiled snapshot. Re-read typed values so in-place edits,
/// synchronization and rule mode changes all take effect on the next page.
KeywordFilter currentCommentFilter() {
  final filter = KeywordFilter.fromSettings(appdata.settings, comments: true);
  final previous = _lastFilter;
  if (previous != null && listEquals(previous.rules, filter.rules)) {
    return previous;
  }
  return _lastFilter = filter;
}

/// Resolve the current rules once per incoming page, after the source returns.
/// The preview, full comments and chapter replies use the same text projection.
List<Comment> visibleComments(List<Comment> comments) {
  if (comments.isEmpty) return comments;
  final filter = currentCommentFilter();
  if (filter.rules.isEmpty) return comments;
  return comments
      .where((comment) => !filter.blocksComment(comment.content))
      .toList(growable: false);
}
