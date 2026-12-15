import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:venera_next/routing/app_links.dart';
import 'agent_attachment_view.dart';
import 'agent_action_button.dart';
import 'agent_code_block.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'agent_disclosure.dart';
import 'agent_image_view.dart';
import 'agent_models.dart';
import 'agent_markdown.dart';
import 'agent_text_view.dart';
import 'agent_turn_list.dart';
import 'agent_stream_tail.dart';

class AgentUserMessageView extends StatelessWidget {
  final AgentMessage message;
  final bool busy;
  final VoidCallback? onEdit;
  final AgentMessageImageLoader? imageLoader;
  final AgentMessageTextFileLoader? fileLoader;
  const AgentUserMessageView({
    super.key,
    required this.message,
    required this.busy,
    this.onEdit,
    this.imageLoader,
    this.fileLoader,
  });
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.isFollowUp)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        message.state == 'queued' ? '补充 · 当前操作结束后处理' : '补充',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (message.images.isNotEmpty ||
                      message.files.isNotEmpty) ...[
                    AgentAttachmentStrip(
                      images: message.images,
                      files: message.files,
                      readImage: (image) => imageLoader?.call(message, image),
                      readFile: (file) => fileLoader?.call(message, file),
                    ),
                    if (message.text.isNotEmpty) const SizedBox(height: 10),
                  ],
                  if (message.text.isNotEmpty)
                    AgentSelectableText(
                      message.text,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 16,
                        height: 1.6,
                      ),
                    ),
                ],
              ),
            ),
            AgentMessageActions(text: message.text, busy: busy, onEdit: onEdit),
          ],
        ),
      ),
    );
  }
}

class AgentMessageActions extends StatelessWidget {
  final String text;
  final bool busy;
  final VoidCallback? onEdit;
  final VoidCallback? onRegenerate;
  const AgentMessageActions({
    super.key,
    required this.text,
    required this.busy,
    this.onEdit,
    this.onRegenerate,
  });
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (text.isNotEmpty)
        _button(
          context,
          '复制',
          Icons.copy_outlined,
          () => Clipboard.setData(ClipboardData(text: text)),
        ),
      if (onEdit != null)
        _button(context, '编辑后重发', Icons.edit_outlined, busy ? null : onEdit),
      if (onRegenerate != null)
        _button(context, '重新生成', Icons.refresh, busy ? null : onRegenerate),
    ],
  );
  Widget _button(
    BuildContext context,
    String label,
    IconData icon,
    VoidCallback? action,
  ) => MobileUi.enabledOf(context)
      ? MobileToolbarButton(
          label: label,
          icon: Icon(icon, size: 18),
          onPressed: action,
        )
      : IconButton(
          tooltip: label,
          onPressed: action,
          icon: Icon(icon, size: 15),
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        );
}

bool agentToolHasFailure(AgentJson part) {
  final result = part['result'];
  if (result is! Map) return part['state'] == 'failed';
  final error = result['error'];
  if (error is Map && error['code'] == 'INPUT_UPDATED') return false;
  final data = result['data'];
  final summary = data is Map ? data['summary'] : null;
  return result['ok'] == false ||
      (summary is Map && summary['failed'] is num && summary['failed'] > 0);
}

