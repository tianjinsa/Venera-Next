import 'package:flutter/material.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/mobile_large_sheet.dart';

Future<T?> showAgentMobileSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showMobileLargeSheet<T>(context: context, builder: builder);

/// Keep the reader and its controls on the same route as the sheet gesture.
Future<void> showAgentAttachmentPreview({
  required BuildContext context,
  required String title,
  required String subtitle,
  required String closeLabel,
  required Widget Function(bool mobile) content,
}) {
  Widget panel(BuildContext context, bool mobile) => Column(
    children: [
      ListTile(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle),
        trailing: mobile
            ? MobileToolbarButton(
                label: closeLabel,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              )
            : IconButton(
                tooltip: closeLabel,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
      ),
      Expanded(child: content(mobile)),
    ],
  );
  if (MobileUi.enabledOf(context)) {
    return showAgentMobileSheet<void>(
      context: context,
      builder: (context) => panel(context, true),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: panel(context, false),
      ),
    ),
  );
}
