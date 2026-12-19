import 'package:flutter/material.dart';
import 'package:prism_ui/card.dart' as prism show Card;
import 'package:prism_ui/common_button.dart'
    as prism
    show ButtonStyle, TextButton;
import 'package:prism_ui/list_row.dart' as prism show ListRow;
import 'package:prism_ui/popup.dart' as prism show PopupMenuItem;
import 'package:prism_ui/shape.dart' as prism show AppShape;
import 'package:prism_ui/search_field.dart' as prism show SearchField;
import 'package:venera_next/components/mobile_ui.dart';

import 'agent_models.dart';

class AgentHistoryPanel extends StatefulWidget {
  final List<AgentConversation> conversations;
  final String currentId;
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final AgentHistorySearchState searchState;
  final VoidCallback onNew;
  final VoidCallback? close;
  final bool mobile;
  final ValueChanged<AgentConversation> onSelect;
  final ValueChanged<AgentConversation> onRename;
  final Future<bool> Function(List<AgentConversation>) onDelete;
  const AgentHistoryPanel({
    super.key,
    required this.conversations,
    required this.currentId,
    required this.search,
    required this.onSearch,
    this.searchState = AgentHistorySearchState.ready,
    required this.onNew,
    this.close,
    this.mobile = false,
    required this.onSelect,
    required this.onRename,
    required this.onDelete,
  });

  @override
  State<AgentHistoryPanel> createState() => _AgentHistoryPanelState();
}

class _AgentHistoryPanelState extends State<AgentHistoryPanel> {
  bool _selecting = false;
  bool _deleting = false;
  var _selected = <String>{};
  int _selectedBytes = 0;

  bool get _searching =>
      widget.searchState == AgentHistorySearchState.searching;
  bool get _ready => widget.searchState == AgentHistorySearchState.ready;
  bool get _canSelectAll =>
      _ready && !_deleting && widget.conversations.isNotEmpty;
  bool get _canDelete => _ready && !_deleting && _selected.isNotEmpty;