/// An ordered response slice, without a card or a repeated model heading.
class AgentMessageParts extends StatelessWidget {
  final Expando<GlobalKey>? streamKeys;
  final AgentMessage message;
  final AgentMessageImageLoader? imageLoader;
  final List<int> indices;
  final bool busy;
  final bool showError;
  final String? resetToken;
  final bool Function(AgentJson) canRetry;
  final void Function(AgentJson) onRetry;
  final void Function(String) onShowcase;
  final bool Function(String) hasUndo;
  final void Function(String) onUndo;
  const AgentMessageParts({
    super.key,
    this.streamKeys,
    required this.message,
    this.imageLoader,
    required this.indices,
    required this.busy,
    this.showError = true,
    this.resetToken,
    required this.canRetry,
    required this.onRetry,
    required this.onShowcase,
    required this.hasUndo,
    required this.onUndo,
  });
  Future<void> _link(String? href) async {
    final uri = href == null ? null : Uri.tryParse(href);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) return;
    if (!await handleAppLink(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final index in indices) _part(context, message.parts[index], index),
      if (showError && message.error != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            message.error!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 12,
            ),
          ),
        ),
    ],
  );
  Widget _part(BuildContext context, AgentJson part, int index) {
    switch (part['type']) {
      case 'text':
        var text =
            part['display_text'] as String? ?? part['text'] as String? ?? '';
        // The paragraph engine requires well-formed UTF-16. A packet can
        // finish between the two units of a supplementary character.
        if (text.isNotEmpty) {
          final last = text.codeUnitAt(text.length - 1);
          if (last >= 0xd800 && last <= 0xdbff) {
            final complete = text.substring(0, text.length - 1);
            text = message.state == 'running' ? complete : '$complete\uFFFD';
          }
        }
        if (text.isEmpty) return const SizedBox.shrink();
        final animate =
            MobileUi.enabledOf(context) &&
            !MediaQuery.disableAnimationsOf(context);
        final live =
            animate &&
            busy &&
            message.state == 'running' &&
            index == message.parts.length - 1 &&
            part['display_text'] == null;
        // Move the mounted Markdown and its painter from the activity
        // disclosure to the completed turn, including any coalesced last delta.
        final keys = streamKeys;
        final streamKey = live && keys != null
            ? (keys[part] ??= GlobalKey())
            : keys?[part];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: _CachedMarkdown(
            key: streamKey ?? ValueKey('${message.id}-$index'),
            versionKey: (message.conversationId, message.id, index),
            text: text,
            livePart: live ? part : null,
            finishedPart: animate && message.state == 'done' ? part : null,
            onLink: _link,
          ),
        );
      case 'reasoning':
        final thinking =
            message.state == 'running' && index == message.parts.length - 1;
        return AgentDisclosure(
          key: ValueKey('reasoning-${message.id}-$index'),
          storageId: 'reasoning-${message.id}-$index',
          resetToken: resetToken,
          label: thinking ? '正在思考' : '思考过程',
          leading: const Icon(Icons.psychology_outlined),
          builder: (context) => _detail(
            context,
            AgentSelectableText(
              part['text'] as String? ?? '',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 13,
                height: 1.7,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      case 'tool_call':
        return _tool(context, part, index);
      case 'native_search':
        final state = part['state'];
        final failed = ['failed', 'interrupted'].contains(state);
        return AgentDisclosure(
          key: ValueKey('native-search-${message.id}-$index'),
          storageId: 'native-search-${message.id}-$index',
          resetToken: resetToken,
          label: state == 'running' ? '模型正在联网搜索' : '模型联网搜索',
          detail: failed
              ? '未完成'
              : state == 'pending'
              ? '等待继续'
              : null,
          leading: const Icon(Icons.travel_explore),
          color: failed ? Theme.of(context).colorScheme.error : null,
          builder: (context) => _detail(
            context,
            AgentSelectableText(part['text'] as String? ?? ''),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _detail(BuildContext context, Widget child) => Container(
    margin: const EdgeInsets.only(left: 10, top: 2, bottom: 10),
    padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
    decoration: BoxDecoration(
      border: Border(
        left: BorderSide(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: .6),
          width: 2,
        ),
      ),
    ),
    child: child,
  );
  Widget _tool(BuildContext context, AgentJson part, int index) {
    final result = part['result'] is Map ? agentObject(part['result']) : null;
    final data = result?['data'];
    final running = part['state'] == 'running' || part['state'] == 'pending';
    final failed = agentToolHasFailure(part);
    final caption = agentToolCaption(part);
    final showcaseId = data is Map ? data['set_id'] as String? : null;
    final undoId = data is Map ? data['undo_id'] as String? : null;
    final identity = '${message.id}-$index';
    final covers = part['name'] == 'comic_read_cover' && result?['ok'] == true
        ? agentCoverResults(data)
              .map(
                (row) =>
                    AgentImageAttachment.fromJson(agentObject(row['image'])),
              )
              .toList()
        : <AgentImageAttachment>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AgentDisclosure(
          key: ValueKey('tool-$identity'),
          storageId: 'tool-$identity',
          resetToken: resetToken,
          label:
              agentToolLabels[part['name']] ??
              part['name']?.toString() ??
              '工具调用',
          detail: caption,
          color: failed ? Theme.of(context).colorScheme.error : null,
          leading: running
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.5),
                )
              : Icon(
                  failed
                      ? Icons.error_outline
                      : _toolIcon(part['name']?.toString() ?? ''),
                ),
          builder: (context) => _detail(
            context,
            AgentToolDetail(
              key: PageStorageKey('tool-detail-$identity'),
              part: part,
            ),
          ),
        ),
        for (final cover in covers)
          Padding(
            padding: const EdgeInsets.only(left: 22, top: 8, bottom: 8),
            child: SizedBox(
              height: 150,
              child: AgentImageTile(
                key: ValueKey('tool-cover-${cover.id}'),
                image: cover,
                readImage: () => imageLoader?.call(message, cover),
              ),
            ),
          ),
        if (showcaseId != null ||
            undoId != null && hasUndo(undoId) ||
            canRetry(part))
          Padding(
            padding: const EdgeInsets.only(left: 22, bottom: 4),
            child: Wrap(
              spacing: 4,
              children: [
                if (showcaseId != null)
                  AgentActionButton(
                    onPressed: () => onShowcase(showcaseId),
                    icon: Icons.view_sidebar_outlined,
                    label: '查看漫画',
                  ),
                if (undoId != null && hasUndo(undoId))
                  AgentActionButton(
                    onPressed: busy ? null : () => onUndo(undoId),
                    icon: Icons.undo,
                    label: '撤销移除',
                  ),
                if (canRetry(part))
                  AgentActionButton(
                    onPressed: busy ? null : () => onRetry(part),
                    icon: Icons.refresh,
                    label: '重试工具',
                  ),
              ],
            ),
          ),
      ],
    );
  }

  IconData _toolIcon(String name) {
    if (name.contains('search')) return Icons.search;
    if (name.startsWith('fav_')) return Icons.folder_outlined;
    if (name.startsWith('later_')) return Icons.bookmark_border;
    if (name.startsWith('net_fav_')) return Icons.cloud_outlined;
    if (name.startsWith('history_')) return Icons.history;
    if (name.startsWith('download_')) return Icons.download_outlined;
    if (name.startsWith('local_')) return Icons.folder_zip_outlined;
    if (name.startsWith('updates_')) return Icons.update;
    if (name.startsWith('open_')) return Icons.open_in_new;
    if (name.startsWith('blocked_')) return Icons.block;
    if (name == 'app_logs') return Icons.receipt_long_outlined;
    if (name.startsWith('source_code_')) return Icons.code;
    if (name.startsWith('source_backup')) return Icons.settings_backup_restore;
    if (name.startsWith('source_') || name == 'list_sources') {
      return Icons.travel_explore;
    }
    if (name == 'explore_load' ||
        name == 'category_comics' ||
        name == 'ranking_comics') {
      return Icons.explore_outlined;
    }
    if (name == 'read_web') return Icons.article_outlined;
    if (name == 'comic_read_cover') return Icons.image_outlined;
    if (name == 'comic_comments') return Icons.forum_outlined;
    if (name == 'reading_stats') return Icons.bar_chart;
    if (name == 'showcase_comics') return Icons.view_sidebar_outlined;
    return Icons.menu_book_outlined;
  }
}

