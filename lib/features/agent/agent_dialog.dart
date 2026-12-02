import 'package:flutter/material.dart';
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
    return showMobileConfirmDialog<T>(
      context: context,
      title: title,
      content: content,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
      confirm: confirm,
      destructive: destructive,
      hasFields: hasFields,
      confirmKey: confirmKey,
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
