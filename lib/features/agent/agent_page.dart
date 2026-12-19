import 'agent_file_picker.dart';
import 'package:venera_next/components/navigation_bar.dart'
    show MobileTabTransition;

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/scheduler.dart' show Ticker;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderSliverList, ScrollCacheExtent, ScrollDirection;
import 'package:flutter/services.dart';
import 'package:prism_ui/common_button.dart'
    as prism
    show IconButton, TextButton;
import 'package:prism_ui/popup.dart' as prism show PopupMenuItem;
import 'package:prism_ui/text_field.dart'
    as prism
    show InputDecoration, TextField, TextFormField;
import 'package:venera_next/foundation/app_page_route.dart';
import 'package:venera_next/components/mobile_dock_inset.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';

import 'agent_attachment_view.dart';
import 'agent_controller.dart';
import 'agent_dialog.dart';
import 'agent_action_button.dart';
import 'agent_floating_composer.dart';
import 'agent_history_view.dart';
import 'agent_images.dart';
import 'agent_markdown.dart';
import 'agent_message_view.dart';
import 'agent_mobile_sheet.dart';
import 'agent_model_header.dart';
import 'agent_models.dart';
import 'agent_queue_view.dart';
import 'agent_session.dart';
import 'agent_settings_page.dart';
import 'agent_showcase_view.dart';
import 'agent_turn_list.dart';
import 'agent_turn_view.dart';

enum _AgentAttachmentType { images, files }

class _AgentEntry extends StatelessWidget {
  const _AgentEntry({super.key});
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Agent', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          SizedBox(
            width: 88,
            height: 4,
            child: LinearProgressIndicator(
              key: const ValueKey('agent-entry-progress'),
              semanticsLabel: '正在加载对话',
              value: MediaQuery.disableAnimationsOf(context) ? .5 : null,
            ),
          ),
        ],
      ),
    ),
  );
}

class AgentPage extends StatefulWidget {
  /// A controller owned by this page and disposed with it. Without one the
  /// page shows the app-wide [AgentSession], which keeps running after the
  /// page is left.
  final AgentController? controller;
  final Future<List<AgentImageDraft>> Function()? imagePicker;
  final Future<List<AgentTextDraft>> Function()? filePicker;
  final AgentModelHeaderBridge? modelHeaderBridge;

  /// Shown on its own route instead of in the navigation tab: adds a back
  /// button and keeps clear of the system bars.
  final bool standalone;
  const AgentPage({
    super.key,
    this.controller,
    this.imagePicker,
    this.filePicker,
    this.modelHeaderBridge,
    this.standalone = false,
  });
  @override
  State<AgentPage> createState() => _AgentPageState();
}

typedef _ReadingPosition = ({int center, int earlier, double pixels});

class _AgentPageState extends State<AgentPage> with WidgetsBindingObserver {
  AgentController? _controller;
  bool _presented = false;
  bool _deferred = false;
  bool _preparing = false;

  // Keep the same progress element throughout the fade and actual layout.
  // Offstage gives Scaffold and the slivers their final constraints without
  // exposing partially measured rows to paint, semantics or input.
  Widget _entry([Widget? page]) => Stack(
    fit: StackFit.expand,
    children: [
      if (page != null)
        ExcludeFocus(
          excluding: _preparing,
          child: Offstage(offstage: _preparing, child: page),
        ),
      if (page == null || _preparing)
        const _AgentEntry(key: ValueKey('agent-loading')),
    ],
  );

  void _checkEntry(Duration _) {
    if (!mounted || !_preparing) return;
    final controller = _controller!;
    if (controller.messages.isNotEmpty &&
        !controller.busy &&
        (_initialRows.value < _batch ||
            _markdown!.hasPendingLayout ||
            !(_tickerMode?.value.enabled ?? false))) {
      // Each delivery, row batch and ticker-mode change schedules its own
      // frame. Never spin or wait for the stream itself to finish.
      WidgetsBinding.instance.addPostFrameCallback(_checkEntry);
      return;
    }
    setState(() => _preparing = false);
  }

  bool _selectedTail = false;
  final _preloadOwner = Object();
  String? _preloaded;

  // Start the bottom reply while the tab fades. The eventual mounted part
  // adopts the request (or its cache hit), never a second copy of the work.
  void _preloadTail(AgentController controller) {
    if (controller.busy ||
        _scroll.restored != null ||
        _preloaded == controller.conversation.id) {
      return;
    }
    _preloaded = controller.conversation.id;
    final last = controller.messages.lastOrNull;
    if (last == null || last.role != 'assistant') return;
    for (var i = last.parts.length - 1; i >= 0; i--) {
      final part = last.parts[i];
      if (part['type'] != 'text') continue;
      final text = part['display_text'] ?? part['text'];
      if (text is! String || text.isEmpty || text.length > 256 * 1024) continue;
      _markdown!.request(
        _preloadOwner,
        (last.conversationId, last.id, i),
        text,
        (_) {},
        live: false,
      );
      break;
    }
  }

  String? _loadError;
  final _draft = TextEditingController();
  final _draftImages = <AgentImageDraft>[];
  final _draftFiles = <AgentTextDraft>[];
  String? _draftConversation;
  String? _timelineConversation;
  bool _pickingAttachments = false;
  final _historySearch = TextEditingController();
  late final _scroll = _ConversationScrollController(
    () => _canFollow && _controller?.busy == false,
  );
  static const _batch = 16;
  static const _tail = ValueKey('agent-tail');
  int? _center;
  int _earlier = _batch;
  GlobalKey _historyList = GlobalKey();
  GlobalKey _recentList = GlobalKey();

  _ReadingPosition _readingPosition(ScrollPosition position) {
    final center = _center!;
    final pixels = position.pixels;
    final height = position.viewportDimension;
    final saved = (center: center, earlier: _earlier, pixels: pixels);
    // Restoring a distant pixel on a variable-height sliver would lay out
    // every intervening turn again. Move the origin to a cached row boundary
    // in the viewport. Its distance to the lower edge becomes the new offset.
    if (center == 0 || pixels.abs() < height * 2) return saved;
    final older = pixels < 0;
    final key = older ? _historyList : _recentList;
    final sliver = key.currentContext?.findRenderObject();
    if (sliver is! RenderSliverList || sliver.geometry == null) return saved;
    var child = sliver.firstChild;
    while (child != null) {
      final offset = sliver.childScrollOffset(child);
      if (offset != null) {
        final distance = older ? pixels + offset : pixels - offset;
        if (distance >= 0 && distance < height) {
          final index = sliver.indexOf(child);
          final pivot = center + (older ? -index : index);
          return (
            center: pivot,
            earlier: (_earlier + pivot - center).clamp(1, pivot),
            pixels: distance,
          );
        }
      }
      child = sliver.childAfter(child);
    }
    return saved;
  }

