import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Split [text] into bounded chunks at line breaks. Boundaries depend only on
/// the preceding text, so a growing streamed text keeps every earlier chunk.
/// CRLF pairs and UTF-16 surrogate pairs are never split.
List<String> agentTextChunks(String text, {int size = 2048}) {
  if (text.length <= size) return [text];
  final chunks = <String>[];
  var start = 0;
  while (start < text.length) {
    var end = math.min(start + size, text.length);
    if (end < text.length) {
      // Search only this window, even for a megabyte-long JSON string.
      var lineEnd = end - 1;
      final earliest = start + size ~/ 2;
      while (lineEnd >= earliest && text.codeUnitAt(lineEnd) != 10) {
        lineEnd--;
      }
      if (lineEnd >= earliest) {
        end = lineEnd + 1;
      } else {
        // A very long line without breaks: only a complete window is final.
        final previous = text.codeUnitAt(end - 1);
        final next = text.codeUnitAt(end);
        if (previous == 13 && next == 10 ||
            previous >= 0xd800 &&
                previous <= 0xdbff &&
                next >= 0xdc00 &&
                next <= 0xdfff) {
          end--;
        }
      }
    }
    chunks.add(text.substring(start, end));
    start = end;
  }
  return chunks;
}

/// Selectable plain text that never claims vertical drags.
///
/// SelectableText wraps its content in its own vertical Scrollable, which wins
/// the drag gesture even when there is nothing to scroll, so a drag that starts
/// on it cannot move the surrounding conversation. A SelectionArea over plain
/// Text keeps long-press selection and copying while drags reach the list.
/// Long text is laid out in stable chunks so appending re-lays out only the
/// last one.
class AgentSelectableText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const AgentSelectableText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final chunks = agentTextChunks(text);
    return SelectionArea(
      child: chunks.length == 1
          ? Text(text, style: style)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < chunks.length; i++)
                  Text(
                    _trimChunk(chunks[i], i == chunks.length - 1),
                    key: ValueKey(i),
                    style: style,
                  ),
              ],
            ),
    );
  }
}

/// The next Text starts on a new line already; drop the separating newline so
/// chunk boundaries do not render an extra blank line.
String _trimChunk(String chunk, bool last) {
  if (last || !chunk.endsWith('\n')) return chunk;
  var end = chunk.length - 1;
  if (end > 0 && chunk.codeUnitAt(end - 1) == 13) end--;
  return chunk.substring(0, end);
}

final _listItem = RegExp(r'^([-*+]|\d{1,9}[.)])(\s|$)');

/// Split long Markdown into independently renderable chunks.
///
/// A chunk ends only before an unindented line that follows a blank line and
/// is outside a fenced code block, and is not a list item that could continue
/// a list. Boundaries depend only on the text before them, so a streamed
/// response keeps its earlier chunks and only the last one is parsed again.
List<String> agentMarkdownChunks(String text, {int size = 1500}) {
  return AgentMarkdownChunker(size: size).split(text);
}

/// Keep the fence and paragraph state at the last complete line. An unfinished
/// line may still turn into a list marker or a fence on the next update.
class AgentMarkdownChunker {
  AgentMarkdownChunker({this.size = 1500});
  final int size;
  final _complete = <String>[];
  String _previous = '';
  List<String> _chunks = const [''];

  /// Start of the latest append, or null after a non-prefix replacement.
  int? get appendStart => _appendStart;
  int? _appendStart;
  int _start = 0;
  int _lineStart = 0;
  String? _fence;
  bool _previousBlank = false;

  bool _boundary(String text, int end) {
    if (_fence != null ||
        !_previousBlank ||
        _lineStart - _start < size ||
        _lineStart == end) {
      return false;
    }
    final first = text.codeUnitAt(_lineStart);
    // Nine digits, delimiter and whitespace suffice to recognize a list.
    return first != 32 &&
        first != 9 &&
        !_listItem.hasMatch(
          text.substring(_lineStart, math.min(end, _lineStart + 12)),
        );
  }

  List<String> split(String text) {
    if (text == _previous) return _chunks;
    var searchFrom = _previous.length;
    _appendStart = text.startsWith(_previous) ? searchFrom : null;
    if (appendStart == null) {
      _complete.clear();
      _start = _lineStart = searchFrom = 0;
      _fence = null;
      _previousBlank = false;
    }
    _previous = text;
    var newline = text.indexOf('\n', searchFrom);
    while (newline >= 0) {
      if (_boundary(text, newline)) {
        _complete.add(text.substring(_start, _lineStart));
        _start = _lineStart;
      }
      final line = text.substring(_lineStart, newline).trimLeft();
      if (_fence == null) {
        if (line.startsWith('```') || line.startsWith('~~~')) {
          _fence = line.substring(0, 3);
        }
      } else if (line.startsWith(_fence!)) {
        _fence = null;
      }
      _previousBlank = line.isEmpty;
      _lineStart = newline + 1;
      newline = text.indexOf('\n', _lineStart);
    }
    final provisional = _boundary(text, text.length);
    return _chunks = [
      ..._complete,
      if (provisional) text.substring(_start, _lineStart),
      text.substring(provisional ? _lineStart : _start),
    ];
  }
}
