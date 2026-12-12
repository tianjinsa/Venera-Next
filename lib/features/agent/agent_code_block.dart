import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/github-dark.dart';
import 'package:re_highlight/styles/github.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

/// Keep Markdown's parsed code, decoration and one horizontal scroll surface.
/// Lay out complete lines in reusable paragraphs as the parser's tail grows.
class AgentCodeBlockBuilder extends MarkdownElementBuilder {
  AgentCodeBlockBuilder(this.styleSheet);

  final MarkdownStyleSheet styleSheet;

  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final code = element.textContent;
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.copyWith(
      color: theme.colorScheme.onSurface,
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Roboto Mono', 'Courier New'],
      fontSize: styleSheet.code!.fontSize,
    );
    final codeElement = element.children?.firstOrNull;
    final marker = codeElement is md.Element
        ? codeElement.attributes['class']
        : null;
    final language = marker != null && marker.startsWith('language-')
        ? marker.substring('language-'.length)
        : null;
    return _CodeBlock(
      text: code.endsWith('\n') ? code.substring(0, code.length - 1) : code,
      language: language,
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
    required this.text,
    required this.language,
    required this.brightness,
    required this.padding,
    required this.style,
    required this.strut,
    required this.scaler,
  });

  final String text;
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
  static final _highlighter = Highlight()
    ..registerLanguages(builtinAllLanguages);

  final _paragraphs = <({int start, Text view})>[];
  String _previous = '';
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
      _previous = '';
      _content = null;
    }
    if (oldWidget.text != widget.text) _content = null;
  }

  TextSpan _format(String text) {
    final language = switch (widget.language?.toLowerCase()) {
      'shell' => 'bash',
      'c++' => 'cpp',
      final language => language,
    };
    // Keep unusually long unbroken lines from monopolizing the UI isolate.
    if (language == null ||
        text.length > 8192 ||
        _highlighter.getLanguage(language) == null) {
      return TextSpan(text: text);
    }
    final renderer = TextSpanRenderer(
      null,
      widget.brightness == Brightness.dark ? githubDarkTheme : githubTheme,
    );
    _highlighter.highlight(code: text, language: language).render(renderer);
    return renderer.span ?? TextSpan(text: text);
  }

  Widget _buildParagraphs() {
    final text = widget.text;
    if (!text.startsWith(_previous)) _paragraphs.clear();
    // Only the last paragraph can extend or acquire a new line boundary.
    var start = _paragraphs.isEmpty ? 0 : _paragraphs.removeLast().start;
    while (true) {
      // A line can be longer than the target size. Never wrap or split one.
      final newline = text.indexOf('\n', (start + 768).clamp(0, text.length));
      final end = newline < 0 ? text.length : newline;
      final slice = text.substring(start, end);
      _paragraphs.add((
        start: start,
        view: Text.rich(
          _format(slice),
          style: widget.style,
          strutStyle: widget.strut,
          textScaler: widget.scaler,
        ),
      ));
      if (newline < 0) break;
      start = end + 1;
    }
    _previous = text;
    return SelectionContainer(
      delegate: _selection,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final paragraph in _paragraphs) paragraph.view],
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