/// A short result line: what was done and how far it succeeded.
String agentToolCaption(AgentJson part) {
  final state = part['state'];
  if (state == 'running' || state == 'pending') return '执行中';
  final result = part['result'];
  if (result is! Map) return '';
  final error = result['error'];
  if (error is Map) {
    return error['code'] == 'INPUT_UPDATED'
        ? '已跳过，按补充要求重新判断'
        : error['message']?.toString() ?? '未完成';
  }
  final data = result['data'];
  if (data is! Map) return data is List ? '${data.length} 项' : '';
  String pages(Object? page, Object? total) =>
      page is int && total is int && total > 0
      ? '第 $page/$total 页'
      : page is int
      ? '第 $page 页'
      : '';
  String join(List<String> values) =>
      values.where((v) => v.isNotEmpty).join(' · ');
  final summary = data['summary'];
  if (summary is Map) {
    final unit = part['name'] == 'search_all' ? '个源' : '';
    return join([
      '成功 ${summary['ok']}$unit',
      if (summary['skipped'] != 0) '跳过 ${summary['skipped']}',
      if (summary['failed'] != 0) '失败 ${summary['failed']}',
    ]);
  }
  switch (part['name']) {
    case 'showcase_comics':
      return '已展示 ${data['count']} 本';
    case 'comic_read_cover':
      final image = data['image'];
      return join([
        if (data['title'] is String) '《${data['title']}》',
        '已读取封面',
        if (image is Map && image['byte_length'] is int)
          agentFormatBytes(image['byte_length'] as int),
      ]);
    case 'comic_get' || 'comic_open_by_id':
      final chapters = data['chapters'];
      return join([
        if (data['title'] is String) '《${data['title']}》',
        if (chapters is Map &&
            chapters['count'] is int &&
            chapters['count'] > 0)
          '${chapters['count']} 章',
      ]);
    case 'comic_chapters':
      return join([
        pages(data['page'], data['total_pages']),
        '共 ${data['count']} 章',
      ]);
    case 'comic_comments':
      return join([
        pages(data['page'], data['max_page']),
        '${data['count']} 条评论',
      ]);
    case 'open_comic' || 'open_page':
      return '已打开';
    case 'app_logs':
      return join([
        pages(data['page'], data['total_pages']),
        '${data['total']} 条日志',
      ]);
    case 'source_code_edit':
      return '已修改 ${(data['edits'] as List?)?.length ?? 0} 处';
    case 'source_code_grep':
      return join([
        pages(data['page'], data['total_pages']),
        '${data['total']} 处匹配',
      ]);
    case 'source_backups':
      return '${data['total']} 个备份';
    case 'updates_set_folder':
      return switch (data['status']) {
        'set' => '追更“${data['folder']}”',
        'disabled' => '已关闭追更',
        _ => '未变化',
      };
    case 'reading_stats':
      final seconds = data['total_seconds'];
      return seconds is int
          ? '近 ${data['days']} 天 ${(seconds / 60).round()} 分钟'
          : '';
  }
  if (data['parts'] is List) return '${(data['parts'] as List).length} 个分区';
  if (data['results'] is List) return '${(data['results'] as List).length} 项';
  // Paged local lists.
  if (data['total'] is int) {
    return join([
      pages(data['page'], data['total_pages']),
      '共 ${data['total']} 条',
    ]);
  }
  // Pages from a source.
  if (data['style'] != null || data['sections'] is List) {
    final count = data['count'] ?? (data['sections'] as List?)?.length;
    return join([
      pages(data['page'], data['max_page']),
      if (count is int) '$count 项',
      if (data['has_more'] == true && data['max_page'] == null) '还有更多',
      if (data['from_cache'] == true) '缓存',
    ]);
  }
  final candidates = data['candidates'];
  if (candidates is List) return '${candidates.length} 个候选';
  return '';
}

