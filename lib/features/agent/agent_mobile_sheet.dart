import 'package:flutter/material.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:prism_ui/list_row.dart' as prism;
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
  double desktopMaxWidth = double.infinity,
}) {
  Widget panel(BuildContext context, bool mobile) {
    final name = Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
    final size = Text(subtitle);
    void close() => Navigator.pop(context);
    return Column(
      children: [
        if (mobile)
          prism.ListRow(
            title: name,
            subtitle: size,
            trailing: MobileToolbarButton(
              label: closeLabel,
              icon: const Icon(Icons.close),
              onPressed: close,
            ),
          )
        else
          ListTile(
            title: name,
            subtitle: size,
            trailing: IconButton(
              tooltip: closeLabel,
              icon: const Icon(Icons.close),
              onPressed: close,
            ),
          ),
        Expanded(child: content(mobile)),
      ],
    );
  }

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
        constraints: BoxConstraints(maxWidth: desktopMaxWidth),
        child: panel(context, false),
      ),
    ),
  );
}
