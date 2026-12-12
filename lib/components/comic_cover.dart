import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:venera_next/foundation/comic_cover.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';

CachedImageProvider? validatedComicCoverProvider(
  ComicCoverManager? manager,
  ComicCoverIdentity identity,
  ComicCoverSnapshot? snapshot, {
  VoidCallback? onMissing,
}) {
  final key = snapshot?.cacheKey;
  if (manager == null || snapshot == null || key == null) return null;
  return CachedImageProvider(
    snapshot.url,
    sourceKey: identity.sourceKey,
    cid: identity.id,
    cacheKey: key,
    onVersionMissing: () {
      manager.reportMissingVersion(identity, key);
      onMissing?.call();
    },
  );
}

/// Retains the caller's image presentation, including Hero, loading and errors.
/// A lease exists only while this cover intersects every enclosing viewport.
class ComicCoverImage extends StatefulWidget {
  const ComicCoverImage({
    super.key,
    required this.sourceKey,
    required this.id,
    required this.url,
    required this.image,
    required this.builder,
    this.manager,
    this.enabled = true,
    this.stored = false,
    this.waitForFrame = false,
  });
  final String sourceKey;
  final String id;
  final String url;
  final ImageProvider image;
  final Widget Function(ImageProvider, void Function({Object? error}) ready)
  builder;
  final bool waitForFrame;
  final ComicCoverManager? manager;
  final bool enabled;
  final bool stored;
  @override
  State<ComicCoverImage> createState() => _ComicCoverImageState();
}

class _ComicCoverImageState extends State<ComicCoverImage>
    with WidgetsBindingObserver {
  ComicCoverLease? _lease;
  ComicCoverSnapshot? _snapshot;
  final _positions = <ScrollPosition>{};
  bool _scheduled = false;
  bool _ready = false;
  bool _addressExpired = false;
  Timer? _settle;
  late ImageProvider _original;
  ComicCoverIdentity get _identity =>
      ComicCoverIdentity(widget.sourceKey, widget.id);
  ComicCoverManager? get _manager =>
      widget.manager ?? ComicCoverManager.instance;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    _original = widget.image;
    _snapshot = _manager?.snapshotFor(_identity);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindPositions();
  }

  void _bindPositions() {
    _unbindPositions();
    if (_manager == null || !widget.enabled) return;
    TickerMode.valuesOf(context);
    ModalRoute.isCurrentOf(context);
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final position = (element.state as ScrollableState).position;
        if (_positions.add(position)) position.addListener(_schedule);
      }
      return true;
    });
    _schedule();
  }

  @override
  void didUpdateWidget(ComicCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.sourceKey != widget.sourceKey ||
        oldWidget.manager != widget.manager ||
        oldWidget.enabled != widget.enabled ||
        oldWidget.stored != widget.stored) {
      _release();
      _original = widget.image;
      if (oldWidget.id != widget.id ||
          oldWidget.sourceKey != widget.sourceKey ||
          oldWidget.image != widget.image) {
        _ready = false;
        _addressExpired = false;
      }
      _bindPositions();
      _snapshot = _manager?.snapshotFor(_identity);
    } else if (oldWidget.url != widget.url) {
      final manager = _manager;
      if (manager == null ||
          !widget.enabled ||
          widget.url.startsWith('file://')) {
        _original = widget.image;
        _release();
        _snapshot = null;
      } else {
        manager.offerUrl(_identity, widget.url);
      }
    } else if (_snapshot?.cacheKey == null && widget.image != oldWidget.image) {
      _original = widget.image;
    }
    _schedule();
  }

  void _imageReady({Object? error}) {
    if (!mounted) return;
    _addressExpired =
        widget.stored &&
        widget.image is CachedImageProvider &&
        CachedImageProvider.isExpiredAddress(error);
    if (_ready) return;
    _ready = true;
    _schedule();
  }

  void _schedule() {
    if (_scheduled ||
        !mounted ||
        _manager == null ||
        !widget.enabled ||
        (widget.waitForFrame && !_ready && _lease == null)) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _updateVisibility();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _visible() {
    if (!widget.enabled ||
        !_foreground ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false ||
        widget.sourceKey == 'local' ||
        widget.url.trim().isEmpty ||
        widget.url.startsWith('file://')) {
      return false;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        box.size.isEmpty) {
      return false;
    }
    var ancestor = box.parent;
    while (ancestor != null) {
      if (ancestor is RenderAbstractViewport) {
        final bounds = MatrixUtils.transformRect(
          box.getTransformTo(ancestor),
          Offset.zero & box.size,
        );
        if (!bounds.overlaps(ancestor.paintBounds)) return false;
      }
      ancestor = ancestor.parent;
    }
    return true;
  }

  void _updateVisibility() {
    final manager = _manager;
    if (manager == null || manager.isClosed || !_visible()) {
      _release();
      return;
    }
    if (_lease != null || _settle != null || (widget.waitForFrame && !_ready)) {
      return;
    }
    // Fast flings should not enqueue metadata or network work. The original
    // image provider has already delivered its first frame (or failed).
    _settle = Timer(const Duration(milliseconds: 450), () {
      _settle = null;
      if (!mounted || manager.isClosed || !_visible()) return;
      _lease = manager.acquire(
        _identity,
        widget.url,
        stored: widget.stored,
        addressExpired: _addressExpired,
      );
      _lease!.changes.addListener(_changed);
      _changed();
    });
  }

  void _changed() {
    if (!mounted || _lease == null) return;
    final next = _lease!.snapshot;
    if (next.cacheKey == _snapshot?.cacheKey &&
        (next.cacheKey == null || next.url == _snapshot?.url)) {
      return;
    }
    setState(() => _snapshot = next);
  }

  void _release() {
    _settle?.cancel();
    _settle = null;
    final lease = _lease;
    if (lease == null) return;
    _snapshot = lease.snapshot;
    lease.changes.removeListener(_changed);
    lease.release();
    _lease = null;
  }

  void _unbindPositions() {
    for (final position in _positions) {
      position.removeListener(_schedule);
    }
    _positions.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _release();
    _schedule();
  }

  @override
  void dispose() {
    _release();
    _unbindPositions();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final identity = _identity;
    final snapshot = _snapshot;
    final image =
        !widget.enabled ||
            widget.sourceKey == 'local' ||
            widget.url.startsWith('file://')
        ? widget.image
        : validatedComicCoverProvider(
                widget.manager ?? ComicCoverManager.instance,
                identity,
                snapshot,
                onMissing: () {
                  // The provider can finish before the 450 ms visible lease.
                  // Do not wait for it (or replace a newer version).
                  if (mounted &&
                      _identity == identity &&
                      _snapshot?.cacheKey == snapshot?.cacheKey) {
                    setState(() {
                      _snapshot = null;
                      _original = widget.image;
                    });
                  }
                },
              ) ??
              _original;
    // A recycled tile can keep the previous frame only for the same comic.
    return KeyedSubtree(
      key: ValueKey(identity),
      child: widget.builder(image, _imageReady),
    );
  }
}
