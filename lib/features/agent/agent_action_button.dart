import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:venera_next/components/mobile_ui.dart';

class AgentActionButton extends StatelessWidget {
  const AgentActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final text = Text(label);
    final glyph = icon == null ? null : Icon(icon, size: 18);
    if (MobileUi.enabledOf(context)) {
      final key = ValueKey(onPressed != null);
      if (glyph == null) {
        return primary
            ? prism.FilledButton(key: key, onPressed: onPressed, child: text)
            : prism.TextButton(key: key, onPressed: onPressed, child: text);
      }
      return primary
          ? prism.FilledButton.icon(
              key: key,
              onPressed: onPressed,
              icon: glyph,
              label: text,
            )
          : prism.TextButton.icon(
              key: key,
              onPressed: onPressed,
              icon: glyph,
              label: text,
            );
    }
    if (glyph == null) {
      return primary
          ? FilledButton(onPressed: onPressed, child: text)
          : TextButton(onPressed: onPressed, child: text);
    }
    return primary
        ? FilledButton.icon(onPressed: onPressed, icon: glyph, label: text)
        : TextButton.icon(onPressed: onPressed, icon: glyph, label: text);
  }
}
