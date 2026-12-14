import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/reader/comic_image.dart';
import 'package:venera_next/features/reader/continuous_data.dart';
import 'package:venera_next/features/reader/continuous_view.dart';
import 'package:venera_next/features/reader/display_image_provider.dart';
import 'package:venera_next/features/reader/reader_controller.dart';
import 'package:venera_next/features/reader/reader_viewport.dart';
import 'package:venera_next/foundation/image_provider/reader_image.dart';
import 'package:venera_next/foundation/image_work.dart';

class _Stream extends ImageStreamCompleter {
  void failLoad() => reportError(exception: StateError('test image failure'));

  void frame(int width, int height) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(Colors.grey, ui.BlendMode.src);
    final picture = recorder.endRecording();
    setImage(ImageInfo(image: picture.toImageSync(width, height)));
    picture.dispose();
  }
}

class _Fixture {
  _Fixture({
    this.chapter = 1,
    this.vertical = true,
    this.reverse = false,
    this.crossChapter = true,
    this.pages = count,
    this.screen = size,
    int initialPage = 1,
  }) {
    navigation =
        ReaderController(
            pageCount: () => pages,
            chapterCount: () => chapter,
            animationEnabled: () => false,
            viewport: () => viewport.current,
            onChanged: () {},
            onPageChanged: () {},
            onError: (error, _) => fail('$error'),
          )
          ..restoreChapter(chapter)
          ..replaceChapterImages(keys(chapter))
          ..reportPage(initialPage);
    for (var ch = 1; ch <= chapter; ch++) {
      for (var page = 1; page <= pages; page++) {
        final provider = ReaderImageProvider(
          keys(ch)[page - 1],
          null,
          'loading-book',
          'chapter-$ch',
          page,
          enableResize: true,
        );
        final stream = _Stream();
        streams[(ch, page)] = stream;
        PaintingBinding.instance.imageCache.putIfAbsent(provider, () => stream);
      }
    }
  }

  static const count = 8;
  static const size = Size(400, 600);
  final int chapter, pages;
  final Size screen;
  final bool vertical, reverse, crossChapter;
  final work = ImageWork();
  final viewport = ReaderViewportBinding();
  final previous = Completer<List<String>>();
  final streams = <(int, int), _Stream>{};
  late final ReaderController navigation;
  ContinuousModeState get state => viewport.current! as ContinuousModeState;
  List<String> keys(int chapter) =>
      List.generate(pages, (i) => 'file://controlled-$chapter-$i');
  void frame(int chapter, int page, {int width = 40, int height = 60}) =>
      streams[(chapter, page)]!.frame(width, height);
  Finder image(int chapter, int page) => find.byWidgetPredicate(
    (widget) =>
        widget is ComicImage &&
        widget.image is ReaderDisplayImageProvider &&
        (widget.image as ReaderDisplayImageProvider).image.eid ==
            'chapter-$chapter' &&
        (widget.image as ReaderDisplayImageProvider).image.page == page,
  );

