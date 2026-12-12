import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera_next/foundation/translations.dart';

/// Content for an existing reader viewport. The reader owns the title, back
/// action and route. A single gallery page may also offer an inline exit when
/// the menu has disappeared and its image is still in flight.
class ReaderLoadStatus extends StatelessWidget {
  const ReaderLoadStatus({
    super.key,
    required this.onBack,
    this.child,
    this.progress,
    this.page = false,
  });

  final VoidCallback onBack;
  final Widget? child;
  final double? progress;
  final bool page;

  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, page ? 0 : 56, 16, 40),
        child: Column(
          children: [
            Expanded(
              child: child == null
                  ? const SizedBox.expand()
                  : LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: child,
                        ),
                      ),
                    ),
            ),
            if (page || child == null)
              Row(
                children: [
                  if (page)
                    IconButton(
                      tooltip: 'Back'.tl,
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back),
                    ),
                  if (child == null)
                    Expanded(
                      child: LinearProgressIndicator(
                        key: const ValueKey('reader-load-progress'),
                        value: progress,
                        minHeight: 3,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
    // Preloaded neighbours must not acquire focus from the live viewport.
    if (page) return content;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onBack},
      child: Focus(autofocus: true, child: content),
    );
  }
}
