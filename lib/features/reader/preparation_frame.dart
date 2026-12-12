import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera_next/foundation/translations.dart';

/// Chapter preparation has no reader chrome. Keep a standalone exit wired
/// to the current owner instead of introducing another route or image viewer.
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
    final colors = Theme.of(context).colorScheme;
    final content = Stack(
      fit: StackFit.expand,
      children: [
        if (child != null)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 48),
              child: LayoutBuilder(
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
          )
        else
          Center(
            child: page
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      key: const ValueKey('reader-image-progress'),
                      backgroundColor: colors.surfaceContainerHigh,
                      value: progress,
                    ),
                  )
                : const CircularProgressIndicator(
                    key: ValueKey('reader-load-progress'),
                  ),
          ),
        SafeArea(
          child: Align(
            alignment: page ? Alignment.bottomLeft : Alignment.topLeft,
            child: IconButton(
              key: page ? null : const ValueKey('reader-preparation-back'),
              tooltip: 'Back'.tl,
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back),
            ),
          ),
        ),
      ],
    );
    // A preloaded gallery neighbour must never claim keyboard focus.
    if (page) return content;
    return Material(
      color: colors.surface,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): onBack},
        child: Focus(autofocus: true, child: content),
      ),
    );
  }
}
