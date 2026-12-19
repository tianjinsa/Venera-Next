import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/button.dart' as prism;
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:venera_next/foundation/translations.dart';

import 'chapter_navigation.dart';

/// Keeps only the last glyph for the exit animation. Hidden actions have no
/// pointer, keyboard or accessibility target, including during that animation.
class ReaderChapterNavigationButton extends StatefulWidget {
  const ReaderChapterNavigationButton({
    super.key,
    required this.action,
    this.usePrism = false,
  });
  final ReaderChapterNavigationAction? action;
  final bool usePrism;
  @override
  State<ReaderChapterNavigationButton> createState() =>
      _ReaderChapterNavigationButtonState();
}

class _ReaderChapterNavigationButtonState
    extends State<ReaderChapterNavigationButton> {
  bool _pointsLeft = false;
  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final visible = action?.isCurrent == true;
    if (visible) _pointsLeft = (action!.direction == -1) != action.reversed;
    final colors = Theme.of(context).colorScheme;
    final label =
        (action?.direction == -1 ? 'Previous chapter' : 'Next chapter').tl;
    final icon = Icon(
      _pointsLeft ? Icons.arrow_back_ios_outlined : Icons.arrow_forward_ios,
    );
    const size = 58.0;
    final padding = MediaQuery.paddingOf(context);
    final right = 16 + padding.right;
    final bottom = visible ? 36 + padding.bottom : -size;
    final button = IgnorePointer(
      ignoring: !visible,
      child: ExcludeFocus(
        excluding: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: SizedBox.square(
            dimension: size,
            child: widget.usePrism
                ? Center(
                    child: prism.TonalButtonTheme(
                      glass: prism.LiquidGlassScope.of(context),
                      child: prism.IconButton(
                        tooltip: label,
                        onPressed: visible ? action!.select : null,
                        icon: icon,
                      ),
                    ),
                  )
                : Material(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                    elevation: visible ? 2 : 0,
                    child: IconButton(
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(size),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        foregroundColor: colors.onPrimaryContainer,
                      ),
                      tooltip: label,
                      onPressed: visible ? action!.select : null,
                      icon: icon,
                    ),
                  ),
          ),
        ),
      ),
    );

    // Keep the stack's layout fixed even during a reversal. The translation
    // moves the hit target with the glyph; the gates above retire it on exit.
    return Positioned.fill(
      child: RepaintBoundary(
        child: ClipRect(
          child: Align(
            alignment: Alignment.bottomRight,
            child: AnimatedSlide(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              offset: Offset(-right / size, -bottom / size),
              child: button,
            ),
          ),
        ),
      ),
    );
  }
}
