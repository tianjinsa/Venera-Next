import 'image_position.dart';

class WaterfallImageRef {
  final ReaderImagePosition position;
  final String imageKey;
  final bool isFirstInSegment;

  const WaterfallImageRef({
    required this.position,
    required this.imageKey,
    this.isFirstInSegment = false,
  });
}

class WaterfallChapterSegment {
  final int chapter;
  final String eid;
  final List<String> images;
  final Set<int> cached = {};

  WaterfallChapterSegment({
    required this.chapter,
    required this.eid,
    required List<String> images,
  }) : images = List.unmodifiable(images);
}

/// Read access for view adapters; chapter insertion/reset belongs to the owner.
abstract interface class WaterfallFlowView {
  List<WaterfallChapterSegment> get segments;
  bool get isEmpty;
  int get imageCount;
  int? get firstChapter;
  int? get lastChapter;
  WaterfallChapterSegment? segmentOfChapter(int chapter);
  WaterfallImageRef? imageRefAt(int index);
  int? imageIndexOf(ReaderImagePosition position, {String? imageKey});
}

class WaterfallChapterFlow implements WaterfallFlowView {
  WaterfallChapterFlow({List<WaterfallChapterSegment>? segments}) {
    if (segments != null) {
      for (final segment in segments) {
        _insert(segment);
      }
    }
  }

  final _segments = <WaterfallChapterSegment>[];
  // One entry per chapter, independent of how many images it contains.
  // Inclusive ends may repeat when a source returns empty chapters.
  final _ends = <int>[];
  final _byChapter = <int, int>{};

  @override
  List<WaterfallChapterSegment> get segments => List.unmodifiable(_segments);

  @override
  bool get isEmpty => _segments.isEmpty;

  @override
  int get imageCount => _ends.lastOrNull ?? 0;

  @override
  int? get firstChapter => _segments.firstOrNull?.chapter;

  @override
  int? get lastChapter => _segments.lastOrNull?.chapter;

  @override
  WaterfallChapterSegment? segmentOfChapter(int chapter) {
    final slot = _slotOf(chapter);
    return slot == null ? null : _segments[slot];
  }

  @override
  WaterfallImageRef? imageRefAt(int index) {
    if (index <= 0 || index > imageCount) return null;
    var high = _ends.length - 1;
    // The last loaded chapter is a common target during forward reading.
    var low = index > _startOf(high) ? high : 0;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_ends[mid] < index) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final segment = _segments[low];
    final page = index - _startOf(low);
    return WaterfallImageRef(
      position: ReaderImagePosition(
        chapter: segment.chapter,
        imageNumber: page,
        chapterId: segment.eid,
      ),
      imageKey: segment.images[page - 1],
      isFirstInSegment: page == 1,
    );
  }

  int? _slotOf(int chapter) {
    if (_segments.isEmpty) return null;
    // Consecutive chapters have a direct offset. Jumps can leave gaps.
    final slot = chapter - _segments.first.chapter;
    if (slot >= 0 &&
        slot < _segments.length &&
        _segments[slot].chapter == chapter) {
      return slot;
    }
    return _byChapter[chapter];
  }

  int _startOf(int slot) => slot == 0 ? 0 : _ends[slot - 1];

  @override
  int? imageIndexOf(ReaderImagePosition position, {String? imageKey}) {
    final slot = _slotOf(position.chapter);
    if (slot == null) return null;
    final segment = _segments[slot];
    final page = position.imageNumber;
    if (segment.eid != position.chapterId ||
        page <= 0 ||
        page > segment.images.length ||
        (imageKey != null && segment.images[page - 1] != imageKey)) {
      return null;
    }
    return _startOf(slot) + page;
  }

  bool shouldLoadAfter({
    required int current,
    required int threshold,
    required int maxChapter,
  }) {
    if (_segments.isEmpty) return false;
    if (imageCount - current >= threshold) return false;
    return _segments.last.chapter < maxChapter;
  }

  bool shouldLoadBefore({required int current, required int threshold}) {
    if (_segments.isEmpty) return false;
    if (current > threshold) return false;
    return _segments.first.chapter > 1;
  }

  void addAfter(WaterfallChapterSegment segment) => _insert(segment);

  int addBefore(WaterfallChapterSegment segment) => _insert(segment);

  int _insert(WaterfallChapterSegment segment) {
    if (_byChapter.containsKey(segment.chapter)) return 0;
    // The common append only writes the new slot. A prepend or an
    // out-of-order insertion shifts precisely the affected suffix.
    var slot = _segments.length;
    while (slot > 0 && _segments[slot - 1].chapter > segment.chapter) {
      slot--;
    }
    _segments.insert(slot, segment);
    _ends.add(0);
    for (var i = slot; i < _segments.length; i++) {
      final item = _segments[i];
      _byChapter[item.chapter] = i;
      _ends[i] = _startOf(i) + item.images.length;
    }
    return segment.images.length;
  }

  void reset(WaterfallChapterSegment segment) {
    _segments.clear();
    _ends.clear();
    _byChapter.clear();
    _insert(segment);
  }
}