  PageStorageBucket? _positions;
  Object _positionKey(String id) => (AgentPage, widget.standalone, id);

  void _rememberPosition() {
    final id = _draftConversation;
    if (_preparing ||
        id == null ||
        id != _timelineConversation ||
        _center == null ||
        !_scroll.hasClients) {
      return;
    }
    final position = _scroll.position;
    if (!position.hasContentDimensions || !position.pixels.isFinite) return;
    // A pinned stream may grow while this tab is unmounted. Only a reader
    // browsing history needs a fixed pixel offset (including zero).
    _positions?.writeState(
      context,
      _followOutput || position.extentAfter <= 0
          ? null
          : _readingPosition(position),
      identifier: _positionKey(id),
    );
  }

  @override
  void deactivate() {
    _rememberPosition();
    super.deactivate();
  }

  AgentMarkdownQueue? _markdown;
  final _streamKeys = Expando<GlobalKey>();
  bool _smoothFollow = false;

  /// Following resumes only when a scroll ends at the bottom, within about a
  /// line; elsewhere the jump arrow of the context row brings it back.
  static const _followThreshold = 24.0;
  bool _followOutput = true;
  bool _userScrolling = false;
  bool _followScheduled = false;
  final _scrollPointers = <int>{};
  ScrollDirection _userScrollDirection = ScrollDirection.idle;
  final _showcaseScroll = ScrollController();

  /// Whether newer content lies below the viewport of the message list.
  final _belowBottom = ValueNotifier(false);
  double _width = 0;
  String? _focusedGroup;
  int _focusRevision = 0;

