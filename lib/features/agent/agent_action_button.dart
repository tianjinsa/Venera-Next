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

class AgentRemoveAttachmentButton extends StatelessWidget {
  const AgentRemoveAttachmentButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.close, size: 16);
    if (MobileUi.enabledOf(context)) {
      return prism.IconButton(
        tooltip: label,
        onPressed: onPressed,
        icon: icon,
        style: prism.ButtonStyle.from(
          minimumSize: const Size.square(44),
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        ),
      );
    }
    return IconButton.filledTonal(
      tooltip: label,
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      padding: EdgeInsets.zero,
      icon: icon,
    );
  }
}
