import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism show TextButton;
import 'package:prism_ui/dialog.dart'
    as prism
    show AlertDialog, showFloatingDialog;
import 'package:venera_next/components/mobile_ui.dart';

Future<T?> showAgentDialog<T>({
  required BuildContext context,
  required String title,
  required Widget content,
  required String confirmLabel,
  required T Function() confirm,
  String cancelLabel = '取消',
  bool destructive = false,
  bool hasFields = false,
  Key? confirmKey,
}) {
  if (MobileUi.enabledOf(context)) {
    return prism.showFloatingDialog<T>(
      context: context,
      child: Builder(
        builder: (dialogContext) => prism.AlertDialog(
          title: title,
          destructive: destructive,
          hasFields: hasFields,
          actions: [
            prism.TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(cancelLabel),
            ),
            prism.TextButton(
              key: confirmKey,
              onPressed: () => Navigator.pop(dialogContext, confirm()),
              child: Text(confirmLabel),
            ),
          ],
          child: content,
        ),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: content,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(cancelLabel),
        ),
        FilledButton(
          key: confirmKey,
          onPressed: () => Navigator.pop(context, confirm()),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}