  /// Tickers stop while a route covers this page, which tells the shared
  /// session whether the agent is in view.
  ValueListenable<TickerModeData>? _tickerMode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    try {
      final controller =
          widget.controller ?? AgentSession.opened ?? await AgentSession.open();
      if (!mounted) {
        if (widget.controller != null) controller.dispose();
        return;
      }
      _historySearch.text = controller.historyQuery;
      controller.addListener(_onUpdate);
      setState(() {
        _controller = controller;
        _loadError = null;
      });
      widget.modelHeaderBridge?.bind(controller);
      _visibilityChanged();
      _onUpdate();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadError = 'Agent 数据无法打开。请检查数据目录或配置文件；原文件未被覆盖。';
        });
      }
    }
  }

  void _onUpdate() {
    if (!mounted) return;
    final conversationId = _controller?.conversation.id;
    if (_draftConversation != conversationId && conversationId != null) {
      _rememberPosition();
      _draftConversation = conversationId;
      _historyList = GlobalKey();
      _initialRows.value = _batch;
      _recentList = GlobalKey();
      _markdown?.dispose();
      _markdown = AgentMarkdownQueue.create(
        AgentMarkdownCache.of(_controller!),
      );
      _positions = PageStorage.maybeOf(context);
      final saved = _selectingHistory == conversationId
          ? null
          : _positions?.readState(
              context,
              identifier: _positionKey(conversationId),
            );
      final reading =
          saved is _ReadingPosition &&
              saved.pixels.isFinite &&
              _controller!.messages.isNotEmpty
          ? saved
          : null;
      _preloaded = null;
      _selectedTail = _selectingHistory == conversationId;
      _center = reading?.center;
      _earlier = reading?.earlier ?? _batch;
      _scroll.restored = reading?.pixels;
      _markdown!.restoring = reading != null;
      if (_selectedTail) _preloadTail(_controller!);
      _draft.clear();
      _draftImages.clear();
      _draftFiles.clear();
      _focusedGroup = null;
      _followOutput = _scroll.restored == null;
      _userScrolling = false;
      _scrollPointers.clear();
      _userScrollDirection = ScrollDirection.idle;
      _belowBottom.value = false;
    }
    if (_controller?.messages.isEmpty ?? true) _belowBottom.value = false;
    _scheduleFollow();
  }

  void _trackBottom(ScrollMetrics metrics) {
    _belowBottom.value = metrics.extentAfter > _followThreshold;
  }

  /// Move to the newest message and keep following streamed output.
  void _jumpToBottom() {
    if (!_scroll.hasClients) return;
    _followOutput = true;
    _userScrolling = false;
    final position = _scroll.position;
    if (position.extentAfter <= 0) return;
    final mobile = MobileUi.enabledOf(context);
    if (mobile && !_smoothFollow) {
      position.jumpTo(position.maxScrollExtent);
      return;
    }
    position
        .animateTo(
          position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: mobile ? Curves.easeInOut : Curves.easeOut,
        )
        // A lazy list may grow its extent while animating; settle at the end.
        .whenComplete(_scheduleFollow);
  }

  void _scheduleFollow() {
    if (!_canFollow || _followScheduled) return;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      _followIfIdle();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get _canFollow =>
      mounted && _followOutput && !_userScrolling && _scrollPointers.isEmpty;

  void _followIfIdle() {
    // A queued frame must not reclaim the scroll position after a drag starts.
    if (!_canFollow || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.isScrollingNotifier.value && position.extentAfter > 0) {
      _moveToLatest(position);
    }
  }

  void _moveToLatest(ScrollPosition position) {
    if (!_preparing &&
        _smoothFollow &&
        position is ScrollPositionWithSingleContext) {
      position.beginActivity(_FollowLatest(position, () => _smoothFollow));
    } else {
      position.jumpTo(position.maxScrollExtent);
    }
  }

  void _onScrollPointerEnd(PointerEvent event) {
    _scrollPointers.remove(event.pointer);
    _scheduleFollow();
  }

  bool _onMessageScroll(ScrollNotification notification) {
    // Tool details and other nested scroll views do not change chat following.
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    _trackBottom(notification.metrics);
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _followOutput = false;
      _userScrolling = true;
      _userScrollDirection = ScrollDirection.idle;
    } else if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _followOutput = false;
      _userScrolling = true;
      _userScrollDirection = notification.direction;
    } else if (notification is ScrollEndNotification) {
      if (_userScrolling) {
        // For this non-reversed list, swiping up advances toward newer messages.
        // Wait for both the drag and its ballistic scroll to finish before
        // following again, even when the finger stays inside the bottom zone.
        _followOutput =
            _userScrollDirection == ScrollDirection.reverse &&
            notification.metrics.extentAfter <= _followThreshold;
        _userScrolling = false;
        _userScrollDirection = ScrollDirection.idle;
      }
      _rememberPosition();
      _scheduleFollow();
    }
    return false;
  }

  bool _onMessageMetrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      _trackBottom(notification.metrics);
      // ScrollPosition delivers metrics after layout. Start here so the next
      // tick can already move; packets that leave geometry unchanged do no work.
      _followIfIdle();
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _smoothFollow =
        MobileUi.enabledOf(context) && !MediaQuery.disableAnimationsOf(context);
    final mode = TickerMode.getValuesNotifier(context);
    if (mode == _tickerMode) return;
    _tickerMode?.removeListener(_visibilityChanged);
    _tickerMode = mode..addListener(_visibilityChanged);
    _visibilityChanged();
  }

  void _visibilityChanged() {
    if (widget.controller != null || _tickerMode == null) return;
    AgentSession.setPageVisible(
      context,
      _controller != null && _tickerMode!.value.enabled,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The shared session saves its own checkpoints.
    if (state != AppLifecycleState.resumed && widget.controller != null) {
      _controller?.checkpoint();
    }
  }

  @override
  void didUpdateWidget(covariant AgentPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = _controller;
    if (controller != null &&
        oldWidget.modelHeaderBridge != widget.modelHeaderBridge) {
      oldWidget.modelHeaderBridge?.unbind(controller);
      widget.modelHeaderBridge?.bind(controller);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tickerMode?.removeListener(_visibilityChanged);
    if (widget.controller == null) AgentSession.setPageVisible(context, false);
    if (_controller != null) widget.modelHeaderBridge?.unbind(_controller!);
    _controller?.removeListener(_onUpdate);
    if (widget.controller != null) _controller?.dispose();
    _draft.dispose();
    _historySearch.dispose();
    _initialRows.dispose();
    _scroll.dispose();
    _markdown?.dispose();
    _showcaseScroll.dispose();
    _belowBottom.dispose();
    super.dispose();
  }

  void _error(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error is AgentException ? error.message : '操作未完成，请重试'),
      ),
    );
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _settings() async {
    final controller = _controller!;
    await controller.stopAndWait();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    Widget builder(BuildContext context) =>
        AgentSettingsPage(store: controller.store);
    await navigator.push(
      MobileUi.enabledOf(context)
          ? AppPageRoute<void>(builder: builder, mobile: true)
          : MaterialPageRoute<void>(builder: builder),
    );
    if (mounted) controller.reload();
  }

  Future<void> _send({AgentSendMode mode = AgentSendMode.insert}) async {
    final controller = _controller!;
    if (controller.isStopping ||
        _pickingAttachments ||
        _draft.text.trim().isEmpty &&
            _draftImages.isEmpty &&
            _draftFiles.isEmpty) {
      return;
    }
    if (controller.model == null) {
      await _settings();
      return;
    }
    final text = _draft.text;
    final images = _draftImages.toList();
    final files = _draftFiles.toList();
    final conversationId = controller.conversation.id;
    setState(() {
      _draft.clear();
      _draftImages.clear();
      _draftFiles.clear();
    });
    try {
      await controller.send(text, images: images, files: files, mode: mode);
    } catch (e) {
      if (mounted) {
        if (controller.conversation.id == conversationId) {
          setState(() {
            _draft.text = _draft.text.isEmpty ? text : '$text\n${_draft.text}';
            _draftImages.insertAll(0, images);
            _draftFiles.insertAll(0, files);
          });
        }
        _error(e);
      }
    }
  }

  Future<void> _pickAttachments(_AgentAttachmentType type) async {
    if (_pickingAttachments || _controller!.isStopping) return;
    final conversationId = _controller!.conversation.id;
    setState(() => _pickingAttachments = true);
    try {
      switch (type) {
        case _AgentAttachmentType.images:
          final images = await (widget.imagePicker ?? pickAgentImages)();
          if (mounted && _controller!.conversation.id == conversationId) {
            setState(() => _draftImages.addAll(images));
          }
        case _AgentAttachmentType.files:
          final files = await (widget.filePicker ?? pickAgentTextFiles)();
          if (mounted && _controller!.conversation.id == conversationId) {
            setState(() => _draftFiles.addAll(files));
          }
      }
    } catch (e) {
      _error(e);
    } finally {
      if (mounted) setState(() => _pickingAttachments = false);
    }
  }

  Future<String?> _editText(
    String title,
    String initial, {
    bool multiline = false,
  }) async {
    var draft = initial;
    return showAgentDialog<String>(
      context: context,
      title: title,
      confirmLabel: '确定',
      confirm: () => draft,
      hasFields: true,
      content: MobileUi.enabledOf(context)
          ? prism.TextFormField(
              initialValue: initial,
              autofocus: true,
              minLines: multiline ? 3 : 1,
              maxLines: multiline ? 8 : 1,
              onChanged: (value) => draft = value,
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: TextFormField(
                initialValue: initial,
                autofocus: true,
                minLines: multiline ? 3 : 1,
                maxLines: multiline ? 8 : 1,
                onChanged: (value) => draft = value,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
            ),
    );
  }

  Future<bool> _deleteConversations(
    List<AgentConversation> conversations,
  ) async {
    final bytes = conversations.fold<int>(
      0,
      (total, c) => total + c.storageBytes,
    );
    final approved = await showAgentDialog<bool>(
      context: context,
      title: conversations.length == 1
          ? '删除这段对话？'
          : '删除 ${conversations.length} 段对话？',
      content: Text(
        '将一并删除图片、文件、文字、工具运行记录和展示记录，内容约 ${agentFormatBytes(bytes)}。\n\n已经加入收藏和稍后再看的漫画不受影响。',
      ),
      confirmLabel: '删除',
      confirm: () => true,
      destructive: true,
      confirmKey: const ValueKey('agent-confirm-delete'),
    );
    if (approved != true || !mounted) return false;
    try {
      await _controller!.deleteConversations(conversations);
      return true;
    } catch (e) {
      _error(e);
      return false;
    }
  }

  String? _selectingHistory;
  int _historyRequest = 0;

  Future<void> _selectHistory(AgentConversation next) async {
    final controller = _controller!;
    _rememberPosition();
    if (next.id != controller.conversation.id) {
      _positions?.writeState(context, null, identifier: _positionKey(next.id));
    }
    final request = ++_historyRequest;
    setState(
      () => _selectingHistory = next.id == controller.conversation.id
          ? null
          : next.id,
    );
    try {
      await _act(() => controller.selectConversation(next));
    } finally {
      if (mounted && request == _historyRequest) {
        setState(() => _selectingHistory = null);
      }
    }
  }

  Future<void> _history() async {
    if (MobileUi.enabledOf(context)) {
      final controller = _controller!;
      FocusManager.instance.primaryFocus?.unfocus();
      final selected = await showAgentMobileSheet<AgentConversation>(
        context: context,
        builder: (sheetContext) => AnimatedBuilder(
          animation: controller,
          builder: (_, _) => _historyPanel(
            mobile: true,
            close: () => Navigator.pop(sheetContext),
            select: (conversation) => Navigator.pop(sheetContext, conversation),
          ),
        ),
      );
      if (selected != null && mounted) {
        await _selectHistory(selected);
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * .85,
        child: AnimatedBuilder(
          animation: _controller!,
          builder: (_, _) =>
              _historyPanel(close: () => Navigator.pop(sheetContext)),
        ),
      ),
    );
  }

  Future<void> _showcase([String? id]) async {
    if (id != null) {
      setState(() {
        _focusedGroup = id;
        _focusRevision++;
      });
    }
    if (_width >= 720) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _showcaseScroll.hasClients) {
          _showcaseScroll.animateTo(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
      return;
    }
    if (MobileUi.enabledOf(context)) {
      FocusManager.instance.primaryFocus?.unfocus();
      await showAgentMobileSheet<void>(
        context: context,
        builder: (sheetContext) => AnimatedBuilder(
          animation: _controller!,
          builder: (_, _) => _showcasePanel(
            mobile: true,
            close: () => Navigator.pop(sheetContext),
          ),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * .85,
        child: AnimatedBuilder(
          animation: _controller!,
          builder: (_, _) =>
              _showcasePanel(close: () => Navigator.pop(sheetContext)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final entering = MobileTabTransition.enteringOf(context);
    if (!_presented && entering && controller?.messages.isEmpty != true) {
      _deferred = true;
      if (controller != null && TickerMode.valuesOf(context).enabled) {
        _preloadTail(controller);
      }
      return _entry();
    }
    if (controller == null && _loadError == null ||
        controller != null &&
            _selectingHistory != null &&
            _selectingHistory != controller.conversation.id) {
      return _entry();
    }
    if (!_presented && controller != null) {
      _presented = true;
      if (_deferred && controller.messages.isNotEmpty) {
        _preparing = true;
        WidgetsBinding.instance.addPostFrameCallback(_checkEntry);
      }
    }
    if (controller == null) {
      return Material(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_loadError!),
                const SizedBox(height: 12),
                AgentActionButton(
                  primary: true,
                  onPressed: () {
                    setState(() => _loadError = null);
                    _load();
                  },
                  label: '重新打开',
                ),
              ],
            ),
          ),
        ),
      );
    }
    final page = Scaffold(
      resizeToAvoidBottomInset: false,
      body: AnimatedBuilder(
        animation: controller,
        builder: (_, _) => LayoutBuilder(
          builder: (context, constraints) {
            _width = constraints.maxWidth;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_width >= 1024) ...[
                  SizedBox(width: 240, child: _historyPanel()),
                  const VerticalDivider(width: 1, thickness: .6),
                ],
                Expanded(child: _chat()),
                if (_width >= 720) ...[
                  const VerticalDivider(width: 1, thickness: .6),
                  SizedBox(
                    width: 304,
                    child: _showcasePanel(scroll: _showcaseScroll),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
    if (!widget.standalone) return _deferred ? _entry(page) : page;
    // Its own route has no navigation bars to keep clear of the system bars.
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(maintainBottomViewPadding: true, child: page),
    );
  }

  late List<int> _turnStarts;

  Widget _chat() {
    final controller = _controller!;
    final model = controller.model;
    final messages = controller.messages;
    _turnStarts = controller.turnStarts;
    // The initial tail is the origin. Older turns grow upwards without
    // changing the scroll offset of any visible row. Appends grow downwards
    // as before, so dragging, follow and jump-to-latest keep their direction.
    if (messages.isEmpty || (_center ?? 0) > _turnStarts.length) {
      _center = null;
      _earlier = _batch;
      _scroll.restored = null;
    }
    if (messages.isNotEmpty) {
      _center ??= _preparing || _selectedTail || _turnStarts.length > 8
          ? _turnStarts.length - (controller.busy ? 1 : 0)
          : 0;
    }
    final buildMessages = _messageBuilder(controller, model);
    return Column(
      children: [
        if (MobileUi.enabledOf(context))
          MobileToolbar(
            height: 56,
            title: Text(controller.conversation.title),
            showBack: widget.standalone,
            shortcuts: [
              MobileToolbarButton(
                label: '历史对话',
                icon: const Icon(Icons.history),
                onPressed: _history,
              ),
              MobileToolbarButton(
                label: '展示漫画',
                icon: const Icon(Icons.view_sidebar_outlined),
                count: controller.showcases.isEmpty ? null : _showcaseCount,
                onPressed: _showcase,
              ),
              MobileToolbarButton(
                key: const ValueKey('agent-settings'),
                label: 'Agent 设置',
                icon: const Icon(Icons.tune),
                onPressed: () => _act(_settings),
              ),
              MobileToolbarButton(
                label: '新对话',
                icon: const Icon(Icons.add_comment_outlined),
                onPressed: () => _act(controller.newConversation),
              ),
            ],
          )
        else
          SizedBox(
            height: 56,
            child: Row(
              children: [
                const SizedBox(width: 8),
                if (widget.standalone) ...[
                  IconButton(
                    key: const ValueKey('agent-back'),
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back),
                  ),
                  const SizedBox(width: 8),
                ],
                if (_width < 1024) ...[
                  IconButton(
                    tooltip: '历史对话',
                    onPressed: _history,
                    icon: const Icon(Icons.history),
                  ),
                  const SizedBox(width: 8),
                ] else
                  const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    controller.conversation.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20),
                  ),
                ),
                IconButton(
                  tooltip: '新对话',
                  onPressed: () => _act(controller.newConversation),
                  icon: const Icon(Icons.add_comment_outlined),
                ),
                if (_width < 720)
                  _showcaseBadge(
                    IconButton(
                      tooltip: '展示漫画',
                      onPressed: () => _showcase(),
                      icon: const Icon(Icons.view_sidebar_outlined),
                    ),
                  ),
                IconButton(
                  key: const ValueKey('agent-settings'),
                  tooltip: 'Agent 设置',
                  onPressed: () => _act(_settings),
                  icon: const Icon(Icons.tune),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        if (model != null &&
            !(widget.modelHeaderBridge != null &&
                agentUsesMobileModelHeader(context)))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: AgentModelPickerButton(controller: controller),
          ),
        const Divider(height: 1, thickness: .6),
        Expanded(
          child: MobileUi.enabledOf(context)
              ? AgentChatOverlay(
                  body: buildMessages,
                  controls: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ..._actions(controller),
                      if (model != null) _contextStatus(),
                      _composer(),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Expanded(child: buildMessages(0)),
                    ..._actions(controller),
                    AgentFloatingComposer(
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (model != null) _contextStatus(),
                            _composer(),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: MobileDockInset.of(context)),
                  ],
                ),
        ),
      ],
    );
  }

  Widget Function(double) _messageBuilder(
    AgentController controller,
    AgentModel? model,
  ) {
    if (controller.messages.isEmpty) {
      final empty = _empty(model == null);
      return (clearance) => Padding(
        padding: EdgeInsets.only(bottom: clearance),
        child: empty,
      );
    }
    final timeline = _timeline(controller);
    return (clearance) => Listener(
      key: ValueKey(controller.conversation.id),
      // Holding a fling is not reported as an active scroll, but
      // must still keep streaming output from moving the viewport.
      onPointerDown: (event) => _scrollPointers.add(event.pointer),
      onPointerUp: _onScrollPointerEnd,
      onPointerCancel: _onScrollPointerEnd,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMessageMetrics,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onMessageScroll,
          child: AgentMarkdownScope(
            queue: _markdown!,
            child: timeline(clearance),
          ),
        ),
      ),
    );
  }

  // On entry only mount the newest turn first. Extend upward on subsequent
  // frames, reusing already built turns. A saved deep anchor needs its full
  // local window from the outset.
  final _initialRows = ValueNotifier<int>(_batch);
  void _stageRows() {
    _initialRows.value = 1;
    final list = _historyList;
    void grow(Duration _) {
      if (!mounted || list != _historyList || _initialRows.value >= _batch) {
        return;
      }
      _initialRows.value = math.min(_batch, _initialRows.value * 2);
      if (_initialRows.value < _batch) {
        WidgetsBinding.instance.addPostFrameCallback(grow);
      }
    }

    WidgetsBinding.instance.addPostFrameCallback(grow);
  }

  bool _readingHistory() => !_followOutput && !_preparing;

  // Build the delegates once for this controller update. Keyboard and
  // composer height changes only need to move the end padding, not recreate
  // the visible turns or restart their Markdown work.
  Widget Function(double) _timeline(AgentController controller) {
    if (_timelineConversation != controller.conversation.id &&
        (_deferred || _selectedTail) &&
        _scroll.restored == null &&
        (_center ?? 0) > 2) {
      _stageRows();
    }

    _timelineConversation = controller.conversation.id;
    final center = _center!;
    final earlier = math.min(center, _earlier);
    final mountedTurns = <int, Widget>{};
    Widget earlierTurn(int i) => IndexedSemantics(
      index: earlier - i - 1,
      child: _turn(controller, center - i - 1),
    );
    final history = <Widget>[
      if (center > earlier)
        SliverToBoxAdapter(
          child: Center(
            child: TextButton(
              onPressed: () => setState(() => _earlier += _batch),
              child: const Text('加载更早的消息'),
            ),
          ),
        ),
      if (earlier > 0)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          sliver: ValueListenableBuilder<int>(
            valueListenable: _initialRows,
            builder: (_, limit, _) => AgentTurnList(
              key: _historyList,
              itemCount: limit < _batch ? math.min(limit, earlier) : earlier,
              reading: _readingHistory,
              itemBuilder: (_, i) => i < _batch
                  ? mountedTurns.putIfAbsent(i, () => earlierTurn(i))
                  : earlierTurn(i),
            ),
          ),
        ),
    ];
    final recent = AgentTurnList(
      key: _recentList,
      itemCount: _turnStarts.length - center,
      reading: _readingHistory,
      itemBuilder: (_, i) => IndexedSemantics(
        index: earlier + i,
        child: _turn(controller, center + i),
      ),
    );
    return (clearance) => ValueListenableBuilder<bool>(
      valueListenable: _belowBottom,
      builder: (_, away, _) => CustomScrollView(
        key: const ValueKey('agent-messages'),
        controller: _scroll,
        center: _tail,
        // Leave entry and streaming cheap. While browsing, give the worker
        // a head start before showing the next turn beyond a placeholder.
        scrollCacheExtent: away && _readingHistory()
            ? const ScrollCacheExtent.viewport(1)
            : const ScrollCacheExtent.pixels(100),
        anchor: center == 0 ? 0 : 1,
        semanticChildCount: earlier + _turnStarts.length - center,
        slivers: [
          ...history,
          SliverPadding(
            key: _tail,
            padding: EdgeInsets.fromLTRB(
              20,
              center == 0 ? 12 : 0,
              20,
              clearance + 4,
            ),
            sliver: recent,
          ),
        ],
      ),
    );
  }

  Widget _turn(AgentController controller, int index) {
    final start = _turnStarts[index];
    final end = index + 1 < _turnStarts.length
        ? _turnStarts[index + 1]
        : controller.messages.length;
    final messages = controller.messages.sublist(start, end);
    final message = messages.first;
    if (message.role == 'user' && !message.isFollowUp) {
      return Align(
        key: ValueKey(message.id),
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: AgentUserMessageView(
            message: message,
            busy: controller.busy,
            imageLoader: (message, image) =>
                controller.store.imageBytes(message.conversationId, image.id),
            fileLoader: (message, file) =>
                controller.store.textFileBytes(message.conversationId, file.id),
            onEdit: () async {
              final text = await _editText(
                '编辑后重发（替换后续回复）',
                message.text,
                multiline: true,
              );
              if (text != null) {
                await _act(() => controller.editAndResend(message, text));
              }
            },
          ),
        ),
      );
    }
    final current = index == _turnStarts.length - 1;
    Widget turn(BuildContext context) => AgentTurnView(
      streamKeys: _streamKeys,
      messages: messages,
      imageLoader: (message, image) =>
          controller.store.imageBytes(message.conversationId, image.id),
      fileLoader: (message, file) =>
          controller.store.textFileBytes(message.conversationId, file.id),
      running: current && controller.busy,
      interrupted:
          current && controller.error != null && controller.hasUnfinishedTask,
      modelName:
          controller.store.settings.findModel(message.modelId)?.name ?? '未配置模型',
      busy: controller.busy,
      onRegenerate: current ? () => _act(controller.regenerate) : null,
      canRetry: controller.canRetry,
      onRetry: (message, call) =>
          _act(() => controller.retryTool(message, call)),
      onShowcase: (id) => _showcase(id),
      hasUndo: (id) => controller.store.hasUndo(id, controller.conversation.id),
      onUndo: (id) => _act(() async {
        final result = await controller.undo(id);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '恢复 ${result['restored']} 本，跳过 ${result['skipped']} 本，失败 ${result['failed']} 本',
              ),
            ),
          );
        }
      }),
    );
    return Align(
      key: ValueKey(message.id),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        // Only the running turn follows streamed text.
        child: current && controller.busy
            ? ValueListenableBuilder<int>(
                valueListenable: controller.streamRevision,
                builder: (context, _, _) => turn(context),
              )
            : turn(context),
      ),
    );
  }

  List<Widget> _actions(AgentController controller) => [
    if (controller.confirmation != null)
      _confirmation(controller.confirmation!),
    if (!controller.busy && controller.error != null)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _boundedNotice(
              Text(
                controller.error!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                if (MobileUi.enabledOf(context)) ...[
                  if (controller.pendingMessages.isEmpty)
                    prism.TextButton.icon(
                      onPressed: () => _act(controller.resume),
                      icon: const Icon(Icons.play_arrow, size: 16),
                      label: const Text('继续'),
                    ),
                  MobileMenuButton(
                    label: '重试回复',
                    icon: const Icon(Icons.refresh),
                    items: [
                      prism.PopupMenuItem(
                        label: '沿用原模型重新生成',
                        onPressed: () => _act(controller.regenerate),
                      ),
                      prism.PopupMenuItem(
                        label: '用当前模型重试',
                        onPressed: () => _act(
                          () => controller.regenerate(useCurrentModel: true),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  if (controller.pendingMessages.isEmpty)
                    TextButton.icon(
                      onPressed: () => _act(controller.resume),
                      icon: const Icon(Icons.play_arrow, size: 16),
                      label: const Text('继续'),
                    ),
                  PopupMenuButton<String>(
                    tooltip: '重试回复',
                    onSelected: (value) => _act(
                      () => controller.regenerate(
                        useCurrentModel: value == 'current',
                      ),
                    ),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'original',
                        child: Text('沿用原模型重新生成'),
                      ),
                      PopupMenuItem(value: 'current', child: Text('用当前模型重试')),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('重新生成'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    AgentQueueStatus(
      controller: controller,
      onResume: () => _act(controller.resume),
      onCancel: (id) => _act(() async => controller.cancelQueuedMessage(id)),
    ),
  ];

  int get _showcaseCount =>
      _controller!.showcases.fold<int>(0, (n, g) => n + g.comics.length);

  Widget _showcaseBadge(Widget button) {
    final groups = _controller!.showcases;
    return Badge(
      isLabelVisible: groups.isNotEmpty,
      label: Text('$_showcaseCount'),
      child: button,
    );
  }

  Widget _empty(bool noModel) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.auto_awesome,
            size: 42,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            noModel ? '先连接一个模型' : '让 Agent 帮你整理漫画',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            noModel ? '配置模型后，即可通过对话搜索漫画、整理收藏和稍后再看。' : '告诉我漫画名称或源 ID，以及你想进行的操作。',
            textAlign: TextAlign.center,
          ),
          if (noModel) ...[
            const SizedBox(height: 20),
            AgentActionButton(
              primary: true,
              onPressed: () => _act(_settings),
              icon: Icons.settings_outlined,
              label: '配置模型',
            ),
          ],
          const SizedBox(height: 8),
          AgentActionButton(
            onPressed: () => Navigator.of(context).push(
              MobileUi.enabledOf(context)
                  ? AppPageRoute<void>(
                      mobile: true,
                      builder: (_) => const ComicSourcePage(),
                    )
                  : MaterialPageRoute<void>(
                      builder: (_) => const ComicSourcePage(),
                    ),
            ),
            icon: Icons.extension_outlined,
            label: '管理漫画源',
          ),
        ],
      ),
    ),
  );

  Widget _contextStatus() {
    final controller = _controller!;
    final usage = controller.usage;
    final capacity = controller.model!.contextWindowTokens;
    final label = controller.compacting
        ? '正在压缩上下文…'
        : controller.compactionQueued
        ? '压缩已排队，当前操作结束后处理'
        : usage == null
        ? controller.contextNotice ?? '上下文 · 等待接口统计'
        : '上下文 ${usage.totalTokens} / $capacity · ${(usage.totalTokens / capacity * 100).toStringAsFixed(1)}%';
    final detail = usage == null
        ? '等待模型返回 token 使用统计后更新占用量。达到容量90%时自动压缩。'
        : '最近一次响应：输入 ${usage.inputTokens ?? "未知"}（其中缓存 ${usage.cachedTokens ?? "未知"}），输出 ${usage.outputTokens ?? "未知"}。总计 ${usage.totalTokens} tokens。缓存属于输入时不重复计数。';
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final VoidCallback? compact =
        controller.compacting ||
            controller.compactionQueued ||
            controller.isStopping ||
            (!controller.busy && !controller.canCompact)
        ? null
        : () => _act(controller.requestCompaction);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        8,
        MobileUi.enabledOf(context) ? 0 : 2,
        8,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            // Tapping the status moves to the newest message.
            child: ValueListenableBuilder<bool>(
              valueListenable: _belowBottom,
              builder: (context, below, _) => Semantics(
                button: true,
                label: below ? '跳到最新消息' : null,
                child: InkWell(
                  key: const ValueKey('agent-jump-bottom'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: _jumpToBottom,
                  child: Container(
                    constraints: BoxConstraints(
                      minHeight: MobileUi.enabledOf(context) ? 44 : 0,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.data_usage, size: 14, color: color),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Tooltip(
                            message: detail,
                            child: Text(
                              label,
                              key: const ValueKey('agent-context-status'),
                              style: Theme.of(
                                context,
                              ).textTheme.bodySmall?.copyWith(color: color),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (below) ...[
                          const SizedBox(width: 4),
                          RotatedBox(
                            key: const ValueKey('agent-jump-bottom-icon'),
                            quarterTurns: 1,
                            child: Icon(
                              Icons.double_arrow_rounded,
                              size: 14,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (MobileUi.enabledOf(context))
            SizedBox.square(
              dimension: 44,
              child: MobileToolbarButton(
                key: const ValueKey('agent-compact'),
                label: '压缩上下文',
                onPressed: compact,
                icon: const Icon(Icons.compress_rounded, size: 18),
              ),
            )
          else
            IconButton(
              key: const ValueKey('agent-compact'),
              tooltip: '压缩上下文',
              onPressed: compact,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.compress_rounded, size: 18),
            ),
        ],
      ),
    );
  }

  Widget _composer() {
    final controller = _controller!;
    return Padding(
      padding: MobileUi.enabledOf(context)
          ? const EdgeInsets.fromLTRB(6, 0, 6, 4)
          : const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Shortcuts(
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              const _SendAgentIntent(),
          const SingleActivator(LogicalKeyboardKey.enter, meta: true):
              const _SendAgentIntent(),
        },
        child: Actions(
          actions: {
            _SendAgentIntent: CallbackAction<_SendAgentIntent>(
              onInvoke: (_) {
                _send();
                return null;
              },
            ),
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_draftImages.isNotEmpty || _draftFiles.isNotEmpty) ...[
                AgentAttachmentStrip(
                  key: const ValueKey('agent-draft-attachments'),
                  images: _draftImages
                      .map((image) => image.attachment)
                      .toList(),
                  files: _draftFiles.map((file) => file.attachment).toList(),
                  readImage: (image) => _draftImages
                      .firstWhere((draft) => draft.attachment.id == image.id)
                      .bytes,
                  readFile: (file) => _draftFiles
                      .firstWhere((draft) => draft.attachment.id == file.id)
                      .bytes,
                  onRemoveImage: (image) => setState(
                    () => _draftImages.removeWhere(
                      (draft) => draft.attachment.id == image.id,
                    ),
                  ),
                  onRemoveFile: (file) => setState(
                    () => _draftFiles.removeWhere(
                      (draft) => draft.attachment.id == file.id,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (MobileUi.enabledOf(context))
                    if (_pickingAttachments || controller.isStopping)
                      MobileToolbarButton(
                        key: const ValueKey('agent-attach'),
                        label: '添加附件',
                        onPressed: null,
                        icon: _pickingAttachments
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.attach_file, size: 22),
                      )
                    else
                      MobileMenuButton(
                        key: const ValueKey('agent-attach'),
                        label: '添加附件',
                        icon: const Icon(Icons.attach_file, size: 22),
                        items: [
                          prism.PopupMenuItem(
                            label: '上传图片',
                            onPressed: () =>
                                _pickAttachments(_AgentAttachmentType.images),
                          ),
                          prism.PopupMenuItem(
                            label: '上传文件',
                            onPressed: () =>
                                _pickAttachments(_AgentAttachmentType.files),
                          ),
                        ],
                      )
                  else
                    PopupMenuButton<_AgentAttachmentType>(
                      key: const ValueKey('agent-attach'),
                      tooltip: '添加附件',
                      enabled: !_pickingAttachments && !controller.isStopping,
                      onSelected: _pickAttachments,
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          key: ValueKey('agent-upload-images'),
                          value: _AgentAttachmentType.images,
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.photo_library_outlined),
                            title: Text('上传图片'),
                          ),
                        ),
                        PopupMenuItem(
                          key: ValueKey('agent-upload-files'),
                          value: _AgentAttachmentType.files,
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.description_outlined),
                            title: Text('上传文件'),
                          ),
                        ),
                      ],
                      icon: _pickingAttachments
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.attach_file, size: 22),
                    ),
                  Expanded(
                    child: MobileUi.enabledOf(context)
                        ? prism.TextField(
                            key: const ValueKey('agent-input'),
                            controller: _draft,
                            minLines: 1,
                            maxLines: 5,
                            textInputAction: TextInputAction.newline,
                            decoration: prism.InputDecoration(
                              hintText: '输入消息…',
                              hintMaxLines: 1,
                              filled: true,
                              fillColor: Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHigh,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                          )
                        : TextField(
                            key: const ValueKey('agent-input'),
                            controller: _draft,
                            minLines: 1,
                            maxLines: 5,
                            textInputAction: TextInputAction.newline,
                            // Filled like the search bar on the home page.
                            decoration: InputDecoration(
                              hintText: '输入消息…',
                              filled: true,
                              fillColor: Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHigh,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 14,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _draft,
                    builder: (context, value, _) {
                      final hasContent =
                          value.text.trim().isNotEmpty ||
                          _draftImages.isNotEmpty ||
                          _draftFiles.isNotEmpty;
                      final pause = controller.busy && !hasContent;
                      final mobile = MobileUi.enabledOf(context);
                      final disabled =
                          controller.isStopping || _pickingAttachments;
                      if (controller.busy && hasContent) {
                        if (mobile) {
                          if (disabled) {
                            return const MobileToolbarButton(
                              key: ValueKey('agent-send'),
                              label: '选择发送方式',
                              icon: Icon(Icons.arrow_upward, size: 20),
                              onPressed: null,
                            );
                          }
                          return MobileMenuButton(
                            key: const ValueKey('agent-send'),
                            label: '选择发送方式',
                            icon: const Icon(Icons.arrow_upward, size: 20),
                            items: [
                              prism.PopupMenuItem(
                                label: '插入消息',
                                subtitle: '随下一次请求处理',
                                onPressed: () =>
                                    _send(mode: AgentSendMode.insert),
                              ),
                              prism.PopupMenuItem(
                                label: '排队消息',
                                subtitle: '当前任务完成后处理',
                                onPressed: () =>
                                    _send(mode: AgentSendMode.queue),
                              ),
                            ],
                          );
                        }
                        final scheme = Theme.of(context).colorScheme;
                        return PopupMenuButton<AgentSendMode>(
                          key: const ValueKey('agent-send'),
                          tooltip: '选择发送方式',
                          enabled:
                              !controller.isStopping && !_pickingAttachments,
                          onSelected: (mode) => _send(mode: mode),
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.primary,
                            foregroundColor: scheme.onPrimary,
                          ),
                          icon: const Icon(Icons.arrow_upward, size: 20),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              key: ValueKey('agent-send-insert'),
                              value: AgentSendMode.insert,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.input_rounded),
                                title: Text('插入消息'),
                                subtitle: Text('随下一次请求处理'),
                              ),
                            ),
                            PopupMenuItem(
                              key: ValueKey('agent-send-queue'),
                              value: AgentSendMode.queue,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.playlist_add_rounded),
                                title: Text('排队消息'),
                                subtitle: Text('当前任务完成后处理'),
                              ),
                            ),
                          ],
                        );
                      }
                      final key = ValueKey(pause ? 'agent-stop' : 'agent-send');
                      final tooltip = pause ? '暂停' : '发送（Ctrl+Enter）';
                      final VoidCallback? onPressed = controller.isStopping
                          ? null
                          : pause
                          ? controller.stop
                          : _pickingAttachments || !hasContent
                          ? null
                          : _send;
                      final icon = Icon(
                        pause ? Icons.pause_rounded : Icons.arrow_upward,
                        size: 20,
                      );
                      return mobile
                          ? KeyedSubtree(
                              key: key,
                              child: prism.IconButton.filled(
                                key: ValueKey(onPressed != null),
                                tooltip: tooltip,
                                icon: icon,
                                onPressed: onPressed,
                              ),
                            )
                          : IconButton.filled(
                              key: key,
                              tooltip: tooltip,
                              icon: icon,
                              onPressed: onPressed,
                            );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _boundedNotice(Widget text) => MobileUi.enabledOf(context)
      ? ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .14,
          ),
          child: SingleChildScrollView(primary: false, child: text),
        )
      : text;

  Widget _confirmation(AgentConfirmation confirmation) {
    final args = confirmation.arguments;
    final count = args['comics'] ?? args['comic_ids'] ?? args['keys'];
    const actions = {
      'pause': '暂停',
      'resume': '继续',
      'retry': '重试',
      'prioritize': '移到队首',
      'cancel': '取消并删除未完成文件',
    };
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.primaryContainer.withValues(alpha: .36),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant,
          width: .6,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '允许${agentToolLabels[confirmation.name] ?? confirmation.name}？',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            _boundedNotice(
              Text(
                [
                  if (count is List)
                    args['keys'] != null
                        ? '涉及 ${count.length} 个漫画源'
                        : '涉及 ${count.length} 本漫画',
                  if (args['source_key'] != null) '漫画源：${args['source_key']}',
                  if (args['action'] != null)
                    '操作：${actions[args['action']] ?? args['action']}',
                  if (args['folder'] != null) '收藏夹：${args['folder']}',
                  if (args['from_folder'] != null)
                    '从“${args['from_folder']}”移到“${args['to_folder']}”',
                  if (args['name'] != null) '名称：${args['name']}',
                  if (args['names'] is List)
                    '名称：${(args['names'] as List).join('、')}',
                  if (args['renames'] is List)
                    '重命名 ${(args['renames'] as List).length} 个收藏夹',
                  if (args['add'] is List && (args['add'] as List).isNotEmpty)
                    '添加：${(args['add'] as List).join('、')}',
                  if (args['remove'] is List &&
                      (args['remove'] as List).isNotEmpty)
                    '移除：${(args['remove'] as List).join('、')}',
                ].join(' · '),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                AgentActionButton(
                  primary: true,
                  onPressed: () => _controller!.answerConfirmation(true),
                  label: '允许',
                ),
                AgentActionButton(
                  onPressed: () => _controller!.answerConfirmation(false),
                  label: '拒绝',
                ),
                AgentActionButton(
                  onPressed: () =>
                      _controller!.answerConfirmation(true, allowSession: true),
                  label: '本会话允许',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _historyPanel({
    VoidCallback? close,
    ValueChanged<AgentConversation>? select,
    bool mobile = false,
  }) {
    final controller = _controller!;
    return ListenableBuilder(
      listenable: controller.historySearchChanges,
      builder: (_, _) => AgentHistoryPanel(
        conversations: controller.conversations,
        currentId: controller.conversation.id,
        search: _historySearch,
        onSearch: controller.searchHistory,
        searchState: controller.historySearchState,
        onNew: () => _act(controller.newConversation),
        mobile: mobile,
        close: close,
        onSelect:
            select ??
            (conversation) {
              close?.call();
              _selectHistory(conversation);
            },
        onRename: (conversation) async {
          final text = await _editText('重命名对话', conversation.title);
          if (text != null) controller.renameConversation(conversation, text);
        },
        onDelete: _deleteConversations,
      ),
    );
  }

  Widget _showcasePanel({
    VoidCallback? close,
    ScrollController? scroll,
    bool mobile = false,
  }) {
    final controller = _controller!;
    return AgentShowcasePanel(
      conversationId: controller.conversation.id,
      groups: controller.showcases,
      focusedGroup: _focusedGroup,
      focusRevision: _focusRevision,
      mobile: mobile,
      close: close,
      scroll: scroll,
      clear: controller.clearShowcases,
      hideGroup: controller.hideShowcase,
      hideComic: controller.hideComic,
    );
  }
}

class _SendAgentIntent extends Intent {
  const _SendAgentIntent();
}

/// Scrollable owns this activity, so a hold, drag or wheel scroll cancels it
/// through the same path as a fling. Each tick reads the latest laid-out end.
class _FollowLatest extends ScrollActivity {
  _FollowLatest(this.position, this.motionEnabled) : super(position) {
    _ticker = position.context.vsync.createTicker(_tick)..start();
  }
  final ScrollPositionWithSingleContext position;
  final bool Function() motionEnabled;
  late final Ticker _ticker;
  Duration _last = WidgetsBinding.instance.currentSystemFrameTimeStamp;
  late double _lastEnd = position.maxScrollExtent;
  double _speed = 0;
  double _growthRate = 0;
  static const _maxSpeed = 3600.0;
  static const _acceleration = 16000.0;
  static const _deceleration = 24000.0;

  void _tick(Duration _) {
    final now = WidgetsBinding.instance.currentSystemFrameTimeStamp;
    final seconds = (now - _last).inMicroseconds / 1e6;
    _last = now;
    final end = position.maxScrollExtent;
    final remaining = end - position.pixels;
    if (remaining <= .5 || !motionEnabled()) {
      position.setPixels(end);
      position.goIdle();
    } else if (seconds > 0) {
      // Estimate how fast revealed rows are extending the laid-out list.
      // The estimate fades between deliveries, and can only help close a
      // visible gap. A packet waiting for layout cannot move the viewport.
      final rate = ((end - _lastEnd) / seconds).clamp(0.0, _maxSpeed);
      _growthRate += (rate - _growthRate) * (1 - math.exp(-seconds / .09));
      _lastEnd = end;
      final feedback = remaining * (18 + 12 * remaining / (remaining + 72));
      final feedForward = math.min(_growthRate * .5, remaining * 8);
      final brakingSpeed = math.sqrt(2 * _deceleration * remaining);
      final target = math.min(
        feedback + feedForward,
        math.min(brakingSpeed, _maxSpeed),
      );
      // Limit velocity changes and the distance of a single tick after a hitch.
      final dt = math.min(seconds, .024);
      final next = target.clamp(
        _speed - _deceleration * dt,
        _speed + _acceleration * dt,
      );
      final step = math.min(remaining, (_speed + next) * .5 * dt);
      _speed = next;
      position.setPixels(position.pixels + step);
    }
  }

  @override
  bool get shouldIgnorePointer => false;
  @override
  bool get isScrolling => true;
  @override
  // A finger can take over at any time without inheriting automatic momentum.
  double get velocity => 0;
  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// PageStorage's automatic offset is shared with other scrollables on this
/// route and cannot distinguish an old reading position from a pinned tail.
class _ConversationScrollController extends ScrollController {
  _ConversationScrollController(this.pinHistory)
    : super(keepScrollOffset: false);

  final bool Function() pinHistory;

  double? restored;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _ConversationPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    restored: restored,
    pinHistory: pinHistory,
  );
}

class _ConversationPosition extends ScrollPositionWithSingleContext {
  _ConversationPosition({
    required super.physics,
    required super.context,
    required super.oldPosition,
    required double? restored,
    required this.pinHistory,
  }) : _startAtEnd = oldPosition == null && restored == null,
       super(initialPixels: restored ?? 0, keepScrollOffset: false);

  final bool _startAtEnd;
  final bool Function() pinHistory;
  int _corrections = 0;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    // When a short history replaces a placeholder, stay pinned in the
    // actual layout frame. Streaming, manual reading and drags keep control.
    if (hasContentDimensions &&
        pixels == this.maxScrollExtent &&
        pixels != maxScrollExtent &&
        maxScrollExtent.isFinite &&
        !isScrollingNotifier.value &&
        pinHistory()) {
      correctPixels(maxScrollExtent);
      return false;
    }
    // Correct during layout, before paint. SliverList may refine its estimate
    // after laying out the last turns. Leave headroom for viewport corrections.
    if (!hasContentDimensions && maxScrollExtent.isFinite && _corrections < 7) {
      final target = _startAtEnd
          ? maxScrollExtent
          : pixels.clamp(minScrollExtent, maxScrollExtent);
      if ((target - pixels).abs() > .01) {
        _corrections++;
        correctPixels(target);
        return false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}
