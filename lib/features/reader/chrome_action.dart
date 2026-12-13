import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/theme_data.dart' as prism;

/// A toolbar command. On mobile only the glyph sits over the comic, so the
/// buttons never need to sample the moving image or swap press recognizers.
class ReaderChromeAction extends StatelessWidget {
  const ReaderChromeAction({
    super.key,
    required this.overArtwork,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.selected = false,
  });

  final bool overArtwork, selected;
  final String label;
  final Widget icon;
  final VoidCallback? onPressed;

  static const shadows = [
    Shadow(color: Colors.black, blurRadius: 3),
    Shadow(color: Colors.black, blurRadius: 1),
  ];

  @override
  Widget build(BuildContext context) {
    if (!overArtwork) {
      return IconButton(
        tooltip: label,
        color: selected ? Theme.of(context).colorScheme.primary : null,
        icon: icon,
        onPressed: onPressed,
      );
    }
    // Keep ink and keyboard focus feedback above the artwork, local to each
    // target. The spaces between targets remain available to page gestures.
    return Material(
      type: MaterialType.transparency,
      child: IconButton(
        tooltip: label,
        isSelected: selected,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          animationDuration: Duration.zero,
          minimumSize: const Size.square(44),
          fixedSize: const Size.square(44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: selected ? Colors.amberAccent : Colors.white,
          disabledForegroundColor: Colors.white54,
          backgroundColor: Colors.transparent,
          focusColor: Colors.black45,
          highlightColor: Colors.black26,
        ),
        icon: IconTheme.merge(
          data: const IconThemeData(shadows: shadows),
          child: icon,
        ),
      ),
    );
  }
}

/// Controls on the chapter and comment surfaces keep their own Prism style.
class ReaderPanelAction extends StatelessWidget {
  const ReaderPanelAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.selected = false,
  });

  final bool selected;
  final String label;
  final Widget icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => prism.IconButton(
    key: ValueKey((onPressed != null, selected)),
    tooltip: label,
    icon: icon,
    isSelected: selected,
    onPressed: onPressed,
    style: prism.ButtonStyle.from(
      foregroundColor: selected
          ? prism.Theme.of(context).colorScheme.primary
          : null,
      minimumSize: const Size.square(48),
    ),
  );
}
