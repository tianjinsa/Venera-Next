import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:venera_next/components/mobile_ui.dart';

/// Compact, independently expandable activity. Explicit storage identifiers
/// keep expansion state separate from the scroll positions of selectable text.
class AgentDisclosure extends StatefulWidget {
  final String storageId;
  final String label;
  final Widget leading;
  final WidgetBuilder builder;
  final String? detail;
  final bool initiallyExpanded;
  final String? resetToken;
  final Color? color;
  final Widget? trailing;

  /// When true, [builder] returns a sliver in the surrounding scroll viewport.
  final bool sliver;
  const AgentDisclosure({
    super.key,
    required this.storageId,
    required this.label,
    required this.leading,
    required this.builder,
    this.detail,
    this.initiallyExpanded = false,
    this.resetToken,
    this.color,
    this.trailing,
    this.sliver = false,
  });

  @override
  State<AgentDisclosure> createState() => _AgentDisclosureState();
}

class _DisclosureMemory {
  final bool expanded;
  final String? token;
  const _DisclosureMemory(this.expanded, this.token);
}

class _AgentDisclosureState extends State<AgentDisclosure> {
  bool _expanded = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _restore();
      _initialized = true;
    }
  }

  void _restore() {
    final saved = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: 'agent-disclosure:${widget.storageId}');
    _expanded = saved is _DisclosureMemory && saved.token == widget.resetToken
        ? saved.expanded
        : widget.initiallyExpanded;
  }

  void _remember() => PageStorage.maybeOf(context)?.writeState(
    context,
    _DisclosureMemory(_expanded, widget.resetToken),
    identifier: 'agent-disclosure:${widget.storageId}',
  );

  @override
  void didUpdateWidget(covariant AgentDisclosure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storageId != widget.storageId) {
      _restore();
    } else if (oldWidget.resetToken != widget.resetToken) {
      _expanded = widget.initiallyExpanded;
      _remember();
    }
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    void toggle() {
      setState(() => _expanded = !_expanded);
      _remember();
    }

    final mobile = MobileUi.enabledOf(context);
    final leading = IconTheme(
      data: IconThemeData(color: color, size: mobile ? 18 : 15),
      child: widget.leading,
    );
    final chevron = AnimatedRotation(
      turns: _expanded ? .25 : 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      child: const Icon(Icons.chevron_right, size: 16),
    );
    final label = Text(
      widget.label,
      style: mobile
          ? Theme.of(context).textTheme.labelLarge?.copyWith(color: color)
          : const TextStyle(fontSize: 13),
    );
    final detail = widget.detail?.isNotEmpty == true
        ? Text(
            widget.detail!,
            maxLines: mobile ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: color),
          )
        : null;
    final key = ValueKey('toggle-${widget.storageId}');
    final header = Row(
      children: [
        Expanded(
          child: Semantics(
            expanded: _expanded,
            child: mobile
                ? prism.TextButton(
                    key: key,
                    onPressed: toggle,
                    style: prism.ButtonStyle.from(
                      foregroundColor: color,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      minimumSize: const Size(44, 44),
                    ),
                    child: Row(
                      children: [
                        leading,
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [label, if (detail != null) detail],
                          ),
                        ),
                        const SizedBox(width: 4),
                        chevron,
                      ],
                    ),
                  )
                : TextButton(
                    key: key,
                    onPressed: toggle,
                    style: TextButton.styleFrom(
                      foregroundColor: color,
                      minimumSize: const Size(40, 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      alignment: Alignment.centerLeft,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        leading,
                        const SizedBox(width: 8),
                        Flexible(child: label),
                        if (detail != null) ...[
                          const SizedBox(width: 8),
                          Flexible(child: detail),
                        ],
                        const SizedBox(width: 4),
                        chevron,
                      ],
                    ),
                  ),
          ),
        ),
        if (widget.trailing != null) widget.trailing!,
      ],
    );
    if (widget.sliver) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: header),
          if (_expanded) widget.builder(context),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, if (_expanded) widget.builder(context)],
    );
  }
}