  Future<void> mount(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: Material(
          child: ReaderContinuousView(
            data: ReaderContinuousData(
              vertical: vertical,
              reverse: reverse,
              crossChapter: crossChapter,
              firstChapter: chapter == 1,
              lastChapter: true,
              maxChapter: chapter,
              preloadCount: 0,
              splitWideImages: false,
              invertSplit: false,
              scrollSpeed: 1,
              limitImageWidth: false,
              sideMargin: 0,
              doubleTapCollect: false,
              centerLongPressZoom: true,
              sourceKey: null,
              comicId: 'loading-book',
            ),
            imageWork: work,
            navigation: navigation,
            loadChapter: (_, _) => previous.future,
            chapterId: (chapter) => 'chapter-$chapter',
            chapterTitle: (chapter) => 'Chapter $chapter',
            onViewportChanged: viewport.update,
            onUpdate: () {},
            onFloatingButton: (_) {},
            onCollectImage: () {},
            onActiveChapterChanged: () {},
            onContentLoading: (_) {},
            onPreviousError: (error, _) => fail('$error'),
            onNavigationError: (_, error, _) => fail('$error'),
            readerSize: () => screen,
            readImage: (_) async => null,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> dispose(WidgetTester tester) async {
    if (!previous.isCompleted) previous.complete(keys(1));
    await tester.pumpWidget(const SizedBox());
    final closing = work.dispose();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await tester.pump();
    await closing;
    ComicImage.clear();
  }
}

void main() {
  for (final rtl in [false, true]) {
    final mode = rtl ? 'rtl' : 'ltr';
    for (final direction in TextDirection.values) {
      testWidgets(
        '$mode fits width and follows horizontal drags from page one ($direction)',
        (tester) async {
          final fixture = _Fixture(
            vertical: false,
            reverse: rtl,
            crossChapter: false,
          );
          try {
            for (var i = 1; i <= fixture.pages; i++) {
              fixture.frame(1, i, width: 80, height: 40);
            }
            await fixture.mount(tester, direction: direction);
            final sign = rtl ? 1.0 : -1.0;
            final width = fixture.screen.width;
            Rect bounds(int page) => tester.getRect(fixture.image(1, page));
            expect(fixture.navigation.state.page, 1);
            expect(bounds(1), const Rect.fromLTWH(0, 200, 400, 200));
            expect(fixture.state.scrollController.position.extentBefore, 0);
            final drag = await tester.startGesture(Offset(rtl ? 20 : 380, 300));
            await drag.moveBy(Offset(sign * 40, 0));
            await tester.pump();
            await drag.moveBy(Offset(sign * 100, 0));
            await tester.pump();
            expect(bounds(1).left * sign, inExclusiveRange(0, width / 2));
            expect(bounds(2).left - bounds(1).left, -sign * width);
            expect(fixture.navigation.state.page, 1);
            await drag.moveBy(Offset(sign * 180, 0));
            await fixture.settle(tester);
            expect(fixture.navigation.state.page, 2);
            expect(
              fixture.state.getImageIndexByOffset(const Offset(200, 300)),
              1,
            );
            await drag.moveBy(Offset(-sign * 215, 0));
            await fixture.settle(tester);
            expect(fixture.navigation.state.page, 1);
            await drag.up();
          } finally {
            await fixture.dispose(tester);
          }
        },
      );
    }
    testWidgets(
      '$mode fits a tall last page from history and exposes its bottom',
      (tester) async {
        final fixture = _Fixture(
          vertical: false,
          reverse: rtl,
          crossChapter: false,
          initialPage: 4,
          pages: 4,
        );
        try {
          await fixture.mount(tester);
          for (final page in [3, 1, 4, 2]) {
            fixture.frame(1, page, height: 80);
            await fixture.settle(tester);
            expect(fixture.navigation.state.page, 4);
          }
          final raw = find.descendant(
            of: fixture.image(1, 4),
            matching: find.byType(RawImage),
          );
          expect(tester.getRect(raw), const Rect.fromLTWH(0, 0, 400, 800));
          expect(fixture.state.scrollController.position.extentAfter, 0);
          await tester.dragFrom(const Offset(200, 500), const Offset(0, -320));
          await tester.pumpAndSettle();
          expect(tester.getRect(raw).bottom, 600);
          expect(fixture.navigation.state.page, 4);
          expect(
            fixture.state.getImageIndexByOffset(const Offset(200, 590)),
            3,
          );
          await tester.dragFrom(
            Offset(rtl ? 380 : 20, 300),
            Offset(rtl ? -300 : 300, 0),
          );
          await tester.pumpAndSettle();
          expect(fixture.navigation.state.page, 3);
        } finally {
          await fixture.dispose(tester);
        }
      },
    );
  }

  for (final mode in ['waterfall', 'LTR continuous', 'RTL continuous']) {
    final rtl = mode == 'RTL continuous';
    final vertical = mode == 'waterfall';
    for (final order in [
      [1, 2, 3, 4],
      [3, 4, 2, 1],
    ]) {
      testWidgets(
        'cold $mode resume aligns page three in a short book: $order',
        (tester) async {
          final fixture = _Fixture(
            initialPage: 3,
            pages: 4,
            vertical: vertical,
            reverse: rtl,
            crossChapter: vertical,
            screen: vertical ? const Size(800, 1280) : const Size(1280, 800),
          );
          try {
            await fixture.mount(tester);
            for (final page in order) {
              fixture.frame(
                1,
                page,
                width: vertical ? 48 : 68,
                height: vertical ? 68 : 48,
              );
              await fixture.settle(tester);
              expect(fixture.navigation.state.page, 3);
            }
            final bounds = tester.getRect(fixture.image(1, 3));
            final leading = vertical
                ? bounds.top
                : rtl
                ? fixture.screen.width - bounds.right
                : bounds.left;
            expect(leading, closeTo(0, 0.1));
          } finally {
            await fixture.dispose(tester);
          }
        },
      );
    }
  }

  testWidgets('a known short resume page followed by a late tall image', (
    tester,
  ) async {
    final fixture = _Fixture(
      initialPage: 3,
      pages: 4,
      screen: const Size(800, 1280),
    );
    try {
      fixture.frame(1, 3, width: 80, height: 20);
      await fixture.mount(tester);
      for (final page in [1, 2, 4]) {
        fixture.frame(1, page, width: 40, height: 100);
        await fixture.settle(tester);
      }
      expect(tester.getTopLeft(fixture.image(1, 3)).dy, closeTo(0, 0.1));
    } finally {
      await fixture.dispose(tester);
    }
  });

  // At 400 logical pixels wide, a 40x30 image keeps the loading tile's
  // exact height (300). No layout size notification is emitted in that case.
  for (final height in [20, 30]) {
    testWidgets('a short final image reaches the real end: height=$height', (
      tester,
    ) async {
      final fixture = _Fixture(initialPage: 4, pages: 4, crossChapter: false);
      try {
        await fixture.mount(tester);
        for (final page in [4, 3, 2, 1]) {
          fixture.frame(1, page, width: 40, height: height);
          await fixture.settle(tester);
        }
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(fixture.image(1, 4)).dy,
          closeTo(_Fixture.size.height, 0.1),
        );
        expect(
          fixture.state.scrollController.position.extentAfter,
          closeTo(0, 0.1),
        );
      } finally {
        await fixture.dispose(tester);
      }
    });
  }

  testWidgets('a failed resume image does not prevent a new page selection', (
    tester,
  ) async {
    final fixture = _Fixture(initialPage: 3, pages: 4);
    try {
      await fixture.mount(tester);
      final image =
          tester.widget<ComicImage>(fixture.image(1, 3)).image
              as ReaderDisplayImageProvider;
      fixture.streams[(1, 3)]!.failLoad();
      // A page jump can remount the failed tile after its stream was evicted.
      // Keep that new request under the same test's control.
      PaintingBinding.instance.imageCache.putIfAbsent(image.image, _Stream.new);
      await fixture.settle(tester);
      expect(find.textContaining('test image failure'), findsOneWidget);
      expect(fixture.navigation.toPage(1, animated: false), isTrue);
      for (final page in [1, 2, 4]) {
        fixture.frame(1, page);
        await fixture.settle(tester);
      }
      expect(fixture.navigation.state.page, 1);
      expect(
        tester
            .getRect(fixture.image(1, 1))
            .contains(_Fixture.size.center(Offset.zero)),
        isTrue,
      );
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets('initial loading keeps the page requested from history', (
    tester,
  ) async {
    final fixture = _Fixture(pages: 3, initialPage: 2);
    try {
      await fixture.mount(tester);
      for (final page in [1, 3, 2]) {
        fixture.frame(1, page);
        await tester.pump();
      }
      await fixture.settle(tester);
      expect(fixture.navigation.state.page, 2);
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'late previous chapter keeps the latest page and its partial offset',
    (tester) async {
      final fixture = _Fixture(chapter: 2);
      try {
        for (var ch = 1; ch <= 2; ch++) {
          for (var page = 1; page <= fixture.pages; page++) {
            fixture.frame(ch, page);
          }
        }
        await fixture.mount(tester);
        // Previous-chapter prefetch starts at page 1, then the user moves on.
        fixture.state.itemScrollController.jumpTo(index: 3, alignment: -0.35);
        await fixture.settle(tester);
        final before = tester.getRect(fixture.image(2, 3));
        final page = fixture.navigation.state.page;
        fixture.previous.complete(fixture.keys(1));
        await fixture.settle(tester);
        expect(
          tester.getRect(fixture.image(2, 3)).top,
          closeTo(before.top, 0.01),
        );
        expect(fixture.navigation.state.chapter, 2);
        expect(fixture.navigation.state.page, page);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  for (final mode in ['vertical', 'ltr', 'rtl']) {
    for (final grow in [false, true]) {
      testWidgets(
        'late image dimensions preserve the visible page in the first frame: $mode grow=$grow',
        (tester) async {
          final fixture = _Fixture(
            vertical: mode == 'vertical',
            reverse: mode == 'rtl',
          );
          try {
            for (var page = 2; page <= fixture.pages; page++) {
              fixture.frame(1, page);
            }
            await fixture.mount(tester);
            fixture.state.scrollController.jumpTo(450);
            await fixture.settle(tester);
            final before = tester.getRect(fixture.image(1, 2));
            fixture.frame(
              1,
              1,
              width: mode == 'vertical' ? 40 : (grow ? 40 : 10),
              height: mode == 'vertical' ? (grow ? 80 : 20) : 40,
            );
            await tester.pump();
            final after = tester.getRect(fixture.image(1, 2));
            expect(after.topLeft, before.topLeft);
            await fixture.settle(tester);
            expect(tester.getRect(fixture.image(1, 2)).topLeft, before.topLeft);
            expect(tester.takeException(), isNull);
          } finally {
            await fixture.dispose(tester);
          }
        },
      );
    }
  }

  for (final prepend in [false, true]) {
    testWidgets('late loading preserves the active drag: prepend=$prepend', (
      tester,
    ) async {
      final fixture = _Fixture(chapter: prepend ? 2 : 1);
      TestGesture? gesture;
      try {
        for (var chapter = 1; chapter <= fixture.chapter; chapter++) {
          for (var page = prepend ? 1 : 2; page <= fixture.pages; page++) {
            fixture.frame(chapter, page);
          }
        }
        await fixture.mount(tester);
        fixture.state.scrollController.jumpTo(450);
        await fixture.settle(tester);
        gesture = await tester.startGesture(const Offset(200, 350));
        await gesture.moveBy(const Offset(0, -40));
        await tester.pump();
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump();
        final before = tester.getRect(fixture.image(fixture.chapter, 2));
        if (prepend) {
          fixture.previous.complete(fixture.keys(1));
        } else {
          fixture.frame(1, 1, height: 20);
        }
        await tester.pump();
        expect(
          fixture.state.scrollController.position.isScrollingNotifier.value,
          isTrue,
        );
        expect(
          tester.getRect(fixture.image(fixture.chapter, 2)).topLeft,
          before.topLeft,
        );
        await gesture.moveBy(const Offset(0, -40));
        await tester.pump();
        expect(
          tester.getRect(fixture.image(fixture.chapter, 2)).top,
          closeTo(before.top - 40, 0.01),
        );
        await gesture.up();
        gesture = null;
        await fixture.settle(tester);
        expect(tester.takeException(), isNull);
      } finally {
        await gesture?.up();
        await fixture.dispose(tester);
      }
    });
  }
}