class AgentMarkdownScope extends InheritedWidget {
  const AgentMarkdownScope({
    super.key,
    required this.queue,
    required super.child,
  });
  final AgentMarkdownQueue queue;

  static AgentMarkdownQueue? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AgentMarkdownScope>()?.queue;

  @override
  bool updateShouldNotify(AgentMarkdownScope oldWidget) =>
      queue != oldWidget.queue;
}

class _CachedMarkdown extends StatefulWidget {
  final AgentPartKey versionKey;
  final String text;
  final Future<void> Function(String?) onLink;
  final AgentJson? livePart;
  final AgentJson? finishedPart;
  const _CachedMarkdown({
    super.key,
    required this.text,
    required this.versionKey,
    required this.livePart,
    required this.finishedPart,
    required this.onLink,
  });

  @override
  State<_CachedMarkdown> createState() => _CachedMarkdownState();
}

class _CachedMarkdownState extends State<_CachedMarkdown> {
  AgentMarkdownQueue? _local;
  AgentMarkdownQueue? _queue;
  AgentDocument? _prepared;
  Widget? _previous;
  String _rendered = '';
  String? _requested;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final queue =
        AgentMarkdownScope.maybeOf(context) ??
        (_local ??= AgentMarkdownQueue.create(AgentMarkdownCache()));
    if (_queue != queue || !TickerMode.valuesOf(context).enabled) {
      _queue?.cancel(this);
      _requested = null;
      _queue = queue;
    }
  }

  @override
  void dispose() {
    _queue?.cancel(this);
    _local?.dispose();
    super.dispose();
  }

  void _ready(AgentDocument chunks) {
    if (!mounted) return;
    final history = widget.livePart == null && !_finishing;
    if (history) {
      _fromTop = AgentTurnList.prepareMarkdown(context) == AxisDirection.down;
    }
    setState(() => _prepared = chunks);
    // Stage from the edge nearest the reader so already visible paragraphs
    // stay put even when the reply spans several viewports.
    if (_queue!.frameBatched &&
        !_queue!.restoring &&
        history &&
        chunks.length > 2) {
      _hiddenChunks = chunks.length - 2;
      void extend(Duration _) {
        if (!mounted || !identical(_prepared, chunks) || _hiddenChunks == 0) {
          return;
        }
        AgentTurnList.prepareMarkdown(context);
        setState(() {
          _hiddenChunks = math.max(0, _hiddenChunks - 2);
          _presentation = null;
        });
        if (_hiddenChunks > 0) {
          WidgetsBinding.instance.addPostFrameCallback(extend);
        }
      }

      WidgetsBinding.instance.addPostFrameCallback(extend);
    }
  }

  int _hiddenChunks = 0;
  bool _fromTop = false;
  final _chunkKeys = <int, GlobalKey>{};

  static final _seen = Expando<bool>();
  // Keep one target string (owned by the message) and one visible prefix.
  // Incoming packets only extend the target while the current slice paints.
  Widget? _presentation;
  int _shown = 0;
  bool _painting = false;
  Duration _sweep = const Duration(milliseconds: 64);
  static const _window = 256;
  static const _maxBacklog = 2048;
  Duration? _lastArrival;
  Duration _deadline = Duration.zero;
  double? _averageInterval;
  double _averageUnits = 0;
  bool _shortPacket = false;
  bool _finishing = false;
  Duration get _now => WidgetsBinding.instance.currentSystemFrameTimeStamp;

  // Sample UI deliveries, after controller coalescing. Smooth both interval
  // and size so an isolated late or oversized packet cannot set the pace.
  void _arrived(int units) {
    final now = _now;
    final previous = _lastArrival;
    _lastArrival = now;
    if (previous != null) {
      final gap = (now - previous).inMilliseconds.clamp(16, 1400);
      _averageInterval = _averageInterval == null
          ? gap.toDouble()
          : _averageInterval! * .6 + gap * .4;
    }
    _averageUnits = previous == null
        ? units.toDouble()
        : _averageUnits * .6 + units * .4;
    _shortPacket = units <= 64 && widget.text.length - _shown <= 64;
    final horizon = _averageInterval == null
        ? (units * 7).clamp(320, 960)
        : (_averageInterval! * (units / _averageUnits).clamp(.65, 1.1)).round();
    _deadline = now + Duration(milliseconds: horizon.clamp(64, 1400));
  }

  String _visible = '';
  String _suffix = '';
  final _pointers = <int>{};
  bool _selected = false;
  bool get _reading => _pointers.isNotEmpty || _selected;

  bool get _canResume =>
      mounted &&
      widget.livePart != null &&
      !_reading &&
      !_painting &&
      _shown < widget.text.length;

  void _resume() {
    if (!_canResume) return;
    // Selection changes can originate in layout. Resume after the selection
    // region has committed its range and any pointer-up has been handled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_canResume) setState(_advance);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _pointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    _resume();
  }

  void _settle() {
    _presentation = null;
    _selected = false;
    _finishing = false;
    _visible = widget.text;
    _shown = _visible.length;
    _painting = false;
    _suffix = '';
  }

  void _advance() {
    _presentation = null;
    final text = widget.text;
    // Bound latency for pathological bursts. Bring the oldest excess forward
    // in one layout, reserving the bounded painter for the newest backlog.
    if (text.length - _shown > _maxBacklog) {
      _shown = text.length - _maxBacklog;
      final unit = text.codeUnitAt(_shown);
      if (unit >= 0xdc00 && unit <= 0xdfff) _shown++;
    }
    final pending = text.length - _shown;
    final remaining = (_deadline - _now).inMilliseconds;
    final sweepMs = _finishing
        ? (pending <= _window ? remaining.clamp(32, 120) : 16)
        : _shortPacket
        ? 64
        : (remaining * _window ~/ pending).clamp(16, 80);
    _sweep = Duration(milliseconds: sweepMs);
    _painting = true;
    final stride =
        (_shortPacket ||
            remaining <= sweepMs ||
            _finishing && pending <= _window)
        ? math.min(pending, _window)
        : (pending * sweepMs / remaining).ceil().clamp(1, _window);
    var end = math.min(_shown + stride, text.length);
    if (end < text.length &&
        text.codeUnitAt(end - 1) >= 0xd800 &&
        text.codeUnitAt(end - 1) <= 0xdbff) {
      // Keep the two UTF-16 units in the same batch.
      if (end - _shown == _window) {
        end--;
      } else {
        end++;
      }
    }
    _suffix = text.substring(_shown, end);
    _shown = end;
    _visible = end == text.length ? text : text.substring(0, end);
  }

  void _painted() {
    if (_finishing && _shown == widget.text.length) {
      setState(_settle);
      return;
    }
    if (_reading || _shown == widget.text.length) {
      _painting = false;
      return;
    }
    setState(_advance);
  }

  @override
  void initState() {
    super.initState();
    final part = widget.livePart;
    if (part != null && _seen[part] != true) {
      _seen[part] = true;
      _arrived(widget.text.length);
      _advance();
    } else {
      _settle();
    }
  }

  @override
  void didUpdateWidget(_CachedMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.versionKey != oldWidget.versionKey) {
      _queue?.cancel(this);
      _previous = null;
      _requested = null;
      _prepared = null;
      _settle();
      return;
    }
    if (widget.text == oldWidget.text &&
        identical(widget.livePart, oldWidget.livePart) &&
        identical(widget.finishedPart, oldWidget.finishedPart)) {
      return;
    }
    if (widget.livePart != null &&
        identical(widget.livePart, oldWidget.livePart) &&
        widget.text.length > oldWidget.text.length &&
        widget.text.startsWith(oldWidget.text)) {
      _arrived(widget.text.length - oldWidget.text.length);
      if (!_reading &&
          (!_painting || widget.text.length - _shown > _maxBacklog)) {
        _advance();
      }
    } else if (oldWidget.livePart != null &&
        identical(widget.finishedPart, oldWidget.livePart) &&
        widget.text.startsWith(oldWidget.text) &&
        (widget.finishedPart!['display_text'] == null ||
            widget.text.startsWith(widget.finishedPart!['text'] as String)) &&
        !_reading &&
        (_painting || _shown < widget.text.length)) {
      _finishing = true;
      _shortPacket = false;
      _deadline = _now + const Duration(milliseconds: 120);
      if (_shown < widget.text.length) _advance();
    } else {
      // Cancellation, final display revisions, reduced motion and history
      // all bypass any remaining presentation work.
      _settle();
    }
    if (widget.livePart case final part?) _seen[part] = true;
  }

  @override
  Widget build(BuildContext context) {
    if (_presentation case final cached?) return cached;
    if (!TickerMode.valuesOf(context).enabled) {
      return _previous ?? const SizedBox(height: 56);
    }
    if (_requested != _visible) {
      _requested = _visible;
      _hiddenChunks = 0;
      _prepared = _queue!.request(
        this,
        widget.versionKey,
        _visible,
        _ready,
        live: widget.livePart != null || _finishing,
      );
    }
    final chunks = _prepared;
    _queue!.setLayoutPending(
      this,
      widget.livePart == null && (chunks == null || _hiddenChunks > 0),
    );
    if (chunks == null) {
      // Preserve the last laid-out prefix while the next slice is in flight.
      // Replacements (edits, display_text, different sessions) never show it.
      if (_previous != null && _visible.startsWith(_rendered)) {
        return _previous!;
      }
      // During a drag, reserve room for the incoming response. Otherwise a
      // short placeholder can expose the turn beyond it for just one frame.
      final list = context.findAncestorWidgetOfExactType<AgentTurnList>();
      return SizedBox(
        height:
            widget.livePart == null && !_finishing && list?.reading() == true
            ? MediaQuery.sizeOf(context).height / 2
            : 56,
        child: Center(
          child: SizedBox(
            width: 48,
            child: LinearProgressIndicator(
              semanticsLabel: '正在排版消息',
              value: MediaQuery.disableAnimationsOf(context) ? .5 : null,
            ),
          ),
        ),
      );
    }
    _rendered = _visible;
    // A shared selection region avoids a separate scrollable EditableText for
    // every paragraph, while preserving long-press selection and link taps.
    // Long responses are parsed in stable chunks: while streaming, only the
    // last chunk changes and is parsed again.
    Widget chunk(int index) {
      final body = _MarkdownChunk(
        key: _chunkKeys.putIfAbsent(index, () => GlobalKey()),
        storageId: (widget.versionKey, index),
        chunk: chunks[index],
        onLink: widget.onLink,
      );
      if (index != chunks.length - 1 ||
          (widget.livePart == null && !_finishing)) {
        return body;
      }
      return AgentStreamTail(
        suffix: _suffix,
        end: _shown,
        onSettled: () {
          if (_rendered == _visible) _painted();
        },
        duration: _sweep,
        child: body,
      );
    }

    final start = _fromTop ? 0 : _hiddenChunks;
    final end = _fromTop ? chunks.length - _hiddenChunks : chunks.length;
    final region = SelectionArea(
      onSelectionChanged: widget.livePart == null
          ? null
          : (selection) {
              _selected = selection?.plainText.isNotEmpty ?? false;
              if (!_selected) _resume();
            },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = start; i < end; i++)
            Padding(
              key: ValueKey(i),
              padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
              child: chunk(i),
            ),
        ],
      ),
    );
    return _previous = _presentation = Listener(
      onPointerDown: widget.livePart == null
          ? null
          : (event) => _pointers.add(event.pointer),
      onPointerUp: _pointerEnd,
      onPointerCancel: _pointerEnd,
      child: region,
    );
  }
}