  // Keep the previous rows in place during a short search. They must not
  // respond to taps, keyboard or accessibility actions for a different query.
  Widget _results({required IndexedWidgetBuilder itemBuilder}) {
    final count = widget.conversations.length;
    return ExcludeFocus(
      excluding: _searching,
      child: widget.mobile
          ? SliverSemantics(
              excludeSemantics: _searching,
              sliver: SliverIgnorePointer(
                ignoring: _searching,
                sliver: SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.builder(
                    itemCount: count,
                    itemBuilder: itemBuilder,
                  ),
                ),
              ),
            )
          : ExcludeSemantics(
              excluding: _searching,
              child: IgnorePointer(
                ignoring: _searching,
                child: ListView.builder(
                  itemCount: count,
                  itemBuilder: itemBuilder,
                ),
              ),
            ),
    );
  }

  bool get _showEmpty =>
      widget.conversations.isEmpty ||
      widget.searchState == AgentHistorySearchState.failed;

  Widget get _progress => SizedBox(
    height: 2,
    child: _searching
        ? const LinearProgressIndicator(semanticsLabel: '正在搜索对话')
        : null,
  );

  Widget get _empty => Center(
    child: switch (widget.searchState) {
      AgentHistorySearchState.failed => TextButton(
        onPressed: () => widget.onSearch(widget.search.text),
        child: const Text('搜索失败，点击重试'),
      ),
      AgentHistorySearchState.searching => const SizedBox.shrink(),
      AgentHistorySearchState.ready => const Text('没有匹配的对话'),
    },
  );

  @override
  void didUpdateWidget(covariant AgentHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selected.isEmpty ||
        identical(oldWidget.conversations, widget.conversations)) {
      return;
    }
    _replaceSelection(
      widget.conversations.where((c) => _selected.contains(c.id)),
    );
  }

  // Only a result change or select-all needs to visit every conversation.
  // New snapshots may have different storage totals for the same IDs.
  void _replaceSelection(Iterable<AgentConversation> rows) {
    final next = <String>{};
    var bytes = 0;
    for (final c in rows) {
      if (next.add(c.id)) bytes += c.storageBytes;
    }
    _selected = next;
    _selectedBytes = bytes;
  }

  void _toggle(AgentConversation conversation) {
    if (_deleting || !_ready) return;
    setState(() {
      _selecting = true;
      if (_selected.remove(conversation.id)) {
        _selectedBytes -= conversation.storageBytes;
      } else {
        _selected.add(conversation.id);
        _selectedBytes += conversation.storageBytes;
      }
    });
  }

  Future<void> _delete() async {
    if (!_canDelete) return;
    final selected = widget.conversations
        .where((c) => _selected.contains(c.id))
        .toList();
    if (selected.isEmpty) return;
    setState(() => _deleting = true);
    try {
      if (await widget.onDelete(selected) && mounted) {
        setState(() {
          _replaceSelection(const []);
          _selecting = false;
        });
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  void _toggleMode() => setState(() {
    _selecting = !_selecting;
    _replaceSelection(const []);
  });

  void _toggleAll(bool all) => setState(() {
    _replaceSelection(all ? const [] : widget.conversations);
  });

  Widget _mobileContent(BuildContext context, bool all) {
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const ValueKey('agent-history-mobile-scroll'),
      primary: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          sliver: SliverToBoxAdapter(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selecting ? '已选 ${_selected.length} 段' : '历史对话',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    if (_selecting)
                      MobileToolbarButton(
                        key: const ValueKey('agent-history-manage'),
                        label: '退出多选',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: _deleting ? null : _toggleMode,
                      ),
                    if (!_selecting)
                      MobileToolbarButton(
                        label: widget.close == null ? '新对话' : '关闭',
                        icon: Icon(
                          widget.close == null ? Icons.add : Icons.close,
                        ),
                        onPressed: widget.close ?? widget.onNew,
                      ),
                    if (!_selecting)
                      MobileMenuButton(
                        key: const ValueKey('agent-history-more'),
                        items: [
                          prism.PopupMenuItem(
                            label: '管理对话',
                            onPressed: _canSelectAll ? _toggleMode : null,
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ExcludeFocus(
                  excluding: _deleting,
                  child: IgnorePointer(
                    ignoring: _deleting,
                    child: prism.SearchField(
                      controller: widget.search,
                      onChanged: widget.onSearch,
                      hintText: '搜索对话',
                      fill: theme.colorScheme.surfaceContainerHigh,
                    ),
                  ),
                ),
                _progress,
                if (_selecting) ...[
                  const SizedBox(height: 8),
                  Text(
                    '所选内容约 ${agentFormatBytes(_selectedBytes)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      // Remount only the button on state changes: the
                      // pinned Prism button notifies its press surface during
                      // didUpdateWidget when enabled changes.
                      KeyedSubtree(
                        key: const ValueKey('agent-history-select-all'),
                        child: prism.TextButton(
                          key: ValueKey(_canSelectAll),
                          onPressed: _canSelectAll
                              ? () => _toggleAll(all)
                              : null,
                          child: Text(all ? '取消全选' : '全选结果'),
                        ),
                      ),
                      KeyedSubtree(
                        key: const ValueKey('agent-history-delete-selected'),
                        child: prism.TextButton.icon(
                          key: ValueKey(_canDelete),
                          onPressed: _canDelete ? _delete : null,
                          style: prism.ButtonStyle.from(
                            foregroundColor: theme.colorScheme.error,
                          ),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: Text(_deleting ? '删除中' : '删除所选'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_showEmpty)
          SliverFillRemaining(hasScrollBody: false, child: _empty)
        else
          _results(
            itemBuilder: (_, index) => _mobileRow(widget.conversations[index]),
          ),
      ],
    );
  }

  Widget _mobileRow(AgentConversation conversation) {
    final date = DateTime.fromMillisecondsSinceEpoch(conversation.updatedAt);
    final selected = _selecting
        ? _selected.contains(conversation.id)
        : conversation.id == widget.currentId;
    final current = selected && !_selecting;
    final colors = Theme.of(context).colorScheme;
    final VoidCallback? onLongPress = _deleting
        ? null
        : () => _toggle(conversation);
    return Padding(
      key: ValueKey('history-${conversation.id}'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        selected: selected,
        onLongPress: onLongPress,
        child: GestureDetector(
          excludeFromSemantics: true,
          onLongPress: onLongPress,
          child: Stack(
            children: [
              prism.Card(
                padding: EdgeInsets.zero,
                isSelected: selected,
                onPressed: _deleting
                    ? null
                    : () => _selecting
                          ? _toggle(conversation)
                          : widget.onSelect(conversation),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: current
                        ? colors.primary.withValues(alpha: .16)
                        : Colors.transparent,
                    shape: prism.AppShape.md,
                  ),
                  child: prism.ListRow(
                    minVerticalPadding: 8,
                    leading: !_selecting
                        ? null
                        : Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked,
                            size: 20,
                          ),
                    title: Text(conversation.title),
                    subtitle: Text(
                      '${date.month}/${date.day} · ${conversation.messageCount} 条消息'
                      '\n约 ${agentFormatBytes(conversation.storageBytes)}',
                      key: ValueKey('history-size-${conversation.id}'),
                    ),
                    trailing: _selecting
                        ? null
                        : MobileMenuButton(
                            label: '对话选项',
                            items: [
                              prism.PopupMenuItem(
                                label: '重命名',
                                onPressed: () => widget.onRename(conversation),
                              ),
                              prism.PopupMenuItem(
                                label: '选择对话',
                                onPressed: () => _toggle(conversation),
                              ),
                              prism.PopupMenuItem(
                                label: '删除',
                                onPressed: () =>
                                    widget.onDelete([conversation]),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
              if (current)
                Positioned(
                  left: 0,
                  top: 0,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: DecoratedBox(
                        key: const ValueKey('agent-history-current'),
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          color: colors.onPrimary,
                          size: 16,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final all =
        widget.conversations.isNotEmpty &&
        _selected.length == widget.conversations.length;
    if (widget.mobile) return _mobileContent(context, all);
    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  _selecting ? '已选 ${_selected.length} 段' : '历史对话',
                  style: const TextStyle(fontSize: 18),
                ),
              ),
              IconButton(
                key: const ValueKey('agent-history-manage'),
                tooltip: _selecting ? '退出多选' : '管理对话',
                onPressed: _deleting ? null : _toggleMode,
                icon: Icon(
                  _selecting ? Icons.close : Icons.checklist_rounded,
                  size: 20,
                ),
              ),
              if (!_selecting)
                IconButton(
                  tooltip: widget.close == null ? '新对话' : '关闭',
                  onPressed: widget.close ?? widget.onNew,
                  icon: Icon(
                    widget.close == null ? Icons.add : Icons.close,
                    size: 20,
                  ),
                ),
              const SizedBox(width: 4),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: TextField(
            controller: widget.search,
            onChanged: widget.onSearch,
            enabled: !_deleting,
            decoration: InputDecoration(
              hintText: '搜索对话',
              prefixIcon: const Icon(Icons.search, size: 20),
              isDense: true,
              filled: true,
              fillColor: scheme.surfaceContainerHigh,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(32),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        _progress,
        if (_selecting)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '所选内容约 ${agentFormatBytes(_selectedBytes)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      key: const ValueKey('agent-history-select-all'),
                      onPressed: !_canSelectAll ? null : () => _toggleAll(all),
                      child: Text(all ? '取消全选' : '全选结果'),
                    ),
                    TextButton.icon(
                      key: const ValueKey('agent-history-delete-selected'),
                      onPressed: !_canDelete ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(_deleting ? '删除中' : '删除所选'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Expanded(
          child: _showEmpty
              ? _empty
              : _results(
                  itemBuilder: (_, index) {
                    final conversation = widget.conversations[index];
                    final date = DateTime.fromMillisecondsSinceEpoch(
                      conversation.updatedAt,
                    );
                    final selected = _selecting
                        ? _selected.contains(conversation.id)
                        : conversation.id == widget.currentId;
                    // Marked like the selected folder in the favorites page.
                    return Ink(
                      decoration: BoxDecoration(
                        color: selected
                            ? scheme.primaryContainer.withValues(alpha: .36)
                            : null,
                        border: Border(
                          left: BorderSide(
                            color: selected
                                ? scheme.primary
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: ListTile(
                        key: ValueKey('history-${conversation.id}'),
                        selected: selected,
                        contentPadding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
                        horizontalTitleGap: 6,
                        minLeadingWidth: 24,
                        leading: _selecting
                            ? Checkbox(
                                value: _selected.contains(conversation.id),
                                visualDensity: VisualDensity.compact,
                                onChanged: _deleting
                                    ? null
                                    : (_) => _toggle(conversation),
                              )
                            : null,
                        title: Text(
                          conversation.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${date.month}/${date.day} · ${conversation.messageCount} 条消息',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '约 ${agentFormatBytes(conversation.storageBytes)}',
                              key: ValueKey('history-size-${conversation.id}'),
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        onTap: _deleting
                            ? null
                            : () => _selecting
                                  ? _toggle(conversation)
                                  : widget.onSelect(conversation),
                        onLongPress: _deleting
                            ? null
                            : () => _toggle(conversation),
                        trailing: _selecting
                            ? null
                            : SizedBox(
                                width: 32,
                                child: PopupMenuButton<String>(
                                  tooltip: '对话选项',
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.more_horiz, size: 18),
                                  onSelected: (action) {
                                    if (action == 'delete') {
                                      widget.onDelete([conversation]);
                                    } else if (action == 'select') {
                                      _toggle(conversation);
                                    } else {
                                      widget.onRename(conversation);
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: 'rename',
                                      child: Text('重命名'),
                                    ),
                                    PopupMenuItem(
                                      value: 'select',
                                      child: Text('选择对话'),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text('删除'),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
