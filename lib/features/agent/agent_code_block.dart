import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:re_highlight/styles/github-dark.dart';
import 'package:re_highlight/styles/github.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import 'agent_markdown.dart';

/// Keep Markdown's parsed code, decoration and one horizontal scroll surface.
/// Lay out complete lines in reusable paragraphs as the parser's tail grows.
class AgentCodeBlockBuilder extends MarkdownElementBuilder {
  AgentCodeBlockBuilder(this.styleSheet, this.paragraphs, this.storageId);

  final (AgentPartKey, int) storageId;
  final _indices = <md.Element, int>{};

  final Map<md.Element, List<AgentCodeParagraph>> paragraphs;

  final MarkdownStyleSheet styleSheet;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final code = agentCodeText(element);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.copyWith(
      color: theme.colorScheme.onSurface,
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Roboto Mono', 'Courier New'],
      fontSize: styleSheet.code!.fontSize,
    );
    final index = _indices.putIfAbsent(element, () => _indices.length);
    return _CodeBlock(
      key: PageStorageKey((storageId, index)),
      text: code,
      paragraphs: paragraphs[element]!,
      language: agentCodeLanguage(element),
      brightness: theme.brightness,
      padding: styleSheet.codeblockPadding!,
      style: style,
      scaler: styleSheet.textScaler,
      strut: StrutStyle(
        fontFamily: style.fontFamily,
        fontSize: style.fontSize ?? styleSheet.p?.fontSize,
        height: style.height ?? styleSheet.p?.height,
        leading: 0,
        forceStrutHeight: true,
      ),
    );
  }
}

class _CodeBlock extends StatefulWidget {
  const _CodeBlock({
    required super.key,
    required this.text,
    required this.paragraphs,
    required this.language,
    required this.brightness,
    required this.padding,
    required this.style,
    required this.strut,
    required this.scaler,
  });

  final String text;
  final List<AgentCodeParagraph> paragraphs;
  final String? language;
  final Brightness brightness;
  final EdgeInsets padding;
  final TextStyle style;
  final StrutStyle strut;
  final TextScaler? scaler;

  @override
  State<_CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<_CodeBlock> {
  final _scroll = ScrollController();
  final _selection = _CodeSelection();
  final _paragraphs = <(String, Text)>[];
  // Don't collapse an already visible fence midway through a stream.
  late bool _expanded =
      !_long ||
      PageStorage.maybeOf(
            context,
          )?.readState(context, identifier: widget.key) ==
          true;
  bool get _long =>
      widget.paragraphs.length > 12 ||
      '\n'.allMatches(widget.text).take(32).length == 32;
  bool get _collapsed => !_expanded && _long;

  // Paragraph boundaries depend on character count. Clip actual lines and
  // their existing syntax spans, including a token crossing the first line.
  List<AgentCodeParagraph> _preview() {
    final tail = <AgentCodeParagraph>[];
    var remaining = 4;
    for (final part in widget.paragraphs.reversed) {
      var start = part.text.length;
      while (remaining > 0) {
        remaining--;
        start = start == 0 ? -1 : part.text.lastIndexOf('\n', start - 1);
        if (start < 0) break;
      }
      if (start < 0) {
        tail.add(part);
      } else {
        final text = part.text.substring(start + 1);
        final tokens = <AgentToken>[];
        var length = text.length;
        for (final (scope, token) in part.tokens.reversed) {
          if (length == 0) break;
          final offset = (token.length - length).clamp(0, token.length);
          tokens.add((scope, token.substring(offset)));
          length -= token.length - offset;
        }
        tail.add((text: text, tokens: tokens.reversed.toList()));
      }
      if (remaining == 0) break;
    }
    return tail.reversed.toList();
  }

  Widget? _content;

  @override
  void didUpdateWidget(_CodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style ||
        oldWidget.strut != widget.strut ||
        oldWidget.scaler != widget.scaler ||
        oldWidget.language != widget.language ||
        oldWidget.brightness != widget.brightness) {
      _paragraphs.clear();
      _content = null;
    }
    if (oldWidget.text != widget.text) _content = null;
  }

  TextSpan _format(AgentCodeParagraph paragraph) {
    if (paragraph.tokens.isEmpty) return TextSpan(text: paragraph.text);
    final theme = widget.brightness == Brightness.dark
        ? githubDarkTheme
        : githubTheme;
    return TextSpan(
      children: [
        for (final (scope, text) in paragraph.tokens)
          TextSpan(text: text, style: theme[scope]),
      ],
    );
  }

  Widget _buildParagraphs() {
    final parts = _collapsed ? _preview() : widget.paragraphs;
    // Keep laid-out complete paragraphs across stream updates. A very large
    // fence initially exposes its newest lines and still copies the full code.
    var retained = 0;
    while (retained < _paragraphs.length &&
        retained < parts.length &&
        _paragraphs[retained].$1 == parts[retained].text) {
      retained++;
    }
    _paragraphs.length = retained;
    for (final part in parts.skip(retained)) {
      _paragraphs.add((
        part.text,
        Text.rich(
          _format(part),
          style: widget.style,
          strutStyle: widget.strut,
          textScaler: widget.scaler,
        ),
      ));
    }
    return SelectionContainer(
      delegate: _selection,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final paragraph in _paragraphs) paragraph.$2],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectionContainer.disabled(
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.language ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy'.tl,
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: widget.text)),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: widget.padding,
            child: _content ??= _buildParagraphs(),
          ),
        ),
        if (_collapsed)
          SelectionContainer.disabled(
            child: TextButton(
              onPressed: () => setState(() {
                PageStorage.maybeOf(
                  context,
                )?.writeState(context, true, identifier: widget.key);
                _expanded = true;
                _paragraphs.clear();
                _content = null;
              }),
              child: const Text('展开全部代码'),
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _selection.dispose();
    super.dispose();
  }
}

class _CodeSelection extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    // The line break at each paragraph boundary is represented by layout.
    // Put it back when a selection spans the boundary.
    final parts = [
      for (final selectable in selectables)
        if (selectable.getSelectedContent() case final content?)
          content.plainText,
    ];
    return parts.isEmpty ? null : SelectedContent(plainText: parts.join('\n'));
  }
}
