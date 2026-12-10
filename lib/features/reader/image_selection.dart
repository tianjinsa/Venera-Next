import 'dart:async';
import 'package:flutter/material.dart';
import 'package:venera_next/components/app_dialog.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';

/// Owns one selection overlay and completes its waiter on replacement/disposal.
class ReaderImageSelectionOverlay {
  OverlayEntry? _entry;
  Completer<Offset?>? _result;
  bool _disposed = false;

  Future<Offset?> show(BuildContext context, {bool useMobileSurface = false}) {
    if (_disposed) return Future.value(null);
    _dismiss();
    final result = _result = Completer<Offset?>();
    final entry = _entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: _SelectImageOverlayContent(
          onTap: _dismiss,
          useMobileSurface: useMobileSurface,
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    return result.future;
  }

  void _dismiss([Offset? location]) {
    final entry = _entry;
    final result = _result;
    _entry = null;
    _result = null;
    if (result != null && !result.isCompleted) result.complete(location);
    entry?.remove();
    entry?.dispose();
  }

  void dispose() {
    _disposed = true;
    _dismiss();
  }

  /// End the current selection while allowing a later export after recovery.
  void cancel() => _dismiss();
}

class _SelectImageOverlayContent extends StatelessWidget {
  const _SelectImageOverlayContent({
    required this.onTap,
    required this.useMobileSurface,
  });
  final void Function(Offset) onTap;
  final bool useMobileSurface;

  @override
  Widget build(BuildContext context) {
    final label = Container(
      width: 232,
      constraints: const BoxConstraints(minHeight: 42),
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          const Icon(Icons.info_outline),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              "Click to select an image".tl,
              style: TextStyle(
                fontSize: 16,
                color: context.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => onTap(details.globalPosition),
      child: ColoredBox(
        color: Colors.black.withAlpha(50),
        child: SafeArea(
          top: useMobileSurface,
          bottom: false,
          left: useMobileSurface,
          right: useMobileSurface,
          child: Align(
            alignment: const Alignment(0, -0.8),
            child: useMobileSurface
                ? MobileFloatingSurface(
                    allowGlass: false,
                    menu: true,
                    child: label,
                  )
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.colorScheme.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: context.colorScheme.outlineVariant,
                      ),
                    ),
                    child: label,
                  ),
          ),
        ),
      ),
    );
  }
}
