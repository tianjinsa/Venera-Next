import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/src/core/photo_view_core.dart';
import 'package:venera_next/features/reader/auto_reading.dart';
import 'package:venera_next/features/reader/gallery_data.dart';
import 'package:venera_next/features/reader/gallery_view.dart';
import 'package:venera_next/features/reader/page_layout.dart';
import 'package:venera_next/features/reader/reader_controller.dart';
import 'package:venera_next/features/reader/reader_viewport.dart';
import 'package:venera_next/foundation/image_work.dart';

void main() {
  testWidgets('double tap and pan use the fitted page inside the strip', (
    tester,
  ) async {
    final fixture = _GalleryFixture();
    try {
      await fixture.mount(tester);
      final photo = fixture.photo;
      const center = Offset(187, 333);
      fixture.gallery.handleDoubleTap(center);
      await tester.pumpAndSettle();
      // 120 x 180 fitted into 375 x 667 leaves vertical margins.
      // Covering must zoom the image until those margins just disappear.
      final cover = 667 / (375 * 1.5);
      expect(photo.scale, closeTo(cover, .001));
      photo.position = const Offset(400, 400);
      await tester.pump();
      expect(photo.position.dx, closeTo((375 * cover - 375) / 2, .01));
      expect(photo.position.dy, closeTo(0, .01));
      photo.reset();
      await tester.pump();
      await fixture.rotate(tester, const Size(667, 375));
      expect(fixture.photo, same(photo));
      photo.scale = 1.75;
      photo.position = const Offset(500, 500);
      await tester.pump();
      // After rotation the image only extends beyond the vertical edge.
      expect(photo.position.dx, closeTo(0, .01));
      expect(photo.position.dy, closeTo(375 * .75 / 2, .01));
      fixture.navigation.toPage(2, animated: false);
      await fixture.pumpUntil(tester, () => fixture.gallery.autoReadingReady);
      expect(photo.scale, closeTo(1, .001));
      expect(photo.position, Offset.zero);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets('a single cover in a spread layout uses the image zoom bounds', (
    tester,
  ) async {
    final fixture = _GalleryFixture();
    try {
      await fixture.mount(tester, separateCover: true);
      final photo = fixture.photo;
      fixture.gallery.handleDoubleTap(const Offset(187, 333));
      await tester.pumpAndSettle();
      expect(photo.scale, closeTo(667 / (375 * 1.5), .001));
      fixture.navigation.toPage(2, animated: false);
      await fixture.pumpUntil(tester, () => fixture.gallery.autoReadingReady);
      expect(fixture.photo, same(photo));
      expect(photo.scale, closeTo(1, .001));
      photo.scale = 2;
      photo.position = const Offset(500, 500);
      await tester.pump();
      expect(photo.position, const Offset(187.5, 333.5));
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets('a fast first pan after zoom stays on the page', (tester) async {
    final fixture = _GalleryFixture();
    try {
      await fixture.mount(tester);
      final photo = fixture.photo;
      photo.scale = 2;
      await tester.pump();
      final pan = await tester.startGesture(const Offset(320, 333));
      await pan.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await pan.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(fixture.gallery.controller.page, 1);
      expect(photo.position.dx, lessThan(-10));
      await pan.up();
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final vertical in [false, true]) {
    for (final reverse in [false, true]) {
      testWidgets(
        'fast drags in an RTL interface respect vertical=$vertical reverse=$reverse and image edges',
        (tester) async {
          final fixture = _GalleryFixture();
          try {
            await fixture.mount(
              tester,
              vertical: vertical,
              reverse: reverse,
              direction: TextDirection.rtl,
            );
            final sign = reverse ? 1.0 : -1.0;
            Offset delta(double amount) =>
                vertical ? Offset(3, amount * sign) : Offset(amount * sign, 3);
            Future<void> swipe() async {
              final gesture = await tester.startGesture(
                const Offset(187, 333) - delta(125),
              );
              await gesture.moveBy(delta(50));
              await tester.pump(const Duration(milliseconds: 16));
              await gesture.moveBy(delta(vertical ? 380 : 215));
              await tester.pump(const Duration(milliseconds: 16));
              await gesture.up();
              await tester.pumpAndSettle();
            }

            await swipe();
            expect(fixture.navigation.state.page, 2);
            await fixture.pumpUntil(
              tester,
              () => fixture.gallery.autoReadingReady,
            );
            fixture.photo.scale = 2;
            fixture.photo.position = delta(1000);
            await tester.pump();
            await swipe();
            expect(fixture.navigation.state.page, 3);
            expect(fixture.photo.scale, closeTo(1, .001));
          } finally {
            await fixture.dispose(tester);
          }
        },
      );
    }
  }

  testWidgets('pinch and pan move the image without turning the strip', (
    tester,
  ) async {
    final fixture = _GalleryFixture();
    try {
      await fixture.mount(tester);
      final photo = fixture.photo;
      final first = await tester.startGesture(const Offset(130, 333));
      final second = await tester.startGesture(const Offset(245, 333));
      for (var i = 0; i < 10; i++) {
        await first.moveBy(const Offset(-6, 0));
        await second.moveBy(const Offset(6, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(photo.scale, greaterThan(1.3));
      expect(fixture.gallery.autoReadingReady, isFalse);
      final pan = await tester.startGesture(const Offset(230, 333));
      for (var i = 0; i < 6; i++) {
        await pan.moveBy(const Offset(-9, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(fixture.gallery.controller.page, 1);
      expect(photo.position.dx, lessThan(-10));
      await pan.up();
      await tester.pumpAndSettle();
      photo.reset();
      await tester.pumpAndSettle();
      expect(fixture.gallery.autoReadingReady, isTrue);
      expect(fixture.gallery.fingers, 0);
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final vertical in [false, true]) {
    for (final reverse in [false, true]) {
      for (final changeLayout in [false, true]) {
        testWidgets(
          'automatic gallery survives both rotations: vertical=$vertical reverse=$reverse layout=$changeLayout',
          (tester) async {
            final fixture = _GalleryFixture();
            try {
              await fixture.mount(tester, vertical: vertical, reverse: reverse);
              fixture.automatic.start();
              await fixture.rotate(
                tester,
                const Size(667, 375),
                imagesPerPage: changeLayout ? 2 : 1,
              );
              await fixture.pumpUntil(
                tester,
                () =>
                    fixture.navigation.state.page > 1 &&
                    fixture.automatic.status == AutoReadingStatus.running,
              );
              expect(fixture.automatic.status, AutoReadingStatus.running);
              final oldPage = fixture.navigation.state.page;
              await fixture.rotate(tester, const Size(375, 667));
              await fixture.pumpUntil(
                tester,
                () =>
                    fixture.navigation.state.page > oldPage &&
                    fixture.automatic.status == AutoReadingStatus.running,
              );
              expect(fixture.automatic.status, AutoReadingStatus.running);
              expect(tester.takeException(), isNull);
            } finally {
              await fixture.dispose(tester);
            }
          },
        );
      }
    }
  }

  testWidgets('rotation does not treat a user zoom as the new initial scale', (
    tester,
  ) async {
    final fixture = _GalleryFixture();
    try {
      await fixture.mount(tester);
      final photo = fixture.photo;
      final core = tester.state<PhotoViewCoreState>(
        find.byWidgetPredicate(
          (widget) =>
              widget is PhotoViewCore && identical(widget.controller, photo),
        ),
      );
      const focalPoint = Offset(187, 333);
      core.onScaleStart(ScaleStartDetails(focalPoint: focalPoint));
      core.onScaleUpdate(
        ScaleUpdateDetails(
          focalPoint: focalPoint,
          scale: 1.75,
          pointerCount: 2,
        ),
      );
      core.onScaleEnd(ScaleEndDetails());
      await tester.pumpAndSettle();
      fixture.automatic.start();
      await fixture.rotate(tester, const Size(667, 375), expectReady: false);
      final page = fixture.navigation.state.page;
      await fixture.pumpFrames(tester, 70);
      expect(fixture.navigation.state.page, page);
      expect(
        fixture.gallery.autoReadingImages.state,
        AutoReadingImageState.blocked,
      );
      photo.reset();
      await fixture.pumpUntil(
        tester,
        () => fixture.navigation.state.page > page,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });
}

class _GalleryFixture {
  final directory = Directory.systemTemp.createTempSync('gallery-rotation-');
  final work = ImageWork();
  final viewport = ReaderViewportBinding();
  final key = GlobalKey<GalleryModeState>();
  var size = const Size(375, 667);
  var interfaceDirection = TextDirection.ltr;
  late ReaderGalleryData data;
  late final navigation = ReaderController(
    pageCount: () => data.totalPages,
    chapterCount: () => 1,
    animationEnabled: () => true,
    viewport: () => viewport.current,
    onChanged: () {},
    onPageChanged: () {},
    onError: (error, stack) => fail('$error\n$stack'),
  );
  late final automatic = AutoReadingController(
    settings: () => const AutoReadingSettings(
      gallery: true,
      pageInterval: 1,
      pixelsPerSecond: 0,
      stepped: false,
      stepsPerSecond: 1,
      pixelsPerStep: 0,
    ),
    canAdvance: () => !navigation.state.isAnimating && gallery.autoReadingReady,
    advance: (_) => navigation.toPage(navigation.state.page + 1)
        ? AutoReadingStep.advanced
        : AutoReadingStep.finished,
  );

  GalleryModeState get gallery => key.currentState!;
  PhotoViewController get photo => gallery.photoViewController;

  Future<void> mount(
    WidgetTester tester, {
    bool vertical = false,
    bool reverse = false,
    bool separateCover = false,
    TextDirection direction = TextDirection.ltr,
  }) async {
    interfaceDirection = direction;
    final image = img.Image(width: 120, height: 180)
      ..clear(img.ColorRgb8(60, 90, 120));
    final file = File('${directory.path}/page.png')
      ..writeAsBytesSync(img.encodePng(image));
    navigation.replaceChapterImages(List.filled(12, 'file://${file.path}'));
    data = ReaderGalleryData(
      content: navigation.content,
      layout: ReaderPageLayout(
        imagesPerPage: separateCover ? 2 : 1,
        singleImageOnFirstPage: separateCover,
      ),
      vertical: vertical,
      reverse: reverse,
      commentsAtEnd: false,
      firstChapter: true,
      lastChapter: true,
      preloadCount: 0,
      doubleTapCollect: false,
      centerLongPressZoom: false,
      pageAnimation: true,
      sourceKey: null,
      comicId: 'rotation',
      chapterId: 'one',
    );
    await tester.binding.setSurfaceSize(size);
    await tester.pumpWidget(build());
    await pumpUntil(tester, () => gallery.autoReadingReady);
  }

  Widget build() => MaterialApp(
    builder: (_, child) =>
        Directionality(textDirection: interfaceDirection, child: child!),
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: ReaderGalleryView(
        key: key,
        data: data,
        imageWork: work,
        navigation: navigation,
        onViewportChanged: viewport.update,
        onReady: () {},
        onPageReported: (_, _) {},
        onChapterChanged: () {},
        onCollectImage: () {},
        readerSize: () => size,
        readImage: (_) async => null,
      ),
    ),
  );

  Future<void> rotate(
    WidgetTester tester,
    Size next, {
    int imagesPerPage = 1,
    bool expectReady = true,
  }) async {
    size = next;
    final previousImagesPerPage = data.layout.imagesPerPage;
    final layout = ReaderPageLayout(
      imagesPerPage: imagesPerPage,
      singleImageOnFirstPage: false,
    );
    navigation.resetAnimation();
    navigation.restorePage(
      data.layout.remapPage(
        navigation.state.page,
        layout,
        imageCount: data.images.length,
      ),
    );
    data = ReaderGalleryData(
      content: data.content,
      layout: layout,
      vertical: data.vertical,
      reverse: data.reverse,
      commentsAtEnd: false,
      firstChapter: true,
      lastChapter: true,
      preloadCount: 0,
      doubleTapCollect: false,
      centerLongPressZoom: false,
      pageAnimation: true,
      sourceKey: null,
      comicId: 'rotation',
      chapterId: 'one',
    );
    await tester.binding.setSurfaceSize(size);
    await tester.pumpWidget(build());
    if (previousImagesPerPage != imagesPerPage) {
      gallery.toPage(navigation.state.page);
    }
    await pumpFrames(tester, 15);
    if (expectReady) expect(gallery.autoReadingReady, isTrue);
  }

  Future<void> pumpFrames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => pumpEventQueue());
    }
  }

  Future<void> pumpUntil(WidgetTester tester, bool Function() condition) async {
    for (var i = 0; i < 150 && !condition(); i++) {
      await pumpFrames(tester, 1);
    }
    expect(condition(), isTrue);
  }

  Future<void> dispose(WidgetTester tester) async {
    automatic.dispose();
    await tester.pumpWidget(const SizedBox());
    var settled = false;
    final closing = work.dispose();
    unawaited(closing.then<void>((_) => settled = true));
    await pumpUntil(tester, () => settled);
    await closing;
    navigation.dispose();
    await tester.binding.setSurfaceSize(null);
    await tester.runAsync(() => directory.delete(recursive: true));
  }
}
