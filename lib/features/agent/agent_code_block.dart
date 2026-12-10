import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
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
    final style = styleSheet.code!;
    return _CodeBlock(
      text: code.endsWith('\n') ? code.substring(0, code.length - 1) : code,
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
    required this.padding,
    required this.style,
    required this.strut,
    required this.scaler,
  });

  final String text;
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
  List<({String text, Text view})> _paragraphs = [];
  Widget? _content;

  @override
  void didUpdateWidget(_CodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style ||
        oldWidget.strut != widget.strut ||
        oldWidget.scaler != widget.scaler) {
      _paragraphs = [];
      _content = null;
    }
    if (oldWidget.text != widget.text) _content = null;
  }

  Widget _buildParagraphs() {
    final text = widget.text;
    final paragraphs = <({String text, Text view})>[];
    var start = 0;
    while (true) {
      // A line can be longer than the target size. Never wrap or split one.
      final newline = text.indexOf('\n', (start + 768).clamp(0, text.length));
      final end = newline < 0 ? text.length : newline;
      final slice = text.substring(start, end);
      final index = paragraphs.length;
      if (index < _paragraphs.length && _paragraphs[index].text == slice) {
        paragraphs.add(_paragraphs[index]);
      } else {
        paragraphs.add((
          text: slice,
          view: Text.rich(
            TextSpan(text: slice, style: widget.style),
            strutStyle: widget.strut,
            textScaler: widget.scaler,
          ),
        ));
      }
      if (newline < 0) break;
      start = end + 1;
    }
    _paragraphs = paragraphs;
    return SelectionContainer(
      delegate: _selection,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final paragraph in paragraphs) paragraph.view],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _scroll,
    child: SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: _content ??= _buildParagraphs(),
    ),
  );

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