class _MarkdownChunk extends StatefulWidget {
  final AgentMarkdownChunk chunk;
  final (AgentPartKey, int) storageId;
  final Future<void> Function(String?) onLink;
  const _MarkdownChunk({
    super.key,
    required this.chunk,
    required this.storageId,
    required this.onLink,
  });
  @override
  State<_MarkdownChunk> createState() => _MarkdownChunkState();
}

class _MarkdownChunkState extends State<_MarkdownChunk> {
  Widget? _body;
  @override
  void didUpdateWidget(covariant _MarkdownChunk oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chunk.source != widget.chunk.source ||
        oldWidget.storageId != widget.storageId) {
      _body = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _body = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_body case final body?) return body;
    final baseStyleSheet = MarkdownStyleSheet.fromTheme(theme);
    final styleSheet = baseStyleSheet.copyWith(
      p: theme.textTheme.bodyMedium?.copyWith(fontSize: 16, height: 1.7),
      blockSpacing: 14,
      code: baseStyleSheet.code!.copyWith(
        fontSize: 13,
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
      ),
      codeblockDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      codeblockPadding: const EdgeInsets.all(12),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      tableBorder: TableBorder.all(
        color: theme.colorScheme.outlineVariant.withValues(alpha: .65),
        width: .6,
      ),
    );
    return _body = _PreparedBody(
      chunk: widget.chunk,
      imageBuilder: (_, _, _) => const Text('[图片已省略]'),
      onTapLink: (_, href, _) => widget.onLink(href),
      styleSheet: styleSheet,
      builders: {
        'pre': AgentCodeBlockBuilder(
          styleSheet,
          widget.chunk.code,
          widget.storageId,
        ),
      },
    );
  }
}

/// Reuse the package's public AST builder and MarkdownBody layout without
/// invoking MarkdownWidget's synchronous source parser a second time.
class _PreparedBody extends MarkdownBody {
  _PreparedBody({
    required this.chunk,
    required super.imageBuilder,
    required super.onTapLink,
    required super.styleSheet,
    required super.builders,
  }) : super(data: chunk.source);

  final AgentMarkdownChunk chunk;

  @override
  State<_PreparedBody> createState() => _PreparedBodyState();

  Widget layout(BuildContext context, List<Widget> children) =>
      build(context, children);
}

class _PreparedBodyState extends State<_PreparedBody>
    implements MarkdownBuilderDelegate {
  final _links = <TapGestureRecognizer>[];
  Widget? _content;

  @override
  GestureRecognizer createLink(String text, String? href, String title) {
    final link = TapGestureRecognizer()
      ..onTap = () => widget.onTapLink?.call(text, href, title);
    _links.add(link);
    return link;
  }

  @override
  TextSpan formatText(MarkdownStyleSheet styleSheet, String code) =>
      TextSpan(style: styleSheet.code, text: code);

  void _clear() {
    for (final link in _links) {
      link.dispose();
    }
    _links.clear();
    _content = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clear();
  }

  @override
  void didUpdateWidget(_PreparedBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _clear();
  }

  @override
  Widget build(BuildContext context) {
    if (_content case final content?) return content;
    final builder = MarkdownBuilder(
      delegate: this,
      selectable: false,
      styleSheet: widget.styleSheet!,
      imageDirectory: null,
      imageBuilder: widget.imageBuilder,
      checkboxBuilder: null,
      bulletBuilder: null,
      builders: widget.builders,
      paddingBuilders: widget.paddingBuilders,
      fitContent: widget.fitContent,
      listItemCrossAxisAlignment: widget.listItemCrossAxisAlignment,
    );
    return _content = widget.layout(context, builder.build(widget.chunk.nodes));
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }
}

/// Tool arguments and receipt. The JSON text is encoded once per receipt, and
/// a large receipt is laid out lazily inside its bounded viewport.
class AgentToolDetail extends StatelessWidget {
  final AgentJson part;
  const AgentToolDetail({super.key, required this.part});

  static final _cache = Expando<(Object?, Object?, String)>();
  static const _lazyChunks = 3;

  static String _json(AgentJson part) {
    final cached = _cache[part];
    final result = part['result'];
    if (cached != null &&
        identical(cached.$1, part['arguments']) &&
        identical(cached.$2, result)) {
      return cached.$3;
    }
    final text = const JsonEncoder.withIndent('  ').convert({
      'tool': part['name'],
      'arguments': part['arguments'],
      if (result is Map) 'result': result,
    });
    _cache[part] = (part['arguments'], result, text);
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      height: 1.6,
    );
    final text = _json(part);
    final chunks = agentTextChunks(text, size: 1024);
    final decoration = BoxDecoration(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
    );
    if (chunks.length <= _lazyChunks) {
      return Container(
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxHeight: 280),
        decoration: decoration,
        child: SingleChildScrollView(
          child: AgentSelectableText(text, style: style),
        ),
      );
    }
    return Container(
      height: 280,
      decoration: decoration,
      child: SelectionArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: chunks.length,
          itemBuilder: (_, index) {
            final chunk = chunks[index];
            return Text(
              index < chunks.length - 1 && chunk.endsWith('\n')
                  ? chunk.substring(0, chunk.length - 1)
                  : chunk,
              style: style,
            );
          },
        ),
      ),
    );
  }
}
