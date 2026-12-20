import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/features/history/history_scope.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_qjs/flutter_qjs.dart' show JSError;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:photo_view/photo_view.dart';
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:prism_ui/switch.dart' as prism;
import 'package:prism_ui/theme_data.dart' as prism;
import 'package:venera_next/features/settings/settings_page.dart';
import 'package:prism_ui/slider.dart' as prism;
import 'package:venera_next/features/settings/reader_appearance.dart';
import 'package:venera_next/features/reader/reader_appearance.dart'
    show ReaderColorEffects, ReaderColorAdjustment;
import 'package:venera_next/components/message.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/components/window_frame.dart';
import 'package:venera_next/components/window_selection_task.dart';
import 'package:venera_next/app_runtime/application_host.dart';
import 'package:venera_next/app_runtime/core_bootstrap.dart';
import 'package:venera_next/features/comic_source/source_update_service.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart'
    show
        ComicSource,
        ComicSourceManager,
        configureComicSourceRegistry,
        ChapterCommentsLoader,
        SendChapterCommentFunc,
        LikeCommentFunc,
        LoadComicPagesFunc,
        VoteCommentFunc;
import 'package:venera_next/features/reader/chapter_comments.dart';
import 'package:venera_next/features/reader/chrome_action.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/foundation/selection_operation.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/foundation/image_provider/reader_image.dart';
import 'package:venera_next/foundation/persistence_failure.dart';
import 'package:venera_next/features/comic_source/models.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/features/favorites/favorites_manager.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/local_comics/local_comics.dart';
import 'package:venera_next/features/reader/auto_reading.dart';
import 'package:venera_next/features/reader/comic_image.dart';
import 'package:venera_next/features/reader/continuous_view.dart';
import 'package:venera_next/features/reader/display_image_provider.dart';
import 'package:venera_next/features/reader/platform_effects.dart';
import 'package:venera_next/features/reader/image_export.dart';
import 'package:venera_next/features/reader/image_favorite_controller.dart';
import 'package:venera_next/features/reader/image_position.dart';
import 'package:venera_next/features/reader/image_read.dart';
import 'package:venera_next/features/reader/image_downloads.dart';
import 'package:venera_next/features/reader/image_cache_policy.dart';
import 'package:venera_next/features/reader/gallery_view.dart';
import 'package:venera_next/features/reader/layout_detection.dart';
import 'package:venera_next/features/reader/reader_page.dart';
import 'package:venera_next/foundation/reader_settings.dart' as resolved;
import 'package:venera_next/features/reader/reader_session.dart';
import 'package:venera_next/features/reader/reader_session_scope.dart';
import 'package:venera_next/features/reader/exit_guard.dart';
import 'package:venera_next/features/reader/history_writer.dart';
import 'package:venera_next/features/reader/volume_controller.dart';
import 'package:venera_next/features/reader/window_controller.dart';
import 'package:venera_next/features/reader/top_bar.dart';
import 'package:venera_next/features/reader/scaffold.dart';
import 'package:venera_next/features/reader/progress_bar.dart';
import 'package:venera_next/features/reader/images_host.dart';
import 'package:venera_next/features/reader/chapters.dart';
import 'package:venera_next/features/reader/brightness.dart';
import 'package:venera_next/features/settings/reader_brightness.dart';
import 'package:venera_next/features/reader/settings_panel.dart';
import 'package:venera_next/routing/settings.dart' show ReaderSettings;
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/app_page_route.dart';
import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/comic_layout.dart';
import 'package:venera_next/foundation/reader_border_crop.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/network/images.dart';
import 'package:venera_next/network/request_scope.dart';
import 'package:window_manager/window_manager.dart';

import '../../support/data_sync_fixture.dart';

void main() {
  final binding = _ReaderExitBinding();
  setUpAll(() async {
    final fontPath = Platform.environment['WINDOW_OWNER_QA_FONT'];
    if (fontPath != null) {
      final font = FontLoader('WindowOwnerQA')
        ..addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
      await font.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          File(
            'build/windows/x64/runner/Release/data/flutter_assets/fonts/MaterialIcons-Regular.otf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      await icons.load();
    }
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (_) async => false,
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
  });

  testWidgets(
    'slow chapter, pending image and consecutive chapters use distinct reader stages',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester, imageCount: 1);
      final native = _NativeFrameGate();
      final pending = [for (var i = 0; i < 3; i++) Completer<void>()];
      final requests = <String?>[];
      final image = '${fixture.directory.path}/comics/book/one/1.png';
      final source = _ReaderPagesSource((_, chapter) async {
        requests.add(chapter);
        await pending[requests.length - 1].future;
        return Res(['file://$image']);
      });
      const type = _OtherComicType();
      final manager = ComicSourceManager();
      configureComicSourceRegistry(
        all: manager.all,
        find: (key) => key == type.sourceKey ? source : manager.find(key),
        fromIntKey: (key) =>
            key == type.value ? source : manager.fromIntKey(key),
        isEmpty: () => false,
      );
      try {
        appdata.settings['readerMode'] = ReaderMode.galleryLeftToRight.key;
        appdata.settings['preloadImageCount'] = 0;
        appdata.settings['readerBrightnessEnabled'] = true;
        appdata.settings['readerBrightness'] = 50;
        appdata.settings['readerNightMode'] = 'warm';
        appdata.settings['readerNightModeIntensity'] = 0.5;
        binding.nativeGate = native;
        await fixture.mount(
          tester,
          pushed: false,
          mobile: true,
          withWindow: false,
          glass: 'off',
          comicType: type,
          expectContent: false,
          chapters: const ComicChapters({
            'one': 'First',
            'two': 'Second',
            'three': 'Third',
          }),
        );
        final reader = fixture.readerKey.currentState!;
        final shell = reader.scaffoldKey.currentState!;
        final big = find.byKey(const ValueKey('reader-load-progress'));
        final small = find.byKey(const ValueKey('reader-image-progress'));
        final top = find.byType(ReaderTopBar);
        final gallery = find.byType(ReaderGalleryView);
        final extraBack = find.descendant(
          of: gallery,
          matching: find.byIcon(Icons.arrow_back),
        );
        // Sample the exposed margin beside the portrait image, including
        // both the night filter and the custom brightness overlay.
        Future<int> marginColor() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byType(RepaintBoundary).first,
          );
          final rgba = await tester.runAsync(() async {
            final image = await boundary.toImage();
            try {
              final pixels = await image.toByteData();
              return pixels!.getUint32(
                4 * ((image.height ~/ 2) * image.width + 12),
              );
            } finally {
              image.dispose();
            }
          });
          return rgba!;
        }

        void preparing() {
          expect(
            find.byKey(const ValueKey('reader-preparation-back')).hitTestable(),
            findsOneWidget,
          );
          expect(
            tester
                .widget<ReaderBrightnessOverlay>(
                  find.byType(ReaderBrightnessOverlay),
                )
                .brightness,
            50,
          );
          expect(top, findsNothing);
          expect(find.byType(ReaderBottomBar), findsNothing);
          expect(find.byType(LinearProgressIndicator), findsNothing);
          expect(small, findsNothing);
          expect(big, findsOneWidget);
          expect(tester.getSize(big).width, greaterThan(20));
          expect(
            tester.getCenter(big),
            tester.getCenter(find.byType(ReaderScaffold)),
          );
          final material = tester.widget<Material>(
            find.ancestor(of: big, matching: find.byType(Material)).first,
          );
          expect(
            material.color,
            Theme.of(tester.element(big)).colorScheme.surface,
          );
        }

        for (var i = 0; i < pending.length; i++) {
          if (i > 0) {
            expect(reader.toChapter(i + 1), isTrue);
            await tester.pump();
            preparing();
          }
          await _pumpUntil(tester, () => requests.length == i + 1);
          await tester.pump(const Duration(milliseconds: 400));
          preparing();
          expect(reader.toChapter(i + 1), isFalse);
          final background = i == 0 ? await marginColor() : null;
          pending[i].complete();
          await _pumpUntil(tester, () => top.evaluate().isNotEmpty);
          expect(big, findsNothing);
          expect(reader.scaffoldKey.currentState, same(shell));
          if (i == 0) {
            await _pumpUntil(tester, () => native.pendingFrames > 0);
            await tester.pump(const Duration(milliseconds: 150));
            expect(tester.getSize(small), const Size.square(20));
            expect(find.byType(LinearProgressIndicator), findsNothing);
            expect(extraBack, findsNothing);
            expect(await marginColor(), background);
            native.release();
            await _pumpUntil(tester, () => small.evaluate().isEmpty);
            expect(_paintedImages(gallery), findsWidgets);
            expect(extraBack, findsNothing);
            expect(await marginColor(), background);
          }
          if (!shell.isOpen) shell.openOrClose();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          final headings = tester.widgetList<Text>(
            find.descendant(of: top, matching: find.byType(Text)),
          );
          expect(headings.first.data, ['First', 'Second', 'Third'][i]);
          expect(
            headings.first.style!.fontSize,
            greaterThan(headings.elementAt(1).style!.fontSize!),
          );
          expect(tester.getRect(top).top, 0);
        }
        expect(requests, ['one', 'two', 'three']);
        expect(tester.takeException(), isNull);
      } finally {
        binding.nativeGate = null;
        native.release();
        for (final request in pending) {
          if (!request.isCompleted) request.complete();
        }
        await fixture.dispose(tester);
        configureComicSourceRegistry(
          all: manager.all,
          find: manager.find,
          fromIntKey: manager.fromIntKey,
          isEmpty: () => manager.isEmpty,
        );
      }
    },
  );

  for (final waterfall in [false, true]) {
    for (final windowClose in [false, true]) {
      testWidgets(
        '${waterfall ? 'waterfall' : 'gallery'} ${windowClose ? 'window close' : 'reader back'} survives a cancelled QuickJS source HTTP failure and preserves progress',
        (tester) async {
          final fixture = await _ReaderFixture.create(tester);
          final manager = ComicSourceManager();
          final response = Completer<Res<List<String>>>();
          final started = Completer<RequestScope>();
          var chapterCalls = 0;
          final image = 'file://${LocalManager().path}/book/one/1.png';
          final source = _ReaderPagesSource((_, episode) {
            if (episode == 'two') {
              chapterCalls++;
              if (!started.isCompleted) started.complete(RequestScope.current!);
              return response.future;
            }
            return Future.value(Res(List.filled(3, image)));
          });
          configureComicSourceRegistry(
            all: manager.all,
            find: (key) => key == 'replacement' ? source : manager.find(key),
            fromIntKey: (key) => key == 42 ? source : manager.fromIntKey(key),
            isEmpty: () => false,
          );
          try {
            appdata.settings['readerMode'] = waterfall
                ? ReaderMode.waterfallTopToBottom.key
                : ReaderMode.galleryLeftToRight.key;
            appdata.settings['preloadImageCount'] = 0;
            await fixture.mount(
              tester,
              pushed: !windowClose,
              comicType: const _OtherComicType(),
              chapters: const ComicChapters({'one': 'One', 'two': 'Two'}),
            );
            final reader = fixture.readerKey.currentState!;
            reader.toPage(2, animated: false);
            await tester.pump();
            expect(reader.controller.toChapter(2), isTrue);
            await _pumpUntil(tester, () => started.isCompleted);
            // Gallery records the requested chapter at navigation time.
            // Waterfall keeps the current segment until the next one loads.
            final before = reader.history!.copy();
            expect((before.ep, before.page), waterfall ? (1, 2) : (2, 1));
            final scope = await started.future;
            if (windowClose) {
              fixture.closeWindow(tester);
            } else {
              // Next pops immediately and retains the read in BackgroundSave.
              await reader.requestExit();
            }
            await _pumpUntil(tester, () => scope.isCancelled);
            await tester.pump(const Duration(milliseconds: 400));
            if (windowClose) {
              expect(fixture.readerKey.currentState, same(reader));
            } else {
              expect(find.byIcon(Icons.save_outlined), findsOneWidget);
              expect(find.text('Library home'), findsOneWidget);
            }
            expect(fixture.exits, 0);
            response.complete(
              Res.fromException(
                JSError(
                  'Error: Source reading page failed (HTTP 400)',
                  'at load (chapter-source.js:581:101)',
                ),
                StackTrace.fromString('original source rejection stack'),
              ),
            );
            await _pumpUntil(
              tester,
              () => windowClose
                  ? fixture.exits == 1
                  : find.byIcon(Icons.save_outlined).evaluate().isEmpty,
            );
            expect(chapterCalls, 1);
            expect(find.byIcon(Icons.error_outline), findsNothing);
            if (windowClose) {
              // The real window has exited. This fixture leaves the root
              // mounted, including its interrupted loading animation.
              await tester.pump();
            } else {
              await tester.pumpAndSettle();
            }
            expect(fixture.history.progress, isNotEmpty);
            final saved = fixture.history.progress.last;
            expect((saved.ep, saved.page), (before.ep, before.page));
            expect(
              find.text('Unable to close. Please try again.'),
              findsNothing,
            );
            if (!windowClose) {
              expect(fixture.readerKey.currentState, isNull);
              fixture.closeWindow(tester);
              await _pumpUntil(tester, () => fixture.exits == 1);
            }
            expect(fixture.exits, 1);
            expect(tester.takeException(), isNull);
          } finally {
            if (!response.isCompleted) response.complete(Res([image]));
            await fixture.dispose(tester);
            configureComicSourceRegistry(
              all: manager.all,
              find: manager.find,
              fromIntKey: manager.fromIntKey,
              isEmpty: () => manager.isEmpty,
            );
          }
        },
      );
    }
  }

  testWidgets('pending chapter can exit from the loading surface', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester, imageCount: 1);
    final started = Completer<RequestScope>();
    var cancellations = 0;
    final source = _ReaderPagesSource((_, _) async {
      final request = RequestScope.current!;
      started.complete(request);
      await request.whenCancelled;
      cancellations++;
      return const Res(<String>[]);
    });
    const type = _OtherComicType();
    final manager = ComicSourceManager();
    configureComicSourceRegistry(
      all: manager.all,
      find: (key) => key == type.sourceKey ? source : manager.find(key),
      fromIntKey: (key) => key == type.value ? source : manager.fromIntKey(key),
      isEmpty: () => false,
    );
    try {
      await fixture.mount(
        tester,
        pushed: true,
        withWindow: false,
        comicType: type,
        expectContent: false,
      );
      await _pumpUntil(tester, () => started.isCompleted);
      await tester.pump(const Duration(milliseconds: 350));
      final back = find.byKey(const ValueKey('reader-preparation-back'));
      expect(back.hitTestable(), findsOneWidget);
      expect(find.byType(ReaderTopBar), findsNothing);
      expect(find.byType(ReaderBottomBar), findsNothing);
      expect(
        find.descendant(
          of: find.byType(ReaderScaffold),
          matching: find.byKey(const ValueKey('reader-load-progress')),
        ),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.tap(back);
      await _pumpUntil(tester, () => fixture.readerKey.currentState == null);
      await _pumpUntil(tester, () => fixture.notifications == 1);
      expect(cancellations, 1);
      expect(find.text('Library home'), findsOneWidget);
    } finally {
      if (started.isCompleted) (await started.future).cancel();
      await fixture.dispose(tester);
      configureComicSourceRegistry(
        all: manager.all,
        find: manager.find,
        fromIntKey: manager.fromIntKey,
        isEmpty: () => manager.isEmpty,
      );
    }
  });

  for (final entry in ['local', 'history']) {
    testWidgets(
      'home $entry cover opens the reader directly and returns home',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final comic = LocalManager().find('book', ComicType.local)!;
        configureComicWidgets(
          tileImageProviderResolver: (_) => LocalComicImageProvider(comic),
        );
        try {
          if (entry == 'history') {
            fixture.history.recent = History.fromModel(
              model: comic,
              ep: 1,
              page: 2,
            );
          }
          await tester.pumpWidget(
            _libraryView(
              ReaderSessionScope(
                onClosed: () => fixture.notifications++,
                child: MaterialApp(
                  navigatorKey: appNavigation.rootNavigatorKey,
                  builder: (_, child) =>
                      ReaderPlatformEffectsScope(child: OverlayWidget(child!)),
                  home: Scaffold(
                    body: CustomScrollView(
                      slivers: [
                        if (entry == 'history')
                          HistorySummary(
                            manager: fixture.history,
                            favoriteChanges: null,
                          )
                        else
                          const LocalComicsSummary(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(
            tester.widget<SimpleComicTile>(find.byType(SimpleComicTile)).heroID,
            isNull,
          );
          await tester.tap(find.byType(SimpleComicTile));
          await _pumpUntil(tester, () {
            final readers = find.byType(Reader).evaluate();
            return readers.isNotEmpty &&
                !tester.state<ReaderState>(find.byType(Reader)).isLoading;
          });
          final reader = tester.state<ReaderState>(find.byType(Reader));
          expect(reader.page, entry == 'history' ? 2 : 1);
          final exit = reader.requestExit();
          await _pumpUntil(
            tester,
            () => !appNavigation.rootNavigatorKey.currentState!.canPop(),
          );
          await exit;
          await _pumpUntil(
            tester,
            () => find.byType(Reader).evaluate().isEmpty,
          );
          expect(find.byType(SimpleComicTile), findsOneWidget);
          expect(fixture.notifications, 1);
          expect(tester.takeException(), isNull);
        } finally {
          configureComicWidgets();
          await fixture.dispose(tester);
        }
      },
    );
  }

  for (final exit in [false, true]) {
    testWidgets('failed single image supports ${exit ? 'back' : 'retry'}', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester, imageCount: 1);
      // A decode failure evicts the corrupt entry. Keep its cache queue in
      // this test's zone so another test never waits on a retired clock.
      final previous = CacheManager.instance;
      final cache = CacheManager.open(
        dataPath: fixture.directory.path,
        cacheRoot: fixture.directory.path,
      );
      CacheManager.instance = cache;
      try {
        final file = File('${fixture.directory.path}/comics/book/one/1.png');
        final png = file.readAsBytesSync();
        file.writeAsBytesSync([1, 2, 3]);
        appdata.settings['preloadImageCount'] = 0;
        await fixture.mount(
          tester,
          pushed: true,
          waitForImage: false,
          withWindow: false,
          brightness: Brightness.dark,
        );
        final gallery = find.byType(ReaderGalleryView);
        final retry = find.descendant(
          of: gallery,
          matching: find.text('Retry'),
        );
        final back = find.descendant(
          of: gallery,
          matching: find.byIcon(Icons.arrow_back),
        );
        await _pumpUntil(tester, () => retry.evaluate().isNotEmpty);
        expect(back.hitTestable(), findsOneWidget);
        expect(
          find.byKey(const ValueKey('reader-image-progress')),
          findsNothing,
        );
        if (exit) {
          await tester.tap(back);
          await _pumpUntil(
            tester,
            () => fixture.readerKey.currentState == null,
          );
          expect(find.text('Library home'), findsOneWidget);
          return;
        }
        file.writeAsBytesSync(png);
        await tester.tap(retry);
        await _pumpUntil(
          tester,
          () => _paintedImages(gallery).evaluate().isNotEmpty,
        );
        expect(back, findsNothing);
        expect(retry, findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await cache.dispose();
        CacheManager.instance = previous;
        await fixture.dispose(tester);
      }
    });
  }

  for (final mode in [
    ReaderMode.galleryLeftToRight,
    ReaderMode.waterfallTopToBottom,
  ]) {
    testWidgets('empty chapter hides progress and can retry in ${mode.key}', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester, imageCount: 1);
      var requests = 0;
      final image = '${fixture.directory.path}/comics/book/one/1.png';
      final source = _ReaderPagesSource((_, _) async {
        requests++;
        return Res(requests == 1 ? <String>[] : ['file://$image']);
      });
      const type = _OtherComicType();
      final manager = ComicSourceManager();
      configureComicSourceRegistry(
        all: manager.all,
        find: (key) => key == type.sourceKey ? source : manager.find(key),
        fromIntKey: (key) =>
            key == type.value ? source : manager.fromIntKey(key),
        isEmpty: () => false,
      );
      try {
        appdata.settings['readerMode'] = mode.key;
        appdata.settings['showPageNumberInReader'] = true;
        await fixture.mount(
          tester,
          pushed: false,
          comicType: type,
          expectContent: false,
        );
        final error = find.text('This chapter has no images');
        await _pumpUntil(tester, () => error.evaluate().isNotEmpty);
        final shell = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        expect(
          find.byKey(const ValueKey('reader-preparation-back')).hitTestable(),
          findsOneWidget,
        );
        expect(find.byType(ReaderBottomBar), findsNothing);
        expect(find.byType(ReaderTopBar), findsNothing);
        expect(shell.widget.progress.maxPage, 0);
        expect(find.byType(ReaderProgressSlider), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Retry'));
        final slider = find.byType(ReaderProgressSlider);
        await _pumpUntil(tester, () => slider.evaluate().isNotEmpty);
        expect(requests, 2);
        expect(
          tester.state<ReaderScaffoldState>(find.byType(ReaderScaffold)),
          same(shell),
        );
        expect(
          find.byKey(const ValueKey('reader-preparation-back')),
          findsNothing,
        );
        expect(tester.widget<ReaderProgressSlider>(slider).maxPage, 1);
        expect(error, findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
        configureComicSourceRegistry(
          all: manager.all,
          find: manager.find,
          fromIntKey: manager.fromIntKey,
          isEmpty: () => manager.isEmpty,
        );
      }
    });
  }

  testWidgets(
    'phone gallery keeps its toolbar and live progress through rapid swipes',
    (tester) async {
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(780, 1600);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(tester, imageCount: 12);
      try {
        appdata.settings['showPageNumberInReader'] = true;
        appdata.settings['enablePageAnimation'] = true;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          mobile: true,
        );
        final reader = fixture.readerKey.currentState!;
        final gallery = reader.imageViewController! as GalleryModeState;
        final shell = reader.scaffoldKey.currentState!;
        shell.openOrClose();
        await tester.pumpAndSettle();
        final gear = tester.element(find.byIcon(Icons.settings));
        final slider = find.descendant(
          of: find.byType(ReaderBottomBar),
          matching: find.byType(Slider),
        );
        final track = tester.renderObject(find.byType(ReaderProgressSlider));
        final bars = tester
            .widgetList<FadeTransition>(
              find.ancestor(
                of: find.byType(ReaderBottomBar),
                matching: find.byType(FadeTransition),
              ),
            )
            .map((bar) => bar.opacity)
            .toList();
        expect(bars, isNotEmpty);
        var trackPaints = 0, actions = 0, photos = 0;
        debugProfilePaintsEnabled = true;
        debugOnProfilePaint = (object) {
          if (object == track) trackPaints++;
        };
        debugOnRebuildDirtyWidget = (element, _) {
          if (element.widget is ReaderChromeAction) actions++;
          if (element.widget is PhotoView) photos++;
        };
        var page = reader.page, changes = 0;
        Future<void> step() async {
          await tester.pump(const Duration(microseconds: 8333));
          expect(shell.isOpen, isTrue);
          expect(bars.map((animation) => animation.value), everyElement(1.0));
          if (reader.page == page) return;
          page = reader.page;
          changes++;
          expect(tester.widget<Slider>(slider).value, page.toDouble());
          expect(
            tester.widget<ReaderPageInfo>(find.byType(ReaderPageInfo)).page,
            page,
          );
        }

        // Interrupt each snap with the next drag, including a pointer down
        // and a move before the same frame. Only the final turn settles.
        for (var turn = 0; turn < 10; turn++) {
          final pointer = await tester.startGesture(const Offset(360, 400));
          for (var i = 0; i < 10; i++) {
            await pointer.moveBy(const Offset(-34, 0));
            await step();
          }
          await pointer.up();
          for (var i = 0; i < 10; i++) {
            await step();
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)),
          );
        }
        for (var i = 0; i < 100; i++) {
          await step();
        }
        expect(changes, greaterThanOrEqualTo(7));
        expect(gallery.controller.page, closeTo(page, .001));
        expect(gallery.controller.position.isScrollingNotifier.value, isFalse);
        expect(tester.element(find.byIcon(Icons.settings)), same(gear));
        expect(trackPaints, changes);
        expect(
          actions,
          0,
          reason: 'Unchanged local favorites should not flash loading icons',
        );
        expect(photos, 0, reason: 'The strip keeps a single zoom surface');
        // Allow actual file reads to finish outside the fake frame clock.
        await _pumpUntil(tester, () => gallery.autoReadingReady);
        shell.openOrClose();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(shell.isOpen, isFalse);
        expect(bars.first.value, 0);
      } finally {
        debugOnRebuildDirtyWidget = null;
        debugOnProfilePaint = null;
        debugProfilePaintsEnabled = false;
        await fixture.dispose(tester);
      }
    },
    semanticsEnabled: false,
  );

  group('vertical screen turns', () {
    Future<_ReaderFixture> openStrip(
      WidgetTester tester,
      ReaderMode mode, {
      bool singleImage = false,
      bool waitForImage = true,
      bool reverseTap = false,
      bool reducedMotion = false,
      ReaderVolumeConnection Function(void Function(Object?))? volumeConnect,
    }) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 720);
      addTearDown(tester.view.reset);
      final heights = singleImage ? [540] : [540, 480, 90, 610];
      final fixture = await _ReaderFixture.create(
        tester,
        imageCount: heights.length,
      );
      final pages = Directory('${LocalManager().path}/book/one');
      for (final (index, height) in heights.indexed) {
        File('${pages.path}/${index + 1}.png').writeAsBytesSync(
          img.encodePng(img.Image(width: 100, height: height)),
        );
      }
      appdata.settings
        ..['readerMode'] = mode.key
        ..['enableDoubleTapToZoom'] = false
        ..['enableTapToTurnPages'] = true
        ..['reverseTapToTurnPages'] = reverseTap
        ..['enablePageAnimation'] = true;
      await fixture.mount(
        tester,
        pushed: true,
        waitForImage: waitForImage,
        withWindow: false,
        volumeConnect: volumeConnect,
        reducedMotion: reducedMotion,
      );
      return fixture;
    }

    for (final mode in [
      ReaderMode.continuousTopToBottom,
      ReaderMode.waterfallTopToBottom,
    ]) {
      testWidgets('taps, volume, slider and final pixels in ${mode.key}', (
        tester,
      ) async {
        late _VolumeLease keys;
        final fixture = await openStrip(
          tester,
          mode,
          reverseTap: mode.isWaterfall,
          volumeConnect: (send) => keys = _VolumeLease(send),
        );
        try {
          final reader = fixture.readerKey.currentState!;
          final strip = reader.imageViewController! as ContinuousModeState;
          final position = strip.scrollController.position;
          final start = position.pixels;
          final step = position.viewportDimension * .85;
          final rect = tester.getRect(find.byType(ReaderImagesHost));
          final top = rect.topCenter + const Offset(0, 80);
          final bottom = rect.bottomCenter - const Offset(0, 80);
          await tester.tapAt(mode.isWaterfall ? top : bottom);
          await tester.pump();
          expect(position.pixels, closeTo(start + step, .5));
          expect(reader.page, 1);
          await tester.tapAt(mode.isWaterfall ? bottom : top);
          await tester.pump();
          expect(position.pixels, closeTo(start, .5));
          keys.send(2);
          await tester.pump();
          expect(position.pixels, closeTo(start + step, .5));
          keys.send(1);
          await tester.pump();
          expect(position.pixels, closeTo(start, .5));

          // Cross an actual image boundary without ever jumping to an index.
          for (var turn = 0; turn < 4; turn++) {
            final previous = position.pixels;
            keys.send(2);
            keys.send(2);
            await tester.pump();
            await _pumpUntil(tester, () => strip.autoReadingReady);
            expect(position.pixels - previous, closeTo(step, .5));
          }
          expect(reader.page, 2);
          expect(reader.createProgressRequest().selectPage(4), isTrue);
          await tester.pump();
          await _pumpUntil(
            tester,
            () => strip.autoReadingReady && reader.page == 4,
          );
          final last = strip.scrollController.position;
          expect(last.extentAfter, greaterThan(step * 2));
          var moves = 0;
          while (last.extentAfter > .5 && moves < 8) {
            final before = last.pixels;
            final remaining = last.extentAfter;
            keys.send(2);
            await tester.pump();
            expect(last.pixels - before, closeTo(remaining.clamp(0, step), .5));
            expect(reader.page, 4);
            moves++;
          }
          expect(last.extentAfter, closeTo(0, .5));
          expect(reader.toNextPage(), isFalse);
          expect(reader.toPrevPage(), isTrue);
          await tester.pump();
          expect(last.extentAfter, closeTo(step, .5));
          expect(reader.history!.page, 4);
        } finally {
          await fixture.dispose(tester);
        }
      });

      testWidgets('animated repeats share one visible step in ${mode.key}', (
        tester,
      ) async {
        final fixture = await openStrip(tester, mode);
        try {
          final reader = fixture.readerKey.currentState!;
          final strip = reader.imageViewController! as ContinuousModeState;
          final scroll = strip.scrollController;
          final before = scroll.offset;
          final step = scroll.position.viewportDimension * .85;
          expect(reader.toNextPage(), isTrue);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          expect(scroll.offset - before, inExclusiveRange(0, step));
          for (var i = 0; i < 5; i++) {
            expect(reader.toNextPage(), isTrue);
          }
          await tester.pump(const Duration(milliseconds: 500));
          expect(scroll.offset - before, closeTo(step, .5));
          expect(reader.page, 1);
          expect(reader.toNextPage(), isTrue);
          await tester.pump();
          expect(reader.createProgressRequest().selectPage(2), isTrue);
          await tester.pump();
          await _pumpUntil(
            tester,
            () => strip.autoReadingReady && reader.page == 2,
          );
          await tester.pump(const Duration(milliseconds: 500));
          expect(reader.page, 2);
        } finally {
          await fixture.dispose(tester);
        }
      });
    }

    testWidgets('a loading final image cannot trigger a chapter change', (
      tester,
    ) async {
      final native = _NativeFrameGate();
      binding.nativeGate = native;
      addTearDown(() {
        binding.nativeGate = null;
        native.release();
      });
      final fixture = await openStrip(
        tester,
        ReaderMode.continuousTopToBottom,
        singleImage: true,
        waitForImage: false,
        reducedMotion: true,
      );
      try {
        final reader = fixture.readerKey.currentState!;
        final strip = reader.imageViewController! as ContinuousModeState;
        await _pumpUntil(tester, () => native.pendingFrames > 0);
        final position = strip.scrollController.position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        expect(position.extentAfter, closeTo(0, .5));
        expect(reader.toNextPage(), isTrue);
        native.release();
        await _pumpUntil(tester, () => strip.autoReadingReady);
        expect(position.extentAfter, greaterThan(position.viewportDimension));
        final before = position.pixels;
        expect(reader.toNextPage(), isTrue);
        await tester.pump();
        expect(
          position.pixels - before,
          closeTo(position.viewportDimension * .85, .5),
        );
      } finally {
        binding.nativeGate = null;
        native.release();
        await fixture.dispose(tester);
      }
    });

    testWidgets('one long image, zoom, reduced motion and both clipped ends', (
      tester,
    ) async {
      final fixture = await openStrip(
        tester,
        ReaderMode.continuousTopToBottom,
        singleImage: true,
        reducedMotion: true,
      );
      try {
        final reader = fixture.readerKey.currentState!;
        final strip = reader.imageViewController! as ContinuousModeState;
        final zoom = strip.photoViewController;
        zoom.updateMultiple(scale: 2, position: Offset.zero);
        await tester.pump();
        final position = strip.scrollController.position;
        final height = position.viewportDimension;
        final before = position.pixels;
        final image = find.byType(ComicImage);
        final top = tester.getTopLeft(image).dy;
        reader.toNextPage();
        expect(position.pixels - before, closeTo(height * .85 / 2, .5));
        await tester.pump();
        expect(top - tester.getTopLeft(image).dy, closeTo(height * .85, .5));
        reader.toPrevPage();
        await tester.pump();
        expect(position.pixels, closeTo(before, .5));
        expect(reader.toPrevPage(), isTrue);
        await tester.pump();
        expect(zoom.position.dy, closeTo(height / 2, .5));
        expect(reader.toPrevPage(), isFalse);
        position.jumpTo(position.maxScrollExtent);
        zoom.updateMultiple(position: Offset.zero);
        await tester.pump();
        expect(reader.toNextPage(), isTrue);
        await tester.pump();
        expect(zoom.position.dy, closeTo(-height / 2, .5));
        expect(reader.toNextPage(), isFalse);
        expect(zoom.scale, 2);
      } finally {
        await fixture.dispose(tester);
      }
    });
  });

  for (final mode in [
    ReaderMode.continuousTopToBottom,
    ReaderMode.waterfallTopToBottom,
  ]) {
    testWidgets('phone strip keeps live controls in ${mode.key}', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 720);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(tester, imageCount: 12);
      late _VolumeLease keys;
      try {
        appdata.settings
          ..['readerMode'] = mode.key
          ..['showPageNumberInReader'] = true;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          mobile: true,
          glass: 'standard',
          volumeConnect: (send) => keys = _VolumeLease(send),
        );
        final reader = fixture.readerKey.currentState!;
        final strip = reader.imageViewController! as ContinuousModeState;
        final shell = reader.scaffoldKey.currentState!;
        final slider = find.descendant(
          of: find.byType(ReaderBottomBar),
          matching: find.byType(Slider),
        );
        final builds = <String, int>{};
        void count(String name) =>
            builds.update(name, (n) => n + 1, ifAbsent: () => 1);
        debugOnRebuildDirtyWidget = (element, _) {
          final widget = element.widget;
          if (widget is ReaderScaffold) count('shell');
          if (widget is ReaderBrightnessOverlay) count('brightness');
          if (widget is ReaderBottomBar) count('bottom');
          if (widget is Slider) count('slider');
          if (widget is ReaderContinuousView) count('strip');
        };
        late List<int> closedPages;
        for (final open in [false, true]) {
          reader.toPage(1, animated: false);
          if (shell.isOpen != open) shell.openOrClose();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          await _pumpUntil(
            tester,
            () => strip.autoReadingReady && reader.page == 1,
          );
          await tester.pump();
          final pages = <int>[];
          builds.clear();
          reader.favoriteQueries = 0;
          for (var i = 0; i < 6; i++) {
            keys.send(2);
            await tester.pump(const Duration(microseconds: 8333));
            await _pumpUntil(tester, () => strip.autoReadingReady);
            await tester.pump(const Duration(microseconds: 8333));
            pages.add(reader.page);
            expect(tester.widget<Slider>(slider).value, reader.page.toDouble());
            expect(
              tester.widget<ReaderPageInfo>(find.byType(ReaderPageInfo)).page,
              reader.page,
            );
            expect(reader.history!.page, reader.page);
          }
          expect(shell.isOpen, open);
          expect(pages, [2, 3, 4, 5, 6, 7]);
          if (open) {
            expect(pages, closedPages);
          } else {
            closedPages = pages;
          }
          expect(builds, {'slider': 6});
          expect(reader.favoriteQueries, 6);
        }
        final bar = tester.widget<ReaderBottomBar>(
          find.byType(ReaderBottomBar),
        );
        builds.clear();
        bar.onPageChanged(3);
        await tester.pump();
        await _pumpUntil(
          tester,
          () => strip.autoReadingReady && reader.page == 3,
        );
        expect(tester.widget<Slider>(slider).value, 3);
        expect(reader.imageViewController, same(strip));
        expect(builds['shell'], isNull);
        expect(builds['bottom'], isNull);
      } finally {
        debugOnRebuildDirtyWidget = null;
        await fixture.dispose(tester);
      }
    });
  }

  testWidgets(
    'phone gallery reports progress without rebuilding unrelated chrome',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(568, 320);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(tester, imageCount: 12);
      final builds = <String, int>{};
      void count(String name) =>
          builds.update(name, (n) => n + 1, ifAbsent: () => 1);
      Future<void> frames(int count) async {
        for (var frame = 0; frame < count; frame++) {
          await tester.pump(const Duration(microseconds: 8333));
          if (frame % 6 == 5) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
          }
        }
      }

      late _VolumeLease volume;
      try {
        appdata.settings['readerMode'] = ReaderMode.galleryLeftToRight.key;
        appdata.settings['readerScreenPicNumberForLandscape'] = 1;
        appdata.settings['enableClockAndBatteryInfoInReader'] = false;
        appdata.settings['showPageNumberInReader'] = true;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          mobile: true,
          glass: 'off',
          volumeConnect: (send) => volume = _VolumeLease(send),
        );
        appdata.settings['enablePageAnimation'] = true;
        await frames(48);
        final reader = fixture.readerKey.currentState!;
        final gallery = reader.imageViewController! as GalleryModeState;
        final shell = reader.scaffoldKey.currentState!;
        final slider = find.descendant(
          of: find.byType(ReaderBottomBar),
          matching: find.byType(Slider),
        );
        void expectProgress() {
          expect(tester.widget<Slider>(slider).value, reader.page.toDouble());
          expect(
            tester.widget<ReaderPageInfo>(find.byType(ReaderPageInfo)).page,
            reader.page,
          );
        }

        final viewport = tester.widget<ReaderGalleryView>(
          find.byType(ReaderGalleryView),
        );
        bool isEdge(Widget widget) =>
            widget is ReaderChromeAction &&
            (widget.label == 'Previous chapter' ||
                widget.label == 'Next chapter' ||
                widget.label.startsWith('Page '));
        final artwork = tester.renderObject(find.byType(ReaderColorEffects));
        final bottom = tester.renderObject(find.byType(ReaderBottomBar));
        final edgeFinder = find.byWidgetPredicate(isEdge);
        var edges = <RenderObject>{};
        void expectWork(int pageUpdates) {
          expect(builds['shell'] ?? 0, 0);
          expect(builds['brightness'] ?? 0, 0);
          expect(builds['bottomBuild'] ?? 0, 0);
          expect(builds['progress'] ?? 0, 0);
          expect(builds['slider'], pageUpdates);
          expect(reader.favoriteQueries, pageUpdates);
          // Page number changes can repaint the shell once. Neither the
          // thumb's follow-up frames nor the heart should repaint its peers.
          expect(builds['artwork'] ?? 0, lessThanOrEqualTo(pageUpdates));
          expect(builds['bottom'] ?? 0, 0);
          expect(builds['edges'] ?? 0, 0);
          expect(builds['edgePaints'] ?? 0, 0);
          expect(tester.renderObjectList(edgeFinder), unorderedEquals(edges));
        }

        debugProfilePaintsEnabled = true;
        debugOnProfilePaint = (object) {
          if (object == artwork) count('artwork');
          if (object == bottom) count('bottom');
          if (edges.contains(object)) count('edgePaints');
        };
        debugOnRebuildDirtyWidget = (element, _) {
          final widget = element.widget;
          if (widget is ReaderScaffold) count('shell');
          if (widget is ReaderBrightnessOverlay) count('brightness');
          if (widget is ReaderBottomBar) count('bottomBuild');
          if (widget is ReaderProgressSlider) count('progress');
          if (widget is Slider) count('slider');
          if (isEdge(widget)) count('edges');
        };
        late List<int> closedVolumePages;
        for (final open in [false, true]) {
          reader.toPage(1, animated: false);
          if (shell.isOpen != open) shell.openOrClose();
          await frames(48);
          edges = tester.renderObjectList(edgeFinder).toSet();
          expect(edges, hasLength(2));
          builds.clear();
          reader.preferenceSnapshots = reader.favoriteQueries = 0;
          final bounds = tester.getRect(find.byType(ReaderGalleryView));
          await tester.dragFrom(
            Offset(bounds.right - 45, bounds.center.dy),
            Offset(-bounds.width * .70, 0),
          );
          await frames(60);
          expect(reader.page, 2);
          expect(shell.isOpen, open);
          expectProgress();
          expect(reader.preferenceSnapshots, lessThanOrEqualTo(3));
          expectWork(1);
          builds.clear();
          reader.preferenceSnapshots = reader.favoriteQueries = 0;
          final volumePages = <int>[];
          for (var repeat = 0; repeat < 6; repeat++) {
            volume.send(2);
            await frames(6);
            expectProgress();
            volumePages.add(reader.page);
          }
          await frames(60);
          expect(reader.page, 5);
          expect(gallery.controller.page, closeTo(reader.page, .001));
          expectProgress();
          volumePages.add(reader.page);
          if (open) {
            expect(volumePages, closedVolumePages);
          } else {
            closedVolumePages = volumePages;
          }
          expect(
            tester.widget<ReaderGalleryView>(find.byType(ReaderGalleryView)),
            same(viewport),
          );
          expect(shell.isOpen, open);
          expect(reader.preferenceSnapshots, lessThanOrEqualTo(6));
          expectWork(3);
        }
        bool artworkBlocked() => tester
            .widgetList<AbsorbPointer>(
              find.ancestor(
                of: find.byType(ReaderColorEffects),
                matching: find.byType(AbsorbPointer),
              ),
            )
            .any((gate) => gate.absorbing);
        builds.clear();
        reader.favoriteQueries = 0;
        expect(artworkBlocked(), isFalse);
        expect(reader.toPage(6), isTrue);
        await tester.pump();
        expect(reader.isPageAnimating, isTrue);
        expect(artworkBlocked(), isTrue);
        await frames(60);
        expect(reader.isPageAnimating, isFalse);
        expect(artworkBlocked(), isFalse);
        expect(reader.page, 6);
        expectProgress();
        expectWork(1);
        await tester.tap(edgeFinder.first);
        await frames(60);
        expect(reader.page, 1);
        expect(shell.isOpen, isTrue);
        expectProgress();
      } finally {
        debugProfilePaintsEnabled = false;
        debugOnProfilePaint = null;
        debugOnRebuildDirtyWidget = null;
        await fixture.dispose(tester);
      }
    },
  );

  for (final mode in [
    ReaderMode.galleryLeftToRight,
    ReaderMode.galleryRightToLeft,
    ReaderMode.galleryTopToBottom,
  ]) {
    for (final imagesPerPage in [1, 2]) {
      testWidgets(
        'gallery navigation retains content ${mode.key} x$imagesPerPage',
        (tester) async {
          final fixture = await _ReaderFixture.create(tester, imageCount: 6);
          final native = imagesPerPage == 1 ? _NativeFrameGate() : null;
          try {
            appdata.settings['readerMode'] = mode.key;
            appdata.settings['readerScreenPicNumberForLandscape'] =
                imagesPerPage;
            appdata.settings['readerScreenPicNumberForPortrait'] =
                imagesPerPage;
            appdata.settings['enablePageAnimation'] = true;
            await fixture.mount(
              tester,
              pushed: false,
              withWindow: false,
              initialPage: 1,
            );
            final reader = fixture.readerKey.currentState!;
            final gallery = reader.imageViewController! as GalleryModeState;
            final content = tester.widget<ReaderImagesHost>(
              find.byType(ReaderImagesHost),
            );
            final view = tester.widget<ReaderGalleryView>(
              find.byType(ReaderGalleryView),
            );
            if (native != null) {
              // The reader preloads at least one neighbour. Evict only the
              // incoming page so a warm hit can't bypass the decode gate.
              final target = ReaderImageProvider(
                gallery.data.images[1],
                gallery.data.sourceKey,
                gallery.data.comicId,
                gallery.data.chapterId,
                1,
              );
              final cache = PaintingBinding.instance.imageCache;
              await _pumpUntil(
                tester,
                () => !cache.statusForKey(target).pending,
              );
              cache.evict(target);
              binding.nativeGate = native;
            }
            expect(reader.toPage(2), isTrue);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 16));
            expect(reader.isPageAnimating, isTrue);
            expect(
              tester.widget<ReaderImagesHost>(find.byType(ReaderImagesHost)),
              same(content),
            );
            expect(
              tester.widget<ReaderGalleryView>(find.byType(ReaderGalleryView)),
              same(view),
            );
            expect(reader.toPage(2), isTrue);
            if (native != null) {
              // An interrupted turn must land independently of file I/O.
              // The progress spinner keeps scheduling frames until decode.
              await _pumpUntil(tester, () => native.pendingFrames > 0);
              expect(gallery.controller.page, closeTo(2, .001));
              expect(reader.isPageAnimating, isFalse);
              expect(gallery.autoReadingReady, isFalse);
              expect(
                find.byKey(const ValueKey('reader-image-progress')),
                findsOneWidget,
              );
              native.release();
              binding.nativeGate = null;
            }
            await _pumpUntil(tester, () => gallery.autoReadingReady);
            await tester.pumpAndSettle();
            expect(reader.page, 2);
            expect(reader.isPageAnimating, isFalse);
            expect(gallery.controller.page, closeTo(2, .001));
            expect(
              tester.widget<ReaderGalleryView>(find.byType(ReaderGalleryView)),
              same(view),
            );
            expect(
              tester
                  .widget<ReaderScaffold>(find.byType(ReaderScaffold))
                  .progress
                  .page,
              2,
            );
            reader.scaffoldKey.currentState!.openOrClose();
            await tester.pumpAndSettle();
            expect(reader.toPage(1, animated: false), isTrue);
            await _pumpUntil(tester, () => gallery.autoReadingReady);
            await tester.pumpAndSettle();
            expect(
              tester
                  .widget<ReaderScaffold>(find.byType(ReaderScaffold))
                  .progress
                  .page,
              1,
            );
            expect(gallery.controller.page, closeTo(1, .001));
            reader.applyReadingMode(
              mode == ReaderMode.galleryRightToLeft
                  ? ReaderMode.galleryLeftToRight
                  : ReaderMode.galleryRightToLeft,
            );
            await tester.pumpAndSettle();
            expect(reader.imageViewController, isA<GalleryModeState>());
            expect(identical(reader.imageViewController, gallery), isFalse);
            expect(tester.takeException(), isNull);
          } finally {
            native?.release();
            binding.nativeGate = null;
            await fixture.dispose(tester);
          }
        },
      );
    }
  }

  testWidgets(
    'gesture validity observes each live settings edit without build',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester, imageCount: 6);
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          initialPage: 1,
        );
        final reader = fixture.readerKey.currentState!;
        final request = reader.createGestureRequest()!;
        expect(request.isTargetCurrent(), isTrue);
        final edits = <(String, Object)>[
          ('enableDoubleTapToZoom', !request.preferences.enableDoubleTapToZoom),
          ('enableTapToTurnPages', !request.preferences.enableTapToTurnPages),
          ('reverseTapToTurnPages', !request.preferences.reverseTapToTurnPages),
          (
            'longPressAction',
            request.preferences.longPressAction == 'none' ? 'zoom' : 'none',
          ),
        ];
        for (final (key, value) in edits) {
          final previous = appdata.settings[key];
          appdata.settings[key] = value;
          expect(request.isTargetCurrent(), isFalse, reason: key);
          appdata.settings[key] = previous;
          expect(request.isTargetCurrent(), isTrue, reason: '$key restored');
        }
        expect(reader.toPage(2, animated: false), isTrue);
        expect(request.isTargetCurrent(), isFalse);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  for (final pressure in [false, true]) {
    testWidgets('cached page turns retain reader controls pressure=$pressure', (
      tester,
    ) async {
      final previousLimit =
          PaintingBinding.instance.imageCache.maximumSizeBytes;
      final fixture = await _ReaderFixture.create(tester, imageCount: 12);
      try {
        await fixture.mount(tester, pushed: false, withWindow: false);
        final reader = fixture.readerKey.currentState!;
        final gallery = reader.imageViewController! as GalleryModeState;
        if (pressure) {
          tester.binding.handleMemoryPressure();
        } else {
          PaintingBinding.instance.imageCache.maximumSizeBytes = 192 << 20;
        }
        for (final key in gallery.data.images) {
          await tester.runAsync(
            () => precacheImage(
              ReaderImageProvider(
                key,
                gallery.data.sourceKey,
                gallery.data.comicId,
                gallery.data.chapterId,
                1,
              ),
              gallery.context,
            ),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        final rebuilds = <String, int>{};
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          final type = element.widget.runtimeType.toString();
          rebuilds.update(type, (count) => count + 1, ifAbsent: () => 1);
        };
        final samples = <int>[];
        final sync = <int>[];
        for (final page in [
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          9,
          10,
          9,
          8,
          7,
          6,
          5,
          4,
          3,
          2,
          1,
        ]) {
          final watch = Stopwatch()..start();
          gallery.controller.jumpToPage(page);
          sync.add(watch.elapsedMicroseconds);
          await tester.pump(const Duration(milliseconds: 16));
          samples.add(watch.elapsedMicroseconds);
        }
        debugOnRebuildDirtyWidget = null;
        expect(rebuilds['ReaderBrightnessPanel'] ?? 0, 0);
        expect(rebuilds['ReaderTopBar'] ?? 0, 0);
        expect(rebuilds['Slider'], 18);
        final slider = tester.element(find.byType(ReaderProgressSlider));
        expect(TickerMode.valuesOf(slider).enabled, isFalse);
        await tester.pumpAndSettle();
        expect(tester.binding.transientCallbackCount, 0);
        print(
          'READER_RENDER_WORK ${jsonEncode({'cacheLimitBytes': PaintingBinding.instance.imageCache.maximumSizeBytes, 'pageTurns': samples.length, 'syncUs': sync, 'pumpUs': samples, 'widgetBuilds': rebuilds.values.fold<int>(0, (total, n) => total + n), 'hiddenBrightnessBuilds': rebuilds['ReaderBrightnessPanel'] ?? 0, 'headerBuilds': rebuilds['ReaderTopBar'] ?? 0})}',
        );
      } finally {
        debugOnRebuildDirtyWidget = null;
        await fixture.dispose(tester);
        // The fixture deliberately skips device sizing. Restore the policy as
        // well as ImageCache so the pressure case cannot affect later tests.
        final restore = ReaderImageCachePolicy(
          maximumBytes: () => previousLimit,
          readAvailableMemory: () async => previousLimit * 16,
          setLimit: (bytes) =>
              PaintingBinding.instance.imageCache.maximumSizeBytes = bytes,
          onError: (error, _) => fail('$error'),
        );
        await restore.configure();
        restore.dispose();
        await tester.pump(const Duration(seconds: 1));
        PaintingBinding.instance.imageCache.maximumSizeBytes = previousLimit;
      }
    });
  }

  testWidgets('fixture drains admitted writes before deleting its store', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final release = Completer<void>();
    final target = File('${fixture.directory.path}/pending-setting');
    var storeAvailableAtWrite = false;
    var persisted = false;
    final writing = AppDataOperations.instance.access(() async {
      await release.future;
      storeAvailableAtWrite = fixture.directory.existsSync();
      if (storeAvailableAtWrite) {
        target.writeAsStringSync('saved');
        persisted = true;
      }
    });
    final timer = await tester.runAsync(
      () async => Timer(const Duration(milliseconds: 250), release.complete),
    );
    try {
      await fixture.dispose(tester);
      expect(storeAvailableAtWrite, isTrue);
      expect(persisted, isTrue);
      expect(fixture.directory.existsSync(), isFalse);
    } finally {
      timer?.cancel();
      if (!release.isCompleted) release.complete();
      // Also drain the write when testing a broken fixture implementation.
      var settled = false;
      final drained = writing.whenComplete(() => settled = true);
      await _pumpUntil(tester, () => settled);
      await drained;
      if (fixture.directory.existsSync()) {
        fixture.directory.deleteSync(recursive: true);
      }
    }
  });

  testWidgets(
    'dimming keeps a queued value when its sidebar is removed before saving',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final release = Completer<void>();
      Future<void>? exclusive;
      try {
        appdata.settings['readerBrightnessEnabled'] = true;
        appdata.settings['readerBrightness'] = 50;
        await fixture.mount(tester, pushed: false, withWindow: false);
        final reader = fixture.readerKey.currentState!;
        reader.scaffoldKey.currentState!.openSetting();
        await tester.pumpAndSettle();
        final sidebar = find.byType(ReaderSettingsPanel);
        final context = tester.element(sidebar);
        final route = ModalRoute.of(context)!;
        exclusive = AppDataOperations.instance.run(() => release.future);
        _commitDimmer(tester, 75, last: true);
        Navigator.of(context).removeRoute(route);
        await tester.pumpAndSettle();
        expect(sidebar, findsNothing);
        expect(
          tester
              .widget<ReaderBrightnessOverlay>(
                find.byType(ReaderBrightnessOverlay),
              )
              .brightness,
          75,
        );
        release.complete();
        await _pumpUntil(
          tester,
          () => reader.preferences.readerBrightness == 75,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester
              .widget<ReaderBrightnessOverlay>(
                find.byType(ReaderBrightnessOverlay),
              )
              .brightness,
          75,
        );
        expect(reader.page, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!release.isCompleted) release.complete();
        await exclusive;
        await fixture.dispose(tester);
      }
    },
  );

  for (final mode in [
    ReaderMode.galleryLeftToRight,
    ReaderMode.galleryRightToLeft,
    ReaderMode.galleryTopToBottom,
  ]) {
    for (final landscapeImages in [1, 2]) {
      for (final duringAnimation in [false, true]) {
        testWidgets(
          'actual automatic gallery resumes after rotation: ${mode.key} spread=$landscapeImages animated=$duringAnimation',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = const Size(375, 667);
            addTearDown(tester.view.resetDevicePixelRatio);
            addTearDown(tester.view.resetPhysicalSize);
            final fixture = await _ReaderFixture.create(tester, imageCount: 12);
            try {
              appdata.settings['readerMode'] = mode.key;
              appdata.settings['readerScreenPicNumberForLandscape'] =
                  landscapeImages;
              appdata.settings['autoPageTurningInterval'] = 1;
              appdata.settings['enablePageAnimation'] = true;
              await fixture.mount(tester, pushed: false, withWindow: false);
              final reader = fixture.readerKey.currentState!;
              Future<void> expectAutomaticAdvance() async {
                await _pumpUntil(tester, () {
                  final viewport = reader.imageViewController;
                  return !reader.isPageAnimating &&
                      viewport is AutoReadingViewport &&
                      (viewport as AutoReadingViewport).autoReadingReady;
                });
                final before = reader.page;
                await _pumpUntil(
                  tester,
                  () => reader.page > before && !reader.isPageAnimating,
                );
                expect(reader.autoReading.isActive, isTrue);
              }

              reader.autoReading.start();
              if (duringAnimation) {
                await _pumpUntil(tester, () => reader.isPageAnimating);
              }
              tester.view.physicalSize = const Size(667, 375);
              await tester.pump();
              await expectAutomaticAdvance();
              tester.view.physicalSize = const Size(375, 667);
              await tester.pump();
              await expectAutomaticAdvance();
              expect(tester.takeException(), isNull);
            } finally {
              await fixture.dispose(tester);
            }
          },
        );
      }
    }
  }

  for (final mode in [
    ReaderMode.galleryLeftToRight,
    ReaderMode.continuousTopToBottom,
    ReaderMode.waterfallTopToBottom,
  ]) {
    for (final savedPage in [2, 1001]) {
      for (final group in [null, 1]) {
        testWidgets(
          'chapterless history resumes page $savedPage with group $group in ${mode.key}',
          (tester) async {
            await tester.binding.setSurfaceSize(const Size(375, 667));
            addTearDown(() => tester.binding.setSurfaceSize(null));
            final imageCount = savedPage == 1001 ? 1200 : 3;
            final fixture = await _ReaderFixture.create(
              tester,
              imageCount: imageCount,
            );
            final saved = _resumeHistory(page: savedPage, maxPage: imageCount);
            try {
              appdata.settings['readerMode'] = mode.key;
              await fixture.mount(
                tester,
                pushed: false,
                chapters: null,
                savedHistory: saved,
                initialChapter: saved.ep,
                initialPage: saved.page,
                initialChapterGroup: group,
              );
              final reader = fixture.readerKey.currentState!;
              expect(reader.chapter, 1);
              expect(reader.page, savedPage);
              expect(reader.history, same(saved));
              expect(saved.page, savedPage);
              expect(saved.maxPage, imageCount);
              expect(saved.group, isNull);
              expect(tester.takeException(), isNull);
            } finally {
              await fixture.dispose(tester);
            }
            expect(fixture.history.progress, isNotEmpty);
            expect(fixture.history.progress.last.page, savedPage);
          },
        );
      }
    }
  }

  testWidgets('flat chapter history ignores obsolete group coordinates', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final saved = _resumeHistory(chapter: 2, page: 2, group: 2);
    try {
      await fixture.mount(
        tester,
        pushed: false,
        chapters: const ComicChapters({
          'previous': 'Previous',
          'one': 'Current',
        }),
        savedHistory: saved,
        initialChapter: saved.ep,
        initialPage: saved.page,
        initialChapterGroup: saved.group,
      );
      final reader = fixture.readerKey.currentState!;
      expect(reader.chapter, 2);
      expect(reader.eid, 'one');
      expect(reader.page, 2);
      expect(saved.ep, 2);
      expect(saved.page, 2);
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final group in [null, 1, 2]) {
    testWidgets(
      'grouped chapter history resumes coordinates with group $group',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final saved = _resumeHistory(
          chapter: group == null ? 2 : 1,
          page: 2,
          group: group,
        );
        try {
          await fixture.mount(
            tester,
            pushed: false,
            chapters: const ComicChapters.grouped({
              'First volume': {'one': 'First chapter'},
              'Second volume': {'one': 'Second chapter'},
            }),
            savedHistory: saved,
            initialChapter: saved.ep,
            initialPage: saved.page,
            initialChapterGroup: saved.group,
          );
          final reader = fixture.readerKey.currentState!;
          expect(reader.chapter, group == 1 ? 1 : 2);
          expect(reader.eid, 'one');
          expect(reader.page, 2);
          expect(saved.ep, 1);
          expect(saved.group, group == 1 ? 1 : 2);
          expect(saved.page, 2);
          expect(tester.takeException(), isNull);
        } finally {
          await fixture.dispose(tester);
        }
      },
    );
  }

  for (final layout in [ComicLayout.paged, ComicLayout.longStrip]) {
    for (final mode in ReaderMode.values) {
      testWidgets(
        'real image detection selects ${mode.key} for ${layout.name}',
        (tester) async {
          final fixture = await _ReaderFixture.create(
            tester,
            imageCount: 10,
            layout: layout,
          );
          try {
            final settings = appdata.settings;
            settings['comicLayoutDetections'] = <String, dynamic>{};
            settings['autoReaderMode'] = true;
            settings['readerMode'] = mode.isGallery
                ? ReaderMode.continuousTopToBottom.key
                : ReaderMode.galleryLeftToRight.key;
            settings['pagedReaderMode'] = mode.key;
            settings['longStripReaderMode'] = mode.key;
            settings['readerScreenPicNumberForLandscape'] = 2;
            settings['readerScreenPicNumberForPortrait'] = 2;
            settings['showSingleImageOnFirstPage'] = true;
            settings['enablePageAnimation'] = false;
            await fixture.mount(tester, pushed: false, initialPage: 4);
            final reader = fixture.readerKey.currentState!;
            await _pumpUntil(
              tester,
              () => !reader.isDetectingLayout && reader.mode == mode,
            );
            expect(
              reader.layoutProbe,
              isNull,
              reason: 'Use the production probe.',
            );
            expect(settings.comicLayout('book', 'local'), layout);
            expect(reader.settingsSaves, 1);
            expect(reader.chapter, 1);
            expect(reader.page, mode.isGallery ? 3 : 4);
            expect(reader.history!.page, 4);
            expect(reader.history!.maxPage, 10);
            expect(
              reader.imageViewController,
              mode.isGallery
                  ? isA<GalleryModeState>()
                  : isA<ContinuousModeState>(),
            );
            // Mode selection can finish before the new viewport decodes a frame.
            await _pumpUntil(
              tester,
              () => _paintedImages(
                find.byType(ReaderImagesHost),
              ).evaluate().isNotEmpty,
            );
            expect(_paintedImages(find.byType(ReaderImagesHost)), findsWidgets);
            final saved = await tester.runAsync(
              () async => jsonDecode(
                await File(
                  '${fixture.directory.path}/appdata.json',
                ).readAsString(),
              ),
            );
            final detection =
                saved['settings']['comicLayoutDetections']['book@local'];
            expect(detection['layout'], layout.name);
            expect(detection['samples'], 6);
            expect(detection['version'], ComicLayoutDetection.version);
            expect(tester.takeException(), isNull);
          } finally {
            await fixture.dispose(tester);
          }
        },
      );
    }
  }

  for (final mode in [
    ReaderMode.continuousLeftToRight,
    ReaderMode.continuousRightToLeft,
  ]) {
    for (final largerNeighbor in [false, true]) {
      testWidgets(
        'a loading neighbor cannot displace a fully visible page in ${mode.key} (larger: $largerNeighbor)',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(800, 600));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final fixture = await _ReaderFixture.create(
            tester,
            imageCount: 10,
            layout: ComicLayout.longStrip,
          );
          final neighbor = File('${LocalManager().path}/book/one/5.png');
          if (largerNeighbor) {
            neighbor.writeAsBytesSync(
              img.encodePng(img.Image(width: 100, height: 100)),
            );
          }
          final read = _LocalReadGate(neighbor);
          final previousIO = IOOverrides.current;
          try {
            appdata.settings['readerMode'] = mode.key;
            appdata.settings['preloadImageCount'] = 0;
            IOOverrides.global = read;
            await fixture.mount(
              tester,
              pushed: false,
              initialPage: 4,
              waitForImage: false,
            );
            final reader = fixture.readerKey.currentState!;
            final viewport = reader.imageViewController! as ContinuousModeState;
            bool decodedNeighbors() {
              final visible = viewport.imageStates
                  .whereType<ComicImageState>()
                  .where((image) => image.visibleInReader);
              return read.reads > 0 &&
                  visible.any(
                    (image) =>
                        (image.widget.image as ReaderDisplayImageProvider)
                                .image
                                .page ==
                            4 &&
                        image.readyForAutoReading,
                  ) &&
                  visible
                      .where(
                        (image) =>
                            (image.widget.image as ReaderDisplayImageProvider)
                                .image
                                .page !=
                            5,
                      )
                      .every((image) => image.readyForAutoReading);
            }

            await _pumpUntil(tester, decodedNeighbors);
            await tester.pump();
            expect(reader.page, 4);
            expect(reader.history!.page, 4);
            expect(read.completedReads, 0);
            read.release();
            await _pumpUntil(
              tester,
              () => viewport.imageStates.whereType<ComicImageState>().any(
                (image) =>
                    (image.widget.image as ReaderDisplayImageProvider)
                            .image
                            .page ==
                        5 &&
                    image.readyForAutoReading,
              ),
            );
            await tester.pump();
            expect(reader.page, 4);
            expect(reader.history!.page, 4);
            expect(tester.takeException(), isNull);
          } finally {
            read.release();
            IOOverrides.global = previousIO;
            await fixture.dispose(tester);
          }
        },
      );
    }
  }

  testWidgets('captured waterfall chapter metadata retains its original map', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final chapters = {'one': 'Original title', 'two': 'Second title'};
    try {
      appdata.settings['readerMode'] = ReaderMode.waterfallTopToBottom.key;
      await fixture.mount(
        tester,
        pushed: false,
        chapters: ComicChapters(chapters),
      );
      final view = tester.widget<ReaderContinuousView>(
        find.byType(ReaderContinuousView),
      );
      chapters.remove('one');
      chapters['one'] = 'Changed title';
      expect(view.chapterId(1), 'one');
      expect(view.chapterTitle(1), 'Original title');
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final detached in [false, true]) {
    testWidgets(
      'captured waterfall load rejects retired target; detached=$detached',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final chapters = {'one': 'Original title'};
        final scope = RequestScope();
        try {
          appdata.settings['readerMode'] = ReaderMode.waterfallTopToBottom.key;
          await fixture.mount(
            tester,
            pushed: false,
            chapters: ComicChapters(chapters),
          );
          final view = tester.widget<ReaderContinuousView>(
            find.byType(ReaderContinuousView),
          );
          if (detached) {
            await tester.pumpWidget(const SizedBox());
          } else {
            chapters.remove('one');
            chapters['replacement'] = 'Changed chapter';
          }
          await tester.runAsync(
            () => expectLater(
              view.loadChapter(1, scope),
              throwsA(isA<RequestCancelled>()),
            ),
          );
        } finally {
          scope.dispose();
          await fixture.dispose(tester);
        }
      },
    );
  }

  testWidgets(
    'source replacement retires the old chapter while exit saves in the background',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final manager = ComicSourceManager();
      final oldChapter = Completer<Res<List<String>>>();
      final started = Completer<void>();
      final first = 'file://${LocalManager().path}/book/one/1.png';
      final replacement = 'file://${LocalManager().path}/book/one/2.png';
      var source = _ReaderPagesSource((_, ep) {
        if (ep == 'two') {
          if (!started.isCompleted) started.complete();
          return oldChapter.future;
        }
        return Future.value(Res(List.filled(3, first)));
      });
      configureComicSourceRegistry(
        all: manager.all,
        find: (key) => key == 'replacement' ? source : manager.find(key),
        fromIntKey: (key) => key == 42 ? source : manager.fromIntKey(key),
        isEmpty: () => false,
      );
      try {
        appdata.settings['readerMode'] = ReaderMode.waterfallTopToBottom.key;
        await fixture.mount(
          tester,
          pushed: true,
          comicType: const _OtherComicType(),
          chapters: const ComicChapters({'one': 'One', 'two': 'Two'}),
        );
        final reader = fixture.readerKey.currentState!;
        final originalView = reader.imageViewController!;
        expect(originalView.toChapter(2), isTrue);
        await _pumpUntil(tester, () => started.isCompleted);
        source = _ReaderPagesSource(
          (_, _) async => Res(List.filled(3, replacement)),
        );
        manager.notifyStateChange();
        await _pumpUntil(
          tester,
          () => !reader.isLoading && reader.images?.first == replacement,
        );
        expect(reader.chapter, 1);
        expect(reader.imageViewController, isNot(same(originalView)));
        var closed = false;
        final closing = reader.requestExit().then((_) => closed = true);
        await tester.pump();
        expect(closed, isTrue);
        expect(find.byIcon(Icons.save_outlined), findsOneWidget);
        oldChapter.complete(Res([first]));
        await _pumpUntil(tester, () => closed);
        await closing;
        await tester.pumpAndSettle();
        expect(fixture.readerKey.currentState, isNull);
        expect(tester.takeException(), isNull);
      } finally {
        if (!oldChapter.isCompleted) oldChapter.complete(Res([first]));
        await fixture.dispose(tester);
        configureComicSourceRegistry(
          all: manager.all,
          find: manager.find,
          fromIntKey: manager.fromIntKey,
          isEmpty: () => manager.isEmpty,
        );
      }
    },
  );

  testWidgets('captured gallery shell callbacks ignore unmounted owner', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(tester, pushed: false);
      final view = tester.widget<ReaderGalleryView>(
        find.byType(ReaderGalleryView),
      );
      await tester.pumpWidget(const SizedBox());
      view.onCollectImage();
      view.onPageReported(true, true);
      view.onChapterChanged();
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'captured reader image read retains the original chapter cache key',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final previous = CacheManager.instance;
      final cache = CacheManager.open(
        dataPath: fixture.directory.path,
        cacheRoot: fixture.directory.path,
      );
      CacheManager.instance = cache;
      try {
        await fixture.mount(
          tester,
          pushed: false,
          chapters: const ComicChapters({'one': 'One', 'two': 'Two'}),
        );
        await tester.runAsync(() async {
          await cache.writeCache('collision@local@book@one', [1, 2, 3]);
          await cache.writeCache('collision@local@book@two', [4, 5, 6]);
        });
        final read = tester
            .widget<ReaderGalleryView>(find.byType(ReaderGalleryView))
            .readImage;
        fixture.readerKey.currentState!.controller.restoreChapter(2);
        final bytes = await tester.runAsync(
          () => read(
            const ReaderImageAddress(
              imageKey: 'collision',
              sourceKey: 'local',
              comicId: 'book',
              chapterId: 'one',
            ),
          ),
        );
        expect(bytes, [1, 2, 3]);
      } finally {
        await tester.runAsync(cache.dispose);
        CacheManager.instance = previous;
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('reader image cache miss returns an absent image', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final previous = CacheManager.instance;
    final cache = CacheManager.open(
      dataPath: fixture.directory.path,
      cacheRoot: fixture.directory.path,
    );
    CacheManager.instance = cache;
    try {
      await fixture.mount(tester, pushed: false);
      final read = tester
          .widget<ReaderGalleryView>(find.byType(ReaderGalleryView))
          .readImage;
      expect(
        await tester.runAsync(
          () => read(
            const ReaderImageAddress(
              imageKey: 'missing',
              sourceKey: 'local',
              comicId: 'book',
              chapterId: 'one',
            ),
          ),
        ),
        isNull,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await tester.runAsync(cache.dispose);
      CacheManager.instance = previous;
      await fixture.dispose(tester);
    }
  });

  testWidgets('reader context menu can open settings for its original route', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(tester, pushed: false);
      await tester.tapAt(
        tester.getCenter(find.byType(ReaderGalleryView)),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderSettings), findsOneWidget);
      expect(fixture.readerKey.currentState, isNotNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final change in ['chapter', 'viewport', 'settings', 'source', 'hold']) {
    testWidgets('reader context menu retires automatically on $change change', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester);
      var source = _ReaderCommentSource();
      final restore = _readerCommentRegistry(() => source);
      final saving = Completer<void>();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          chapters: const ComicChapters({'one': 'One', 'two': 'Two'}),
        );
        final reader = fixture.readerKey.currentState!;
        if (change == 'hold') {
          // Isolate preparation from the normal menu-first window back action.
          reader.disposeReaderWindow();
          await tester.pumpAndSettle();
        }
        await tester.tapAt(
          tester.getCenter(find.byType(ReaderGalleryView)),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('Settings'), findsOneWidget);
        switch (change) {
          case 'chapter':
            expect(reader.toChapter(2), isTrue);
          case 'viewport':
            reader.mode = ReaderMode.continuousTopToBottom;
            reader.update();
          case 'settings':
            appdata.settings['enableTapToTurnPages'] = false;
            reader.update();
          case 'source':
            source = _ReaderCommentSource();
            ComicSourceManager.current!.notifyStateChange();
          case 'hold':
            fixture.history.onProgress = (_) => saving.future;
            fixture.closeWindow(tester);
            expect(fixture.frame.isClosing, isTrue);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(find.text('Settings'), findsNothing);
        expect(find.byType(ReaderSettings), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        if (!saving.isCompleted) saving.complete();
        await tester.pump();
        await fixture.dispose(tester);
        restore();
      }
    });
  }

  testWidgets(
    'removing reader clears its context menu and preserves the cover route',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: true);
        final reader = fixture.readerKey.currentState!;
        final route = ModalRoute.of(reader.context)!;
        await tester.tapAt(
          tester.getCenter(find.byType(ReaderGalleryView)),
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        expect(find.text('Settings'), findsOneWidget);
        final navigator = appNavigation.rootNavigatorKey.currentState!;
        unawaited(
          navigator.push<void>(
            MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('Menu cover')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        navigator.removeRoute(route);
        await tester.pumpAndSettle();
        expect(find.text('Menu cover'), findsOneWidget);
        navigator.pop();
        await tester.pumpAndSettle();
        expect(find.text('Library home'), findsOneWidget);
        expect(find.text('Settings'), findsNothing);
        expect(navigator.canPop(), isFalse);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('delayed reader tap is retired when its page is removed', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      appdata.settings['enableDoubleTapToZoom'] = true;
      await fixture.mount(tester, pushed: false);
      await tester.tapAt(tester.getCenter(find.byType(ReaderGalleryView)));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets('delayed reader tap cannot open menus for a replaced chapter', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      appdata.settings['enableDoubleTapToZoom'] = true;
      await fixture.mount(tester, pushed: false);
      await tester.tapAt(tester.getCenter(find.byType(ReaderGalleryView)));
      fixture.readerKey.currentState!.controller.restoreChapter(2);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.state<ReaderScaffoldState>(find.byType(ReaderScaffold)).isOpen,
        isFalse,
      );
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets('delayed reader long press cannot act on a replaced chapter', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      appdata.settings['longPressAction'] = 'autoReading';
      await fixture.mount(tester, pushed: false);
      final reader = fixture.readerKey.currentState!;
      var becameActive = false;
      void recordAutomaticReading() {
        becameActive |= reader.autoReading.isActive;
      }

      reader.autoReading.addListener(recordAutomaticReading);
      final pointer = await tester.startGesture(
        tester.getCenter(find.byType(ReaderGalleryView)),
      );
      reader.controller.restoreChapter(2);
      await tester.pump(const Duration(milliseconds: 300));
      await pointer.up();
      expect(reader.autoReading.isActive, isFalse);
      expect(becameActive, isFalse);
      reader.autoReading.removeListener(recordAutomaticReading);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'changing mode during an active gesture releases its pause safely',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        reader.autoReading.start();
        final pointer = await tester.startGesture(
          tester.getCenter(find.byType(ReaderGalleryView)),
        );
        expect(reader.autoReading.status, AutoReadingStatus.paused);
        await tester.pump(const Duration(milliseconds: 300));
        reader.mode = ReaderMode.continuousTopToBottom;
        reader.update();
        await tester.pump();
        expect(
          reader.autoReading.status,
          isIn([AutoReadingStatus.running, AutoReadingStatus.waiting]),
        );
        expect(tester.takeException(), isNull);
        reader.autoReading.stop();
        await pointer.up();
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('old progress callbacks cannot navigate a replacement chapter', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(tester, pushed: false);
      final reader = fixture.readerKey.currentState!;
      final progress = tester.widget<ReaderBottomBar>(
        find.byType(ReaderBottomBar),
      );
      reader.controller.restoreChapter(2);
      reader.controller.restorePage(1);
      progress.onPageChanged(2);
      expect(reader.page, 1);
      progress.onPrevious();
      expect(reader.chapter, 2);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets('old progress callbacks are harmless after reader removal', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(tester, pushed: false);
      final progress = tester.widget<ReaderBottomBar>(
        find.byType(ReaderBottomBar),
      );
      await tester.pumpWidget(const SizedBox());
      progress.onPageChanged(2);
      progress.onNext();
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'shell page reports update input without rebuilding image content',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        final content = tester.widget<ReaderImagesHost>(
          find.byType(ReaderImagesHost),
        );
        final before = tester.widget<ReaderBottomBar>(
          find.byType(ReaderBottomBar),
        );
        reader.setPage(2);
        reader.updateShell();
        await tester.pump();
        final after = tester.widget<ReaderBottomBar>(
          find.byType(ReaderBottomBar),
        );
        expect(after.page, 2);
        expect(after.label, 'E1 : P2');
        expect(after.progressIdentity, before.progressIdentity);
        expect(
          identical(
            tester.widget<ReaderImagesHost>(find.byType(ReaderImagesHost)),
            content,
          ),
          isTrue,
        );
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets(
    'captured input detects in-place edits across repeated chapter IDs',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final later = {'one': 'Bonus', 'two': 'Extra'};
      final chapters = ComicChapters.grouped({
        'Main': {'one': 'First'},
        'Bonus': later,
      });
      try {
        await fixture.mount(tester, pushed: false, chapters: chapters);
        final reader = fixture.readerKey.currentState!;
        final progress = reader.createProgressRequest();
        final gesture = reader.createGestureRequest()!;
        final load = reader.createChapterRequest();
        expect(reader.createProgressRequest().identity, progress.identity);
        expect(gesture.isCurrent(), isTrue);
        expect(load.canInteract(), isTrue);

        ReaderImageRead hit(int chapter) => ReaderImageRead(
          chapter: chapter,
          imageNumber: 1,
          address: const ReaderImageAddress(
            imageKey: 'visible',
            sourceKey: null,
            comicId: 'book',
            chapterId: 'one',
          ),
          readBytes: (_) async => null,
        );
        expect(gesture.imageSelection!(hit(2))?.chapter, 2);
        expect(gesture.imageSelection!(hit(3)), isNull);
        expect(gesture.imageSelection!(hit(4)), isNull);

        later['one'] = 'Renamed';
        expect(gesture.imageSelection!(hit(2)), isNull);
        expect(gesture.isCurrent(), isFalse);
        expect(progress.selectPage(2), isFalse);
        expect(load.isCurrent(), isTrue);
        expect(load.canInteract(), isFalse);
        expect(load.chapterTitle(2), 'Bonus');
        final renamed = reader.createProgressRequest();
        expect(renamed.identity, isNot(progress.identity));
        expect(gesture.isCurrent(), isFalse);

        later['one'] = later.remove('one')!;
        expect(load.isCurrent(), isFalse);
        expect(renamed.selectPage(2), isFalse);
        final reordered = reader.createGestureRequest()!;
        expect(reordered.isCurrent(), isTrue);
        later.remove('one');
        expect(reordered.isCurrent(), isFalse);
        final shortened = reader.createGestureRequest()!;
        later['three'] = 'Third';
        expect(shortened.isCurrent(), isFalse);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('progress retires changed mode, layout, metadata and viewport', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final chapterMap = {'one': 'First', 'two': 'Second'};
    try {
      await fixture.mount(
        tester,
        pushed: false,
        chapters: ComicChapters(chapterMap),
      );
      final reader = fixture.readerKey.currentState!;
      var request = reader.createProgressRequest();
      reader.mode = ReaderMode.galleryRightToLeft;
      expect(request.selectPage(2), isFalse);
      reader.mode = ReaderMode.galleryLeftToRight;
      request = reader.createProgressRequest();
      chapterMap['one'] = 'Renamed';
      expect(request.selectPage(2), isFalse);
      expect(reader.createProgressRequest().identity, isNot(request.identity));
      request = reader.createProgressRequest();
      appdata.settings['readerScreenPicNumberForLandscape'] = 2;
      expect(request.selectPage(2), isFalse);
      appdata.settings['readerScreenPicNumberForLandscape'] = 1;
      request = reader.createProgressRequest();
      final viewport = reader.imageViewController!;
      reader.viewportBinding.clear();
      expect(request.selectPage(2), isFalse);
      reader.viewportBinding.update(viewport, true);
      expect(reader.page, 1);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'sidebar pauses are independent and release only their own reason',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        reader.autoReading.start();
        final first = reader.acquireAutomaticReadingPause();
        final second = reader.acquireAutomaticReadingPause();
        reader.autoReading.pause('external', true);
        first();
        first();
        expect(reader.autoReading.status, AutoReadingStatus.paused);
        second();
        expect(reader.autoReading.status, AutoReadingStatus.paused);
        reader.autoReading.pause('external', false);
        expect(reader.autoReading.status, AutoReadingStatus.running);
        final lateRelease = reader.acquireAutomaticReadingPause();
        await tester.pumpWidget(const SizedBox());
        lateRelease();
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets(
    'diagnostics confirms after benign reader updates and stops in background',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: false, withWindow: false);
        final reader = fixture.readerKey.currentState!;
        final scaffold = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        scaffold.openOrClose();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Reading diagnostics'));
        await tester.pumpAndSettle();
        expect(reader.readerDiagnostics.isRecording, isFalse);
        reader.update();
        await tester.pump();
        await tester.tap(find.text('Start new 45-second capture'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 400));
        expect(reader.readerDiagnostics.isRecording, isTrue);
        expect(find.byTooltip('Stop and review'), findsOneWidget);
        final initial = scaffold.isOpen;
        scaffold.openOrClose();
        await tester.pumpAndSettle();
        final samples = jsonDecode(
          reader.readerDiagnostics.exportJson(),
        )['scrollFrameSamples'];
        expect(
          (samples['toolbarChanges'] as List).map((change) => change['open']),
          [initial, !initial],
        );
        reader.didChangeAppLifecycleState(AppLifecycleState.inactive);
        reader.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump();
        expect(reader.readerDiagnostics.isRecording, isFalse);
        expect(
          jsonDecode(reader.readerDiagnostics.exportJson())['stopReason'],
          'background',
        );
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  for (final interruption in ['background', 'mode']) {
    testWidgets(
      'diagnostics confirmation cannot restart after $interruption interruption',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        try {
          await fixture.mount(tester, pushed: false, withWindow: false);
          final reader = fixture.readerKey.currentState!;
          final opening = reader.openDiagnostics();
          await tester.pumpAndSettle();
          if (interruption == 'background') {
            reader.didChangeAppLifecycleState(AppLifecycleState.inactive);
            reader.didChangeAppLifecycleState(AppLifecycleState.resumed);
          } else {
            reader.applyReadingMode(ReaderMode.galleryRightToLeft);
            reader.applyReadingMode(ReaderMode.galleryLeftToRight);
          }
          await tester.tap(find.text('Start new 45-second capture'));
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 400));
          await opening;
          expect(reader.readerDiagnostics.isRecording, isFalse);
          expect(reader.readerDiagnostics.hasCapture, isFalse);
          expect(tester.takeException(), isNull);
        } finally {
          await fixture.dispose(tester);
        }
      },
    );
  }

  for (final mode in ReaderMode.values) {
    testWidgets('progress dispatches image endpoints in ${mode.key}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(700, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = await _ReaderFixture.create(tester);
      try {
        appdata.settings['readerMode'] = mode.key;
        appdata.settings['enablePageAnimation'] = false;
        appdata.settings['enableDoubleTapToZoom'] = false;
        await fixture.mount(
          tester,
          pushed: false,
          chapters: const ComicChapters({'one': 'First'}),
        );
        final reader = fixture.readerKey.currentState!;
        final bounds = tester.getRect(find.byType(ReaderImagesHost));
        final reverse =
            mode == ReaderMode.galleryRightToLeft ||
            mode == ReaderMode.continuousRightToLeft;
        await tester.tapAt(
          mode.isTopToBottom
              ? Offset(bounds.center.dx, bounds.top + bounds.height * 0.85)
              : Offset(
                  bounds.left + bounds.width * (reverse ? 0.15 : 0.85),
                  bounds.center.dy,
                ),
        );
        await tester.pump();
        expect(reader.page, 2);
        final shell = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        shell.openOrClose();
        await tester.pumpAndSettle();
        Focus.of(tester.element(find.byIcon(Icons.first_page))).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.home);
        await tester.pump();
        expect(reader.page, 1);
        await tester.sendKeyEvent(
          reverse
              ? LogicalKeyboardKey.arrowLeft
              : LogicalKeyboardKey.arrowRight,
        );
        expect(
          reader.page,
          2,
          reason: 'One slider key changes exactly one image page.',
        );
        await tester.pump();
        expect(reader.page, 2);
        shell.openOrClose();
        await tester.pumpAndSettle();
        var progress = tester.widget<ReaderBottomBar>(
          find.byType(ReaderBottomBar),
        );
        progress.onPageChanged(2);
        await tester.pump();
        expect(reader.page, 2);
        progress = tester.widget<ReaderBottomBar>(find.byType(ReaderBottomBar));
        final reversed =
            mode == ReaderMode.galleryRightToLeft ||
            mode == ReaderMode.continuousRightToLeft;
        (reversed ? progress.onPrevious : progress.onNext)();
        expect(reader.page, 3);
        await tester.pump();
        expect(reader.page, 3);
        progress = tester.widget<ReaderBottomBar>(find.byType(ReaderBottomBar));
        (reversed ? progress.onNext : progress.onPrevious)();
        await tester.pump();
        expect(reader.page, 1);
        expect(reader.chapter, 1);
      } finally {
        await fixture.dispose(tester);
      }
    });
  }

  testWidgets('moving keyboard focus into the menu stops held gallery paging', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      appdata.settings['enablePageAnimation'] = false;
      await fixture.mount(tester, pushed: false);
      final reader = fixture.readerKey.currentState!;
      final gallery = reader.imageViewController! as GalleryModeState;
      reader.focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      expect(gallery.keyRepeatTimer, isNotNull);
      expect(reader.page, 2);
      final shell = tester.state<ReaderScaffoldState>(
        find.byType(ReaderScaffold),
      );
      shell.openOrClose();
      await tester.pump();
      Focus.of(tester.element(find.byIcon(Icons.first_page))).requestFocus();
      await tester.pump();
      expect(gallery.keyRepeatTimer, isNull);
      await tester.pump(const Duration(milliseconds: 700));
      expect(reader.page, 2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      shell.openOrClose();
      await tester.pumpAndSettle();
      expect(reader.focusNode.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(reader.page, 1);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'moving keyboard focus into the menu releases continuous CTRL state',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        appdata.settings['readerMode'] = ReaderMode.continuousTopToBottom.key;
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        final flow = reader.imageViewController! as ContinuousModeState;
        reader.focusNode.requestFocus();
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        expect(flow.isCTRLPressed, isTrue);
        final shell = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        shell.openOrClose();
        await tester.pump();
        Focus.of(tester.element(find.byIcon(Icons.first_page))).requestFocus();
        await tester.pump();
        expect(flow.isCTRLPressed, isFalse);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        shell.openOrClose();
        await tester.pumpAndSettle();
        final before = flow.scrollController.offset;
        await tester.drag(find.byType(ReaderImagesHost), const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(flow.scrollController.offset, greaterThan(before));
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets(
    'progress rejects covered routes and an in-flight content reload',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        final request = reader.createProgressRequest();
        final navigator = appNavigation.rootNavigatorKey.currentState!;
        unawaited(
          navigator.push<void>(
            MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('Covering page')),
            ),
          ),
        );
        expect(request.selectPage(2), isFalse);
        await tester.pumpAndSettle();
        navigator.pop();
        await tester.pumpAndSettle();
        final loading = reader.controller.beginContentLoad();
        expect(request.selectPage(2), isFalse);
        expect(reader.createProgressRequest().next(), isFalse);
        reader.controller.cancelContentLoad(loading);
        expect(reader.page, 1);
        expect(reader.createProgressRequest().selectPage(2), isTrue);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('floating actions respect all seven modes and group boundaries', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(
        tester,
        pushed: false,
        chapters: const ComicChapters.grouped({
          'First group': {'one': 'First', 'two': 'Second'},
          'Second group': {'three': 'Third'},
        }),
      );
      final reader = fixture.readerKey.currentState!;
      for (final mode in ReaderMode.values) {
        reader.mode = mode;
        reader.controller.restoreChapter(1);
        final first = reader.createChapterNavigationRequest(
          reader.controller.content,
        )!;
        expect(first.canPrevious, false);
        expect(first.canNext, !mode.isGallery && !mode.isWaterfall);
        reader.controller.restoreChapter(2);
        final last = reader.createChapterNavigationRequest(
          reader.controller.content,
        )!;
        expect(first.isCurrent(), false);
        expect(last.canPrevious, !mode.isGallery && !mode.isWaterfall);
        expect(last.canNext, false);
        reader.controller.restoreChapter(3);
        final single = reader.createChapterNavigationRequest(
          reader.controller.content,
        )!;
        expect(single.canPrevious, false);
        expect(single.canNext, false);
      }
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final mutation in ['order', 'title', 'content']) {
    testWidgets('floating action rejects original $mutation replacement', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester);
      final chapters = {'one': 'First', 'two': 'Second'};
      try {
        appdata.settings['readerMode'] = ReaderMode.continuousTopToBottom.key;
        await fixture.mount(
          tester,
          pushed: false,
          chapters: ComicChapters(chapters),
        );
        final reader = fixture.readerKey.currentState!;
        final report = tester
            .widget<ReaderContinuousView>(find.byType(ReaderContinuousView))
            .onFloatingButton;
        report(1);
        await tester.pumpAndSettle();
        final action = reader.chapterNavigation.action!;
        if (mutation == 'order') {
          chapters.remove('one');
          chapters['one'] = 'First';
        } else if (mutation == 'title') {
          chapters['one'] = 'Renamed';
        } else {
          reader.controller.replaceChapterImages(reader.images!.toList());
        }
        action.select();
        report(1);
        expect(reader.chapter, 1);
        expect(reader.chapterNavigation.action, isNull);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    });
  }

  testWidgets(
    'retired floating actions stay disabled when background saving fails',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final saving = Completer<void>();
      try {
        appdata.settings['readerMode'] = ReaderMode.continuousTopToBottom.key;
        await fixture.mount(
          tester,
          pushed: true,
          chapters: const ComicChapters({'one': 'First', 'two': 'Second'}),
        );
        final reader = fixture.readerKey.currentState!;
        final report = tester
            .widget<ReaderContinuousView>(find.byType(ReaderContinuousView))
            .onFloatingButton;
        report(1);
        await tester.pumpAndSettle();
        final old = reader.chapterNavigation.action!;
        fixture.history.onProgress = (_) => saving.future;
        final exiting = reader.requestExit();
        await tester.pump();
        old.select();
        report(1);
        expect(reader.chapter, 1);
        expect(reader.chapterNavigation.action, isNull);
        saving.completeError(StateError('Save rejected'));
        await exiting;
        await tester.pumpAndSettle();
        report(1);
        expect(reader.chapterNavigation.action, isNull);
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(fixture.readerKey.currentState, isNull);
      } finally {
        if (!saving.isCompleted) saving.complete();
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('floating callbacks reject a mounted final host close', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final host = await _readerHost(() {});
    try {
      appdata.settings['readerMode'] = ReaderMode.continuousTopToBottom.key;
      await fixture.mount(
        tester,
        pushed: false,
        withWindow: false,
        registry: host.selections,
        chapters: const ComicChapters({'one': 'First', 'two': 'Second'}),
      );
      final reader = fixture.readerKey.currentState!;
      final report = tester
          .widget<ReaderContinuousView>(find.byType(ReaderContinuousView))
          .onFloatingButton;
      report(1);
      await tester.pumpAndSettle();
      final action = reader.chapterNavigation.action!;
      var closed = false;
      final closing = host.close().then((_) => closed = true);
      await _pumpUntil(tester, () => closed);
      await closing;
      action.select();
      report(1);
      expect(reader.chapter, 1);
      expect(reader.chapterNavigation.action, isNull);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'old floating viewport cannot reveal navigation after source replacement',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var source = _ReaderCommentSource();
      final restore = _readerCommentRegistry(() => source);
      try {
        appdata.settings['readerMode'] = ReaderMode.continuousTopToBottom.key;
        await fixture.mount(
          tester,
          pushed: false,
          chapters: const ComicChapters({'one': 'First', 'two': 'Second'}),
        );
        final old = tester
            .widget<ReaderContinuousView>(find.byType(ReaderContinuousView))
            .onFloatingButton;
        source = _ReaderCommentSource();
        fixture.readerKey.currentState!.update();
        await tester.pumpAndSettle();
        old(1);
        await tester.pumpAndSettle();
        expect(
          find.byIcon(Icons.arrow_forward_ios).hitTestable(),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
        restore();
      }
    },
  );

  testWidgets('old gallery ready cannot hide current continuous navigation', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(
        tester,
        pushed: false,
        chapters: const ComicChapters({'one': 'First', 'two': 'Second'}),
      );
      final oldReady = tester
          .widget<ReaderGalleryView>(find.byType(ReaderGalleryView))
          .onReady;
      final reader = fixture.readerKey.currentState!;
      reader.mode = ReaderMode.continuousTopToBottom;
      reader.update();
      await tester.pumpAndSettle();
      final current = tester
          .widget<ReaderContinuousView>(find.byType(ReaderContinuousView))
          .onFloatingButton;
      current(1);
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Icons.arrow_forward_ios).hitTestable(),
        findsOneWidget,
      );
      oldReady();
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Icons.arrow_forward_ios).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'embedded comments return immediately and retain a background save error',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final source = _ReaderCommentSource();
      final restore = _readerCommentRegistry(() => source);
      final saving = Completer<void>();
      try {
        appdata.settings['showChapterComments'] = true;
        appdata.settings['showChapterCommentsAtEnd'] = true;
        await fixture.mount(tester, pushed: true);
        final reader = fixture.readerKey.currentState!;
        reader.toPage(reader.maxPage + 1, animated: false);
        await tester.pumpAndSettle();
        final exit = find.descendant(
          of: find.byType(EmbeddedChapterCommentsPage),
          matching: find.byTooltip('Exit'),
        );
        expect(exit, findsOneWidget);
        fixture.history.onProgress = (_) => saving.future;
        await tester.tap(exit);
        await tester.pump();
        expect(fixture.readerKey.currentState, same(reader));
        saving.completeError(StateError('Comments exit save failed'));
        // Returning from comments can leave a real neighbouring file/decode
        // in cleanup. Advance its I/O as well as fake frames before settling
        // the background indicator; keep the prompt-return assertions above.
        await _pumpUntil(
          tester,
          () =>
              fixture.readerKey.currentState == null &&
              find.byIcon(Icons.error_outline).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(find.text('Unable to close. Please try again.'), findsNothing);
        expect(fixture.readerKey.currentState, isNull);
        expect(tester.takeException(), isNull);
      } finally {
        if (!saving.isCompleted) saving.complete();
        await fixture.dispose(tester);
        restore();
      }
    },
  );

  for (final embedded in [false, true]) {
    for (final changeSource in [false, true]) {
      testWidgets(
        'reader retires replies on original target change; embedded=$embedded source=$changeSource',
        (tester) async {
          final fixture = await _ReaderFixture.create(tester);
          final titles = {'one': 'One'};
          var source = _ReaderCommentSource()
            ..load = () async => Res([
              Comment.fromJson({
                'id': 'root',
                'userName': 'Reader',
                'content': 'Original comment',
                'replyCount': 1,
              }),
            ], subData: 1);
          final restore = _readerCommentRegistry(() => source);
          try {
            appdata.settings['showChapterComments'] = true;
            appdata.settings['showChapterCommentsAtEnd'] = true;
            await fixture.mount(
              tester,
              pushed: false,
              chapters: ComicChapters(titles),
            );
            final reader = fixture.readerKey.currentState!;
            if (embedded) {
              reader.toPage(reader.maxPage + 1, animated: false);
            } else {
              tester
                  .state<ReaderScaffoldState>(find.byType(ReaderScaffold))
                  .openChapterComments();
            }
            await tester.pumpAndSettle();
            await tester.tap(find.byTooltip('Replies').hitTestable().last);
            await tester.pumpAndSettle();
            expect(
              find.byType(ChapterCommentsPage),
              findsNWidgets(embedded ? 1 : 2),
            );
            if (changeSource) {
              source = _ReaderCommentSource()
                ..load = () async =>
                    Res([_readerComment('Replacement source')], subData: 1);
              // Source publication must retire the original route without a
              // manual ReaderState.update or an unrelated widget rebuild.
              ComicSourceManager.current!.notifyStateChange();
            } else {
              titles['one'] = 'Renamed chapter';
              reader.update();
            }
            await tester.pumpAndSettle();
            expect(find.byType(ChapterCommentsPage), findsNothing);
            expect(
              appNavigation.rootNavigatorKey.currentState!.canPop(),
              false,
            );
            if (embedded && changeSource) {
              expect(find.text('Replacement source'), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          } finally {
            await fixture.dispose(tester);
            restore();
          }
        },
      );
    }
  }

  testWidgets(
    'actual gallery replaces comment source while keeping its viewport',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final pending = Completer<Res<List<Comment>>>();
      var source = _ReaderCommentSource()..load = () => pending.future;
      final restore = _readerCommentRegistry(() => source);
      try {
        appdata.settings['showChapterComments'] = true;
        appdata.settings['showChapterCommentsAtEnd'] = true;
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        reader.toPage(reader.maxPage + 1, animated: false);
        await tester.pump();
        final gallery = tester.state<GalleryModeState>(
          find.byType(ReaderGalleryView),
        );
        final original = reader.createChapterCommentsRequest()!;
        source = _ReaderCommentSource()
          ..load = () async =>
              Res([_readerComment('New source comment')], subData: 1);
        reader.update();
        await tester.pumpAndSettle();
        expect(
          tester.state<GalleryModeState>(find.byType(ReaderGalleryView)),
          same(gallery),
        );
        expect(original.isCurrent(), isFalse);
        expect(find.text('New source comment'), findsOneWidget);
        pending.complete(
          Res([_readerComment('Old source comment')], subData: 1),
        );
        await tester.pumpAndSettle();
        expect(find.text('Old source comment'), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        if (!pending.isCompleted) pending.complete(Res([], subData: 1));
        await fixture.dispose(tester);
        restore();
      }
    },
  );

  for (final detached in [false, true]) {
    testWidgets('comment send delays actual core close; detached=$detached', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester);
      final pending = Completer<Res<bool>>();
      var calls = 0, closes = 0;
      final source = _ReaderCommentSource()
        ..send = () {
          calls++;
          return pending.future;
        };
      final restore = _readerCommentRegistry(() => source);
      final host = await _readerHost(() => closes++);
      try {
        appdata.settings['showChapterComments'] = true;
        appdata.settings['showChapterCommentsAtEnd'] = true;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
        );
        final reader = fixture.readerKey.currentState!;
        reader.toPage(reader.maxPage + 1, animated: false);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          'Pending chapter comment',
        );
        await tester.tap(find.byIcon(Icons.send));
        expect(calls, 1);
        if (detached) await tester.pumpWidget(const SizedBox());
        var closed = false;
        final closing = host.close().then((_) => closed = true);
        await tester.pump();
        expect(closed, isFalse);
        expect(closes, 0);
        pending.complete(const Res(true));
        await _pumpUntil(tester, () => closed);
        await closing;
        expect(closes, 1);
        expect(calls, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!pending.isCompleted) pending.complete(const Res(true));
        await fixture.dispose(tester);
        restore();
        await host.close();
      }
    });
  }

  for (final change in ['chapter id', 'chapter order', 'chapter title']) {
    testWidgets('export rejects $change changed during selection', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester);
      final chapters = {'one': 'One', 'two': 'Two'};
      const selector = MethodChannel('plugins.flutter.io/file_selector');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var dialogs = 0;
      messenger.setMockMethodCallHandler(selector, (_) async {
        dialogs++;
        return null;
      });
      try {
        await fixture.mount(
          tester,
          pushed: false,
          chapters: ComicChapters(chapters),
        );
        final reader = fixture.readerKey.currentState!;
        final shell = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        Future<void>? export;
        final detach = reader.imageWork.retainTasks((task) {
          export ??= task.done;
          return () {};
        });
        await tester.runAsync(() async {
          shell.saveCurrentImage();
          switch (change) {
            case 'chapter id':
              chapters.remove('one');
            case 'chapter order':
              chapters.remove('one');
              chapters['one'] = 'One';
            case 'chapter title':
              chapters['one'] = 'Renamed';
          }
          expect(export, isNotNull);
          await export;
        });
        detach();
        expect(dialogs, 0);
        expect(tester.takeException(), isNull);
      } finally {
        messenger.setMockMethodCallHandler(selector, null);
        await fixture.dispose(tester);
      }
    });
  }

  testWidgets(
    'failed favorite status offers read-only retry and preserves data',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var renamed = false;
      try {
        await fixture.mount(tester, pushed: false);
        final shell = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        shell.openOrClose();
        fixture.history.imageFavoritesDatabase.execute(
          'ALTER TABLE image_favorites RENAME TO unavailable_favorites',
        );
        renamed = true;
        _imageOwner!.notifyChanges();
        await tester.pumpAndSettle();
        final retry = find.byTooltip('Unable to load image collection. Retry');
        expect(retry, findsOneWidget);
        expect(find.byIcon(Icons.favorite_border), findsNothing);
        fixture.history.imageFavoritesDatabase.execute(
          'ALTER TABLE unavailable_favorites RENAME TO image_favorites',
        );
        renamed = false;
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.favorite_border), findsOneWidget);
        expect(await _imageOwner!.getAll(), isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        if (renamed) {
          fixture.history.imageFavoritesDatabase.execute(
            'ALTER TABLE unavailable_favorites RENAME TO image_favorites',
          );
        }
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('export request rejects content reload and final host close', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final registry = SelectionTaskRegistry();
    try {
      await fixture.mount(
        tester,
        pushed: false,
        withWindow: false,
        registry: registry,
      );
      final reader = fixture.readerKey.currentState!;
      final request = reader.createImageExportRequest()!;
      final settings = reader.createSettingsRequest()!;
      expect(request.resolve(0)?.chapterId, 'one');
      reader.controller.beginContentLoad();
      expect(request.resolve(0), isNull);
      expect(reader.createImageExportRequest(), isNull);
      final closing = registry.closeAndWait();
      expect(reader.createImageExportRequest(), isNull);
      expect(reader.createSettingsRequest(), isNull);
      expect(settings.isCurrent(), isFalse);
      await tester.pump();
      await closing;
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('reader gear matches main settings in $brightness', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(tester, imageCount: 8);
      try {
        appdata.settings['readerBrightnessEnabled'] = false;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          mobile: true,
          brightness: brightness,
        );
        await tester.pumpAndSettle();
        final navigator = appNavigation.rootNavigatorKey.currentState!;
        final form = find.byType(ReaderSettings);
        final dimmer = find.byType(ReaderBrightnessControl);

        Future<List<int>> colors() async {
          await Scrollable.ensureVisible(tester.element(dimmer), alignment: .5);
          await tester.pumpAndSettle();
          final row = tester.getCenter(dimmer).dy.round();
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find
                .ancestor(of: form, matching: find.byType(RepaintBoundary))
                .first,
          );
          final result = await tester.runAsync(() async {
            final image = await boundary.toImage();
            try {
              final pixels = (await image.toByteData())!;
              int sample(int x, int y) =>
                  pixels.getUint32(4 * (y * image.width + x));
              // Page margin, unoccupied toolbar area and dimmer card inset.
              return [sample(6, row), sample(330, 26), sample(25, row)];
            } finally {
              image.dispose();
            }
          });
          return result!;
        }

        unawaited(
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reading'));
        await tester.pumpAndSettle();
        final expected = await colors();
        expect(tester.widget<ReaderSettings>(form).comicId, isNull);
        expect(find.text('Menu lock position'), findsNothing);
        final expectedTheme = Theme.of(tester.element(form));
        final expectedAccent = prism.Theme.of(
          tester.element(form),
        ).colorScheme.primary;
        expect(expected.first, isNot(expected.last));
        navigator.pop();
        await tester.pumpAndSettle();
        navigator.pop();
        await tester.pumpAndSettle();

        fixture.readerKey.currentState!.scaffoldKey.currentState!.openOrClose();
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.settings));
        await tester.pumpAndSettle();
        final actual = await colors();
        final owner = tester.element(form);
        expect(actual, expected);
        expect(Theme.of(owner).colorScheme, expectedTheme.colorScheme);
        expect(
          Theme.of(owner).scaffoldBackgroundColor,
          expectedTheme.scaffoldBackgroundColor,
        );
        expect(prism.Theme.of(owner).colorScheme.primary, expectedAccent);
        expect(find.text('Menu lock position'), findsOneWidget);
        final settings = tester.widget<ReaderSettings>(form);
        final id = settings.comicId!;
        final source = settings.comicSource!;
        final scope = find.text('Customize other settings for this comic');
        await Scrollable.ensureVisible(tester.element(scope), alignment: .4);
        await tester.pumpAndSettle();
        await tester.tap(scope);
        await _pumpUntil(
          tester,
          () => appdata.settings.isComicSpecificSettingsEnabled(id, source),
        );
        await tester.pumpAndSettle();
        final toggle = find.descendant(
          of: dimmer,
          matching: find.byType(prism.Switch),
        );
        await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        const key = 'readerBrightnessEnabled';
        await _pumpUntil(
          tester,
          () => appdata.settings.getReaderSetting(id, source, key) == true,
        );
        expect(appdata.settings[key], isFalse);
        expect(
          appdata.settings.getReaderSetting('another-book', source, key),
          isNot(true),
        );

        navigator.pop();
        await tester.pumpAndSettle();
      } finally {
        await fixture.dispose(tester);
      }
    });
  }

  testWidgets(
    'glass choice reuses the backdrop from both reading settings entries',
    (tester) async {
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(824, 1600);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(tester, imageCount: 8);
      try {
        const key = 'readerNightMode';
        appdata.settings[key] = 'none';
        await fixture.mount(
          tester,
          pushed: true,
          withWindow: false,
          mobile: true,
          initialPage: 3,
        );
        final reader = fixture.readerKey.currentState!;
        final gallery = reader.imageViewController! as GalleryModeState;
        final navigator = appNavigation.rootNavigatorKey.currentState!;
        final form = find.byType(ReaderSettings);
        reader.scaffoldKey.currentState!.openOrClose();
        await tester.pumpAndSettle();

        for (final fromReader in [false, true]) {
          if (fromReader) {
            await tester.tap(find.byIcon(Icons.settings));
          } else {
            unawaited(
              navigator.push(
                MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
              ),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Reading'));
          }
          await tester.pumpAndSettle();
          final owner = tester.element(form);
          expect(_hasGlass(owner), isTrue);
          expect(find.byType(ReaderGalleryView), findsNothing);
          expect(reader.mounted, isTrue);
          if (fromReader) {
            expect(tester.getSize(form).width, 412);
            final scope = find.text('Customize other settings for this comic');
            await Scrollable.ensureVisible(tester.element(scope));
            await tester.pumpAndSettle();
            await tester.tap(scope);
            await _pumpUntil(
              tester,
              () => appdata.settings.isComicSpecificSettingsEnabled(
                'book',
                'local',
              ),
            );
            await tester.pumpAndSettle();
          }
          final colors = find.byType(
            ReaderAppearanceSettings,
            skipOffstage: false,
          );
          await Scrollable.ensureVisible(tester.element(colors), alignment: .5);
          await tester.pumpAndSettle();
          final row = find.text('Night mode');
          await Scrollable.ensureVisible(tester.element(row), alignment: .5);
          await tester.pumpAndSettle();

          var formBuilds = 0;
          debugOnRebuildDirtyWidget = (element, _) {
            if (element.widget is ReaderSettings) formBuilds++;
          };
          // Tap the row itself to exercise Android ink under the morph.
          await tester.tap(row);
          var snapshots = 0;
          final shapes = <Rect>{};
          for (var i = 0; i < 38; i++) {
            final before = prism.LiquidGlassDebug.captures;
            await tester.pump(const Duration(milliseconds: 16));
            if (prism.LiquidGlassDebug.captures == before) continue;
            final capture = prism.LiquidGlassDebug.lastCapture!;
            snapshots += capture.snapshots;
            for (final entry in capture.panes) {
              if (entry.pane.width > 60) shapes.add(entry.pane);
            }
          }
          debugOnRebuildDirtyWidget = null;
          expect(formBuilds, 0);
          expect(
            shapes.length,
            greaterThan(5),
            reason: 'The glass menu still expands.',
          );
          expect(snapshots, inInclusiveRange(1, 6));
          expect(tester.element(form), same(owner));
          expect(find.text('Warm').hitTestable(), findsOneWidget);
          if (fromReader) {
            await tester.tap(find.text('Warm'));
            await _pumpUntil(
              tester,
              () =>
                  appdata.settings.getReaderSetting('book', 'local', key) ==
                  'warm',
            );
            expect(appdata.settings[key], 'none');
          } else {
            await tester.binding.handlePopRoute();
          }
          await tester.pumpAndSettle();
          expect(tester.element(form), same(owner));
          expect(TickerMode.valuesOf(tester.element(row)).enabled, isTrue);
          expect(
            find.text('Warm').hitTestable(),
            fromReader ? findsOneWidget : findsNothing,
          );
          await tester.binding.handlePopRoute();
          // A committed selection can still be draining the real settings
          // write. The form's pop guard retries once the save completes.
          await _pumpUntil(tester, () => !owner.mounted);
          await tester.pumpAndSettle();
          if (!fromReader) {
            navigator.pop();
            await tester.pumpAndSettle();
          }
          expect(
            find.byType(ReaderGalleryView),
            findsOneWidget,
            reason: 'reader entry = $fromReader',
          );
          expect(reader.imageViewController, same(gallery));
          expect(reader.page, 3);
          expect(gallery.controller.page, 3);
          expect(reader.scaffoldKey.currentState!.isOpen, isTrue);
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
        await fixture.dispose(tester);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final glass in ['off', 'ultra']) {
    testWidgets(
      'phone bars and themed reading settings stay responsive ($glass)',
      (tester) async {
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = const Size(780, 1600);
        addTearDown(tester.view.reset);
        final fixture = await _ReaderFixture.create(tester, imageCount: 8);
        try {
          appdata.settings['readerBrightnessEnabled'] = false;
          appdata.settings['readerLineEnhancement'] = true;
          await fixture.mount(
            tester,
            pushed: false,
            withWindow: false,
            mobile: true,
            glass: glass,
          );
          await tester.pumpAndSettle();
          final shell =
              fixture.readerKey.currentState!.scaffoldKey.currentState!;
          final top = find.byType(ReaderTopBar);
          final bottom = find.byType(ReaderBottomBar);
          final gear = find.byIcon(Icons.settings);
          final active = glass != 'off';
          final beforeOpen = prism.LiquidGlassDebug.atlasRecorders;
          void noSnapshot(int previous) {
            if (prism.LiquidGlassDebug.captures != previous) {
              expect(prism.LiquidGlassDebug.lastCapture!.snapshots, 0);
            }
          }

          double opacity(Finder bar) => _barOpacity(tester, bar);
          expect(opacity(top), 0);
          expect(opacity(bottom), 0);
          expect(gear.hitTestable(), findsNothing);
          expect(Focus.of(tester.element(gear)).canRequestFocus, isFalse);
          shell.openOrClose();
          await tester.pump();
          for (var i = 0; i < 5; i++) {
            final previous = prism.LiquidGlassDebug.captures;
            await tester.pump(const Duration(milliseconds: 16));
            expect(prism.LiquidGlassDebug.atlasRecorders, beforeOpen);
            noSnapshot(previous);
          }
          final middle = opacity(top);
          expect(middle, inExclusiveRange(0, 1));
          expect(opacity(bottom), middle);
          expect(tester.getTopLeft(top).dy, 0);
          expect(tester.getBottomLeft(bottom).dy, 800);
          expect(gear.hitTestable(), findsOneWidget);
          shell.openOrClose();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 32));
          expect(opacity(top), inExclusiveRange(0, middle));
          expect(opacity(bottom), opacity(top));
          expect(gear.hitTestable(), findsNothing);
          expect(Focus.of(tester.element(gear)).canRequestFocus, isFalse);
          shell.openOrClose();
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(top).dy, 0);
          expect(tester.getBottomLeft(bottom).dy, 800);
          expect(opacity(top), 1);
          expect(opacity(bottom), 1);
          expect(prism.LiquidGlassDebug.atlasRecorders, beforeOpen);
          await tester.tap(gear);
          await tester.pumpAndSettle();

          final form = find.byType(ReaderSettings);
          final owner = tester.element(form);
          expect(_hasGlass(owner), active);
          expect(find.text('Show Chapter Comments'), findsNothing);
          final back = find.descendant(
            of: find.byType(ReaderSettingsPanel),
            matching: find.byTooltip('Back'),
          );
          final backRect = tester.getRect(back);
          final dimmer = find.byType(ReaderBrightnessControl);
          final colors = find.byType(ReaderAppearanceSettings);
          expect(
            tester.getTopLeft(colors).dy - tester.getBottomLeft(dimmer).dy,
            greaterThanOrEqualTo(12),
          );
          final beforeScroll = tester.getTopLeft(colors).dy;
          // On Linux the smooth scroller initially expects a mouse wheel.
          // Switch it to touch before starting the measured drag.
          final position = Scrollable.of(tester.element(colors)).position;
          if (!position.physics.shouldAcceptUserOffset(position)) {
            final touch = await tester.startGesture(const Offset(165, 680));
            await touch.cancel();
            await tester.pump();
          }
          final drag = await tester.startGesture(const Offset(165, 680));
          for (var i = 0; i < 10; i++) {
            final previous = prism.LiquidGlassDebug.captures;
            await drag.moveBy(const Offset(0, -20));
            await tester.pump(const Duration(milliseconds: 16));
            noSnapshot(previous);
          }
          await drag.up();
          await tester.pumpAndSettle();
          expect(tester.getRect(back), backRect);
          expect(tester.getTopLeft(colors).dy, lessThan(beforeScroll));
          final slider = find
              .descendant(of: colors, matching: find.byType(prism.Slider))
              .first;
          await Scrollable.ensureVisible(tester.element(slider), alignment: .5);
          await tester.pumpAndSettle();
          final track = await tester.startGesture(
            tester.getCenter(slider) - const Offset(80, 0),
          );
          await tester.pump();
          final value = tester.widget<prism.Slider>(slider).value;
          for (var i = 0; i < 8; i++) {
            final previous = prism.LiquidGlassDebug.captures;
            await track.moveBy(const Offset(16, 0));
            await tester.pump(const Duration(milliseconds: 16));
            noSnapshot(previous);
          }
          expect(tester.widget<prism.Slider>(slider).value, greaterThan(value));
          await track.cancel();
          await tester.pumpAndSettle();
          final scrollable = find
              .descendant(of: form, matching: find.byType(Scrollable))
              .first;
          await tester.scrollUntilVisible(
            find.text('Show Chapter Comments'),
            400,
            maxScrolls: 40,
            scrollable: scrollable,
          );
          await tester.pumpAndSettle();
          expect(tester.element(form), same(owner));
          expect(tester.getRect(back), backRect);
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(form, findsNothing);
          expect(_toolbarGlass(), findsNothing);
        } finally {
          await fixture.dispose(tester);
        }
      },
    );
  }

  testWidgets('reduced motion switches both bars immediately', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(
        tester,
        pushed: false,
        withWindow: false,
        mobile: true,
        reducedMotion: true,
      );
      final shell = fixture.readerKey.currentState!.scaffoldKey.currentState!;
      for (final open in [true, false]) {
        shell.openOrClose();
        await tester.pump();
        expect(_barOpacity(tester, find.byType(ReaderTopBar)), open ? 1 : 0);
        expect(_barOpacity(tester, find.byType(ReaderBottomBar)), open ? 1 : 0);
        final gear = find.byIcon(Icons.settings);
        expect(gear.hitTestable(), open ? findsOneWidget : findsNothing);
        expect(_toolbarGlass(), findsNothing);
      }
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'phone toolbar stays plain across page turns and settings transitions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(tester, imageCount: 8);
      late _VolumeLease volume;
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          mobile: true,
          volumeConnect: (send) => volume = _VolumeLease(send),
        );
        appdata.settings['enablePageAnimation'] = true;
        final reader = fixture.readerKey.currentState!;
        final shell = reader.scaffoldKey.currentState!;
        shell.openOrClose();
        await tester.pumpAndSettle();
        final gear = find.byIcon(Icons.settings, skipOffstage: false);
        final originalGear = tester.element(gear);
        final picture = find.byWidgetPredicate(
          (w) => w is ReaderChromeAction && w.label == 'Adjust picture',
        );
        final more = find.byKey(const ValueKey('reader-bottom-more'));
        final pictureAction = tester.widget(picture);
        final moreAction = tester.widget(more);
        final recordings = prism.LiquidGlassDebug.atlasRecorders;
        void expectPlainToolbar() {
          expect(_toolbarGlass(), findsNothing);
          expect(tester.element(gear), same(originalGear));
          expect(prism.LiquidGlassDebug.atlasRecorders, recordings);
        }

        expectPlainToolbar();
        final gallery = find.byType(ReaderGalleryView);
        final viewport = tester.element(gallery);
        final pageView = reader.imageViewController! as GalleryModeState;
        Future<void> settleTurn() async {
          await _pumpUntil(
            tester,
            () =>
                !pageView.controller.position.isScrollingNotifier.value &&
                pageView.autoReadingReady,
          );
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpAndSettle();
        }

        final bounds = tester.getRect(gallery);
        final turn = await tester.startGesture(
          Offset(bounds.right - 45, bounds.center.dy),
        );
        await turn.moveBy(const Offset(-30, 0));
        await turn.moveBy(Offset(30 - bounds.width * .7, 0));
        await tester.pump(const Duration(milliseconds: 8));
        await tester.pump(const Duration(milliseconds: 8));
        expectPlainToolbar();
        await turn.up();
        await settleTurn();
        expect(reader.page, 2);
        expect(shell.isOpen, isTrue);
        expect(tester.element(gallery), same(viewport));
        expectPlainToolbar();

        volume.send(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        expectPlainToolbar();
        await settleTurn();
        expect(reader.page, 3);
        expectPlainToolbar();
        // Binding a new page's collection state does not rebuild its peers.
        expect(tester.widget(picture), same(pictureAction));
        expect(tester.widget(more), same(moreAction));

        final press = await tester.startGesture(tester.getCenter(gear));
        volume.send(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        expectPlainToolbar();
        await press.up();
        await tester.pump();
        final panel = find.byType(ReaderSettingsPanel);
        final form = find.descendant(
          of: panel,
          matching: find.byType(ReaderSettings),
        );
        final back = find.descendant(
          of: panel,
          matching: find.byTooltip('Back'),
        );
        expect(panel, findsOneWidget);
        final formElement = tester.element(form);
        bool settingsGlass() => _hasGlass(tester.element(form));
        final route = ModalRoute.of(formElement)!;
        expect(route.transitionDuration, const Duration(milliseconds: 300));
        expect(settingsGlass(), isFalse);
        expectPlainToolbar();
        await tester.pump(const Duration(milliseconds: 8));
        await tester.pump(const Duration(milliseconds: 245));
        expect(route.animation!.isCompleted, isFalse);
        expect(settingsGlass(), isFalse);
        expectPlainToolbar();

        expect(back.hitTestable(), findsOneWidget);
        final backPress = await tester.startGesture(tester.getCenter(back));
        await tester.pump(const Duration(milliseconds: 70));
        expect(route.animation!.isCompleted, isTrue);
        expect(tester.element(form), same(formElement));
        expect(settingsGlass(), isFalse);
        expectPlainToolbar();

        // A press starting before the glass returns still dismisses the route.
        await backPress.up();
        await tester.idle();
        await tester.pump(const Duration(milliseconds: 8));
        expect(panel, findsOneWidget);
        expect(route.animation!.status, AnimationStatus.reverse);
        expect(settingsGlass(), isFalse);
        expectPlainToolbar();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expectPlainToolbar();
        await settleTurn();

        final page = reader.page;
        volume.send(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 8));
        expectPlainToolbar();
        await settleTurn();
        expect(reader.page, page + 1);
        expect(shell.isOpen, isTrue);
        expect(tester.element(gallery), same(viewport));
        expectPlainToolbar();
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  for (final mobile in [false, true]) {
    testWidgets(
      'gear shows populated settings on entry and reopen mobile=$mobile',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = mobile
            ? const Size(390, 800)
            : const Size(800, 600);
        addTearDown(tester.view.reset);
        final fixture = await _ReaderFixture.create(tester);
        try {
          appdata.settings['readerBrightnessEnabled'] = false;
          final observer = _GearObserver();
          await fixture.mount(
            tester,
            pushed: false,
            withWindow: false,
            observer: observer,
            mobile: mobile,
          );
          final reader = fixture.readerKey.currentState!;
          final shell = reader.scaffoldKey.currentState!;
          shell.openOrClose();
          await tester.pumpAndSettle();
          for (var opening = 0; opening < 2; opening++) {
            final expanded = !mobile && opening == 1;
            if (expanded) {
              await tester.tap(find.byTooltip('Adjust picture'));
              await tester.pumpAndSettle();
              expect(
                find.byType(ReaderBrightnessControl).hitTestable(),
                findsWidgets,
              );
            }
            var shellBuilds = 0, formBuilds = 0;
            debugOnRebuildDirtyWidget = (element, _) {
              if (element.widget is ReaderScaffold) shellBuilds++;
              if (element.widget is ReaderSettings) formBuilds++;
            };
            observer.pushed = false;
            await tester.tap(find.byIcon(Icons.settings));
            await tester.idle();
            int? pushed = observer.pushed ? 0 : null;
            int? visible, titleVisible;
            Rect? movingBack;
            final title = find.text('Reading mode for this comic');
            final panel = find.byType(ReaderSettingsPanel);
            final back = find.descendant(
              of: panel,
              matching: find.byTooltip('Back'),
            );
            Rect backInPanel() =>
                tester.getRect(back).shift(-tester.getTopLeft(panel));
            for (var tick = 1; tick <= 40; tick++) {
              await tester.pump(const Duration(milliseconds: 8));
              if (observer.pushed) pushed ??= tick;
              final viewport =
                  Offset.zero & tester.getSize(find.byType(Navigator).first);
              if (visible == null &&
                  panel.evaluate().isNotEmpty &&
                  tester.getRect(panel).overlaps(viewport)) {
                visible = tick;
                expect(title, findsOneWidget);
                expect(
                  _hasGlass(tester.element(find.byType(ReaderSettings))),
                  isFalse,
                );
              }
              if (titleVisible == null &&
                  title.evaluate().isNotEmpty &&
                  tester.getRect(title).overlaps(viewport)) {
                titleVisible = tick;
              }
              if (mobile && tick == 31) movingBack = backInPanel();
            }
            debugOnRebuildDirtyWidget = null;
            debugPrint(
              'gear mobile=$mobile expanded=$expanded push=$pushed visible=$visible title=$titleVisible shell=$shellBuilds form=$formBuilds',
            );
            expect(pushed, 0);
            expect(visible, lessThanOrEqualTo(mobile ? 2 : 15));
            expect(titleVisible, isNotNull);
            expect(shellBuilds, 1);
            expect(formBuilds, 1);
            final route = ModalRoute.of(tester.element(panel))!;
            expect(route.opaque, mobile);
            expect(tester.getSize(panel).width, mobile ? 390 : 400);
            expect(title, findsOneWidget);
            expect(
              _hasGlass(tester.element(find.byType(ReaderSettings))),
              mobile,
            );
            if (movingBack != null) {
              expect(
                backInPanel().topLeft,
                offsetMoreOrLessEquals(movingBack.topLeft),
              );
              expect(backInPanel().size, movingBack.size);
            }
            if (opening == 0) {
              final form = find.byType(ReaderSettingsPanel);
              final dimmer = find.descendant(
                of: form,
                matching: find.byType(ReaderBrightnessControl),
              );
              final switchControl = find.descendant(
                of: dimmer,
                matching: find.byType(mobile ? prism.Switch : Switch),
              );
              await Scrollable.ensureVisible(
                tester.element(switchControl),
                alignment: .4,
              );
              await tester.pumpAndSettle();
              final before = tester.getSize(dimmer).height;
              await tester.tap(switchControl);
              await tester.pump();
              final after = tester.getSize(dimmer).height;
              expect(after, greaterThan(before + 20));
              expect(
                find.descendant(
                  of: dimmer,
                  matching: find.text('Reader brightness'),
                ),
                findsOneWidget,
              );
              await _pumpUntil(
                tester,
                () => appdata.settings['readerBrightnessEnabled'] == true,
              );
              final brightnessState = tester.state<SettingsSaveState>(
                find.descendant(
                  of: form,
                  matching: find.byType(ReaderBrightnessSetting),
                ),
              );
              await _pumpUntil(tester, () => !brightnessState.savingSettings);
              await tester.pumpAndSettle();
              expect(tester.getSize(dimmer).height, after);
            }
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(find.byType(ReaderSettingsPanel), findsNothing);
            expect(
              find.byType(ReaderBrightnessControl).hitTestable(),
              findsNothing,
            );
          }
        } finally {
          debugOnRebuildDirtyWidget = null;
          await fixture.dispose(tester);
        }
      },
    );
  }
  testWidgets('settings panel applies mode to its original reader', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(tester, pushed: false);
      final reader = fixture.readerKey.currentState!;
      final shell = tester.state<ReaderScaffoldState>(
        find.byType(ReaderScaffold),
      );
      shell.openSetting();
      await tester.pumpAndSettle();
      final panel = tester.widget<ReaderSettingsPanel>(
        find.byType(ReaderSettingsPanel),
      );
      final settings = tester.widget<ReaderSettings>(
        find.byType(ReaderSettings),
      );
      expect(panel.work, same(reader.imageWork));
      expect(settings.comicId, 'book');
      expect(settings.comicSource, 'local');
      appdata.settings['readerMode'] = ReaderMode.continuousTopToBottom.key;
      settings.onChanged!('readerMode');
      await tester.pumpAndSettle();
      expect(reader.mode, ReaderMode.continuousTopToBottom);
      expect(settings.currentReaderMode!(), reader.mode.key);
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final mode in [
    ReaderMode.continuousTopToBottom,
    ReaderMode.waterfallTopToBottom,
  ]) {
    testWidgets('manual crop settings preview and update ${mode.key}', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        appdata.settings['readerMode'] = mode.key;
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        final page = reader.page;
        tester
            .state<ReaderScaffoldState>(find.byType(ReaderScaffold))
            .openSetting();
        await tester.pumpAndSettle();
        final form = find.byType(ReaderSettings);
        final field = find.byType(PopupMenuButton<ReaderBorderCropMode>);
        await tester.scrollUntilVisible(
          field,
          250,
          maxScrolls: 30,
          scrollable: find
              .descendant(of: form, matching: find.byType(Scrollable))
              .first,
        );
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(PopupMenuItem<ReaderBorderCropMode>, 'Manual'),
        );
        await tester.pumpAndSettle();
        final dialog = find.byType(Dialog);
        final preview = find.descendant(
          of: dialog,
          matching: find.byType(Image),
        );
        String previewKey() =>
            (tester.widget<Image>(preview).image as ReaderDisplayImageProvider)
                .imageKey
                .replaceAll('\\', '/');
        expect(previewKey(), endsWith('/$page.png'));
        await tester.tap(find.byTooltip('Next page'));
        await tester.pumpAndSettle();
        expect(previewKey(), endsWith('/${page + 1}.png'));
        final sliders = find.descendant(
          of: dialog,
          matching: find.byType(Slider),
        );
        tester.widget<Slider>(sliders.first).onChanged!(0.12);
        tester.widget<Slider>(sliders.last).onChanged!(0.05);
        await tester.pump();
        await tester.tap(
          find.widgetWithText(
            SwitchListTile,
            'Swap crop sides every other page',
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await _pumpUntil(
          tester,
          () =>
              reader.preferences.borderCrop.mode ==
                  ReaderBorderCropMode.manual &&
              !tester
                  .state<SettingsSaveState<ReaderSettings>>(form)
                  .savingSettings,
        );
        await tester.pumpAndSettle();
        expect(reader.preferences.borderCrop.insetsForPage(page), (
          left: 0.05,
          right: 0.12,
        ));
        expect(reader.page, page);
        final pages = tester.widgetList<ComicImage>(find.byType(ComicImage));
        expect(
          pages.map((image) => image.manualBorderCrop),
          contains((left: 0.05, right: 0.12)),
        );
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    });
  }

  for (final change in ['comic', 'source', 'chapters']) {
    testWidgets(
      'reader requests reject replacement $change on the same State',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        try {
          await fixture.mount(tester, pushed: false);
          final reader = fixture.readerKey.currentState!;
          final export = reader.createImageExportRequest()!;
          final settings = reader.createSettingsRequest()!;
          await fixture.mount(
            tester,
            pushed: false,
            expectContent: false,
            comicId: change == 'comic' ? 'replacement' : 'book',
            comicType: change == 'source'
                ? const _OtherComicType()
                : ComicType.local,
            chapters: change == 'chapters'
                ? const ComicChapters({'one': 'Replacement chapter'})
                : _chapters,
          );
          expect(fixture.readerKey.currentState, same(reader));
          expect(export.resolve(0), isNull);
          expect(settings.isCurrent(), change == 'chapters');
          if (change != 'chapters') {
            settings.apply(
              'readerMode',
              applyShellEffect: (_) => fail('Old shell effect'),
            );
            expect(reader.mode, ReaderMode.galleryLeftToRight);
          }
          expect(tester.takeException(), isNull);
        } finally {
          await fixture.dispose(tester);
        }
      },
    );
  }

  testWidgets(
    'spread selection exports the second duplicate with its source number',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      const selector = MethodChannel('plugins.flutter.io/file_selector');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final destination = File('${fixture.directory.path}/duplicate.png');
      Object? arguments;
      messenger.setMockMethodCallHandler(selector, (call) async {
        arguments = call.arguments;
        return destination.path;
      });
      try {
        appdata.settings['readerScreenPicNumberForLandscape'] = 2;
        appdata.settings['readerScreenPicNumberForPortrait'] = 2;
        appdata.settings['showSingleImageOnFirstPage'] = false;
        await fixture.mount(tester, pushed: false);
        final reader = fixture.readerKey.currentState!;
        final key = reader.images!.first;
        reader.controller.replaceChapterImages([key, key, key]);
        reader.update();
        await tester.pumpAndSettle();
        final gallery = reader.imageViewController! as GalleryModeState;
        final visible =
            gallery.imageStates.values
                .where((image) => image.visibleInReader)
                .toList()
              ..sort(
                (a, b) => tester
                    .getCenter(find.byWidget(a.widget))
                    .dx
                    .compareTo(tester.getCenter(find.byWidget(b.widget)).dx),
              );
        expect(visible, hasLength(2));
        final point = tester.getCenter(find.byWidget(visible.last.widget));
        Future<void>? exporting;
        var done = false;
        final detach = reader.imageWork.retainTasks((task) {
          exporting ??= task.done.then((_) => done = true);
          return () {};
        });
        try {
          tester
              .state<ReaderScaffoldState>(find.byType(ReaderScaffold))
              .saveCurrentImage();
          await tester.pumpAndSettle();
          await tester.tapAt(point);
          await _pumpUntil(tester, () => done);
          await exporting;
          expect(arguments.toString(), contains('Book_EP1_P2.png'));
          expect(
            destination.readAsBytesSync(),
            File(key.substring(7)).readAsBytesSync(),
          );
          expect(tester.takeException(), isNull);
        } finally {
          detach();
        }
      } finally {
        messenger.setMockMethodCallHandler(selector, null);
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('shell export saves original bytes after page navigation', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    const selector = MethodChannel('plugins.flutter.io/file_selector');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final selected = Completer<String?>();
    final dialog = Completer<void>();
    final destination = File('${fixture.directory.path}/export.png');
    Object? arguments;
    messenger.setMockMethodCallHandler(selector, (call) {
      arguments = call.arguments;
      dialog.complete();
      return selected.future;
    });
    try {
      await fixture.mount(tester, pushed: false);
      final reader = fixture.readerKey.currentState!;
      final source = File(reader.images!.first.substring(7)).readAsBytesSync();
      Future<void>? exporting;
      var exportDone = false;
      final detach = reader.imageWork.retainTasks((task) {
        exporting ??= task.done.then((_) => exportDone = true);
        return () {};
      });
      final shell = tester.state<ReaderScaffoldState>(
        find.byType(ReaderScaffold),
      );
      shell.saveCurrentImage();
      await _pumpUntil(tester, () => dialog.isCompleted || exportDone);
      expect(dialog.isCompleted, isTrue);
      reader.toPage(2, animated: false);
      await tester.pump();
      // Native file IO/decoding needs the real event loop, even when a cached
      // image made the first page ready. Fake-time pumpAndSettle cannot drain it.
      await _pumpUntil(
        tester,
        () => PaintingBinding.instance.imageCache.pendingImageCount == 0,
      );
      await tester.pumpAndSettle();
      selected.complete(destination.path);
      await _pumpUntil(tester, () => exportDone);
      await exporting;
      detach();
      expect(arguments.toString(), contains('Book_EP1_P1.png'));
      expect(destination.readAsBytesSync(), source);
      expect(tester.takeException(), isNull);
    } finally {
      if (!selected.isCompleted) selected.complete(null);
      messenger.setMockMethodCallHandler(selector, null);
      await fixture.dispose(tester);
    }
  });

  for (final detached in [false, true]) {
    testWidgets(
      'shell export retains native save during host close; detached=$detached',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        var coreCloses = 0;
        final host = await _readerHost(() => coreCloses++);
        const selector = MethodChannel('plugins.flutter.io/file_selector');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final selected = Completer<String?>();
        final dialog = Completer<void>();
        messenger.setMockMethodCallHandler(selector, (_) {
          dialog.complete();
          return selected.future;
        });
        try {
          await fixture.mount(
            tester,
            pushed: false,
            withWindow: false,
            registry: host.selections,
          );
          final shell = tester.state<ReaderScaffoldState>(
            find.byType(ReaderScaffold),
          );
          shell.saveCurrentImage();
          await _pumpUntil(tester, () => dialog.isCompleted);
          if (detached) await tester.pumpWidget(const SizedBox());
          var closed = false;
          final closing = host.close().then((_) => closed = true);
          await tester.pump();
          expect(closed, isFalse);
          expect(coreCloses, 0);
          selected.complete(null);
          await _pumpUntil(tester, () => closed);
          await closing;
          expect(coreCloses, 1);
          expect(tester.takeException(), isNull);
        } finally {
          if (!selected.isCompleted) selected.complete(null);
          messenger.setMockMethodCallHandler(selector, null);
          await fixture.dispose(tester);
          await host.close();
        }
      },
    );
  }

  for (final detach in [false, true]) {
    testWidgets(
      'host drains queued favorite read before core close; detached=$detach',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        var coreCloses = 0;
        final host = await _readerHost(() => coreCloses++);
        final release = Completer<void>();
        Future<void>? barrier;
        try {
          await fixture.mount(
            tester,
            pushed: false,
            withWindow: false,
            registry: host.selections,
          );
          barrier = fixture.history.accessImageFavorites(
            (_, _) => release.future,
          );
          _imageOwner!.notifyChanges();
          await tester.pump();
          expect(find.byTooltip('Loading image collection'), findsOneWidget);
          if (detach) await tester.pumpWidget(const SizedBox());
          var closed = false;
          final closing = host.close().then((_) => closed = true);
          await tester.pump();
          expect(coreCloses, 0);
          expect(closed, isFalse);
          release.complete();
          await barrier;
          await _pumpUntil(tester, () => closed);
          await closing;
          expect(coreCloses, 1);
          expect(fixture.history.hasPendingWrites, isFalse);
          expect(tester.takeException(), isNull);
        } finally {
          if (!release.isCompleted) release.complete();
          await barrier;
          await fixture.dispose(tester);
          await host.close();
        }
      },
    );
  }

  testWidgets(
    'favorite request rejects a replaced database and frozen reader',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final registry = SelectionTaskRegistry();
      final replacement = _ControlledHistory();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: registry,
        );
        final reader = fixture.readerKey.currentState!;
        final request = reader.createImageFavoriteRequest()!;
        expect(request.isCurrent(), isTrue);
        await _replaceHistory(tester, replacement);
        expect(request.isCurrent(), isFalse);
        await expectLater(
          Future.sync(() => request.toggle(0, () {})),
          throwsA(isA<ImageWorkTaskCancelled>()),
        );
        await _replaceHistory(tester, fixture.history, images: fixture.images);
        var closed = false;
        final closing = registry.closeAndWait().whenComplete(
          () => closed = true,
        );
        expect(reader.createImageFavoriteRequest(), isNull);
        expect(reader.createImageFavoriteQuery(), isNull);
        expect(request.isCurrent(), isFalse);
        // A neighbour prefetch can still be draining real I/O after one frame.
        await _pumpUntil(tester, () => closed);
        await closing;
      } finally {
        _historyOwner = fixture.history;
        _imageOwner = fixture.images;
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets(
    'spread favorite status uses source image numbers and prompts for ambiguous selection',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        appdata.settings['readerScreenPicNumberForLandscape'] = 2;
        appdata.settings['readerScreenPicNumberForPortrait'] = 2;
        appdata.settings['showSingleImageOnFirstPage'] = false;
        await fixture.mount(tester, pushed: false);
        final shell = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        shell.openOrClose();
        await tester.pumpAndSettle();
        final reader = fixture.readerKey.currentState!;
        expect(reader.pageLayout.imageRange(1, 3), (0, 2));
        expect(await reader.createImageFavoriteQuery()!.read(), isNull);
        expect(find.byTooltip('Select an image to collect'), findsOneWidget);
        await _imageOwner!.toggle(
          ImageFavoriteInput(
            id: 'book',
            sourceKey: 'local',
            eid: 'one',
            ep: 1,
            epName: 'Chapter one',
            title: 'Book',
            subtitle: '',
            author: '',
            tags: [],
            translatedTags: [],
            maxPage: 3,
            page: 3,
            imageKey: reader.images![2],
            coverKey: reader.images!.first,
          ),
        );
        reader.toPage(2, animated: false);
        await tester.pumpAndSettle();
        expect(reader.pageLayout.imageRange(reader.page, 3), (2, 3));
        expect(await reader.createImageFavoriteQuery()!.read(), isTrue);
        expect(find.byTooltip('Uncollect the image'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('chapter drawer routes repeated IDs to their flattened chapter', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    try {
      await fixture.mount(
        tester,
        pushed: true,
        chapters: const ComicChapters.grouped({
          'First volume': {'one': 'First chapter'},
          'Second volume': {'one': 'Second chapter'},
        }),
      );
      final shell = tester.state<ReaderScaffoldState>(
        find.byType(ReaderScaffold),
      );
      shell.openChapterDrawer();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.download_done_rounded), findsOneWidget);
      await tester.tap(find.text('Second volume'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second chapter'));
      await tester.pump();
      expect(fixture.readerKey.currentState!.chapter, 2);
      expect(find.byType(ReaderChaptersView), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  testWidgets(
    'old menu cannot select replacement chapter data or dismiss new menu',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        const original = ComicChapters.grouped({
          'Volume': {'one': 'Original chapter'},
        });
        const replacement = ComicChapters.grouped({
          'Volume': {'one': 'Replacement chapter'},
        });
        await fixture.mount(tester, pushed: false, chapters: original);
        var shell = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        shell.openChapterDrawer();
        await tester.pumpAndSettle();
        final old = tester.widget<ReaderChaptersView>(
          find.byType(ReaderChaptersView),
        );
        final request = fixture.readerKey.currentState!.createChapterMenu()!;
        await fixture.mount(tester, pushed: false, chapters: replacement);
        expect(request.select(1), isFalse);
        old.onSelect(1);
        await tester.pumpAndSettle();
        shell = tester.state<ReaderScaffoldState>(find.byType(ReaderScaffold));
        shell.openChapterDrawer();
        await tester.pumpAndSettle();
        old.onSelect(1);
        old.onClose();
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(ReaderChaptersView),
            matching: find.text('Replacement chapter'),
          ),
          findsOneWidget,
        );
        expect(fixture.readerKey.currentState!.chapter, 1);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('chapter requests reject mutated maps and final session close', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final registry = SelectionTaskRegistry();
    try {
      final chapters = {'one': 'Original chapter'};
      await fixture.mount(
        tester,
        pushed: false,
        withWindow: false,
        registry: registry,
        chapters: ComicChapters(chapters),
      );
      final reader = fixture.readerKey.currentState!;
      final original = reader.createChapterMenu()!;
      chapters['one'] = 'Edited chapter';
      expect(original.select(1), isFalse);
      final current = reader.createChapterMenu()!;
      final closing = registry.closeAndWait();
      expect(reader.createChapterMenu(), isNull);
      expect(current.select(1), isFalse);
      await tester.pump();
      await closing;
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.dispose(tester);
    }
  });

  for (final detach in [false, true]) {
    testWidgets(
      'host drains both platform effects before core close; detached=$detach',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final platform = _PlatformEffectsProbe()..install();
        var coreCloses = 0;
        final host = await _readerHost(() => coreCloses++);
        final orientation = Completer<void>(), bars = Completer<void>();
        try {
          appdata.settings['showSystemStatusBar'] = false;
          await fixture.mount(
            tester,
            pushed: false,
            withWindow: false,
            registry: host.selections,
          );
          final reader = fixture.readerKey.currentState!;
          reader.cycleReaderOrientation();
          await tester.pump();
          expect(platform.orientation, contains('portraitUp'));
          expect(platform.barsVisible, isFalse);
          platform.onOrientation = (value) =>
              value.isEmpty ? orientation.future : Future.value();
          platform.onBars = (value) => value ? bars.future : Future.value();
          if (detach) await tester.pumpWidget(const SizedBox());
          var closed = false;
          final closing = host.close().then((_) => closed = true);
          reader.cycleReaderOrientation();
          await tester.pump();
          expect(closed, isFalse);
          expect(coreCloses, 0);
          orientation.complete();
          await tester.pump();
          expect(closed, isFalse);
          bars.complete();
          await _pumpUntil(tester, () => closed);
          await closing;
          expect(coreCloses, 1);
          expect(platform.orientation, isEmpty);
          expect(platform.barsVisible, isTrue);
          expect(fixture.notifications, 1);
          expect(tester.takeException(), isNull);
        } finally {
          if (!orientation.isCompleted) orientation.complete();
          if (!bars.isCompleted) bars.complete();
          await fixture.dispose(tester);
          await host.sync.closeAndWait();
          platform.uninstall();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets(
    'native effects failure blocks core and retry does not replay reader persistence',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = _PlatformEffectsProbe()..install();
      var coreCloses = 0;
      final host = await _readerHost(() => coreCloses++);
      var failing = true;
      try {
        appdata.settings['showSystemStatusBar'] = false;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
        );
        fixture.readerKey.currentState!.cycleReaderOrientation();
        await tester.pump();
        platform.onOrientation = (_) async {
          if (failing) throw StateError('orientation restoration');
        };
        platform.onBars = (_) async {
          if (failing) throw StateError('system bars restoration');
        };
        Object? failure;
        final closing = host.close().catchError((Object error) {
          failure = error;
        });
        await _pumpUntil(tester, () => failure != null);
        await closing;
        expect(failure.toString(), contains('orientation restoration'));
        expect(failure.toString(), contains('system bars restoration'));
        expect(coreCloses, 0);
        final progress = fixture.history.progress.length,
            durations = fixture.history.durations.length;
        expect(fixture.notifications, 1);
        failing = false;
        var closed = false;
        final retry = host.close().then((_) => closed = true);
        await _pumpUntil(tester, () => closed);
        await retry;
        expect(fixture.history.progress, hasLength(progress));
        expect(fixture.history.durations, hasLength(durations));
        expect(fixture.notifications, 1);
        expect(coreCloses, 1);
        expect(tester.takeException(), isNull);
      } finally {
        failing = false;
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
        platform.uninstall();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'old reader removal cannot overwrite new orientation or menu bars',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = _PlatformEffectsProbe()..install();
      try {
        appdata.settings['showSystemStatusBar'] = false;
        await fixture.mount(tester, pushed: true, withWindow: false);
        final oldRoute = ModalRoute.of(fixture.readerKey.currentContext!)!;
        fixture.readerKey.currentState!.cycleReaderOrientation();
        await tester.pump();
        final nextKey = GlobalKey<_TestReaderState>();
        unawaited(
          appNavigation.rootNavigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                body: _TestReader(key: nextKey, onClosed: () {}),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        nextKey.currentState!.cycleReaderOrientation();
        await tester.pump();
        nextKey.currentState!.cycleReaderOrientation();
        await tester.pump();
        expect(platform.orientation, contains('landscapeLeft'));
        platform.events.clear();
        appNavigation.rootNavigatorKey.currentState!.removeRoute(oldRoute);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(platform.events, isEmpty);
        final scaffold = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        scaffold.openOrClose();
        await tester.pump();
        expect(platform.barsVisible, isTrue);
        scaffold.openOrClose();
        await tester.pump();
        expect(platform.barsVisible, isFalse);
        expect(platform.orientation, contains('landscapeLeft'));
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
        platform.uninstall();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final sidebar in [false, true]) {
    for (final scope in ['global', 'device', 'comic']) {
      testWidgets(
        'dimming stays at the saved value without turning pages: sidebar=$sidebar scope=$scope',
        (tester) async {
          final fixture = await _ReaderFixture.create(tester);
          try {
            appdata.settings['readerBrightnessEnabled'] = true;
            appdata.settings['readerBrightness'] = 50;
            appdata.settings['deviceId'] = 'brightness-device';
            appdata.settings['deviceSpecificSettings'] = {
              if (scope == 'device') 'brightness-device': {'enabled': true},
            };
            appdata.settings['comicSpecificSettings'] = {
              if (scope == 'comic') 'book@local': {'enabled': true},
            };
            await fixture.mount(tester, pushed: false, withWindow: false);
            final reader = fixture.readerKey.currentState!;
            final viewport = find.byType(ReaderGalleryView);
            final original = tester.element(viewport);
            final frame = tester
                .widget<RawImage>(_paintedImages(viewport).first)
                .image;
            final page = reader.page;
            final shell = reader.scaffoldKey.currentState!;
            if (sidebar) {
              shell.openSetting();
            } else {
              shell.openOrClose();
              await tester.pumpAndSettle();
              await tester.tap(find.byTooltip('Adjust picture'));
            }
            await tester.pumpAndSettle();
            final form = tester.state<SettingsSaveState>(
              find.byType(ReaderBrightnessSetting).last,
            );
            ReaderBrightnessOverlay overlay() =>
                tester.widget(find.byType(ReaderBrightnessOverlay));
            for (final value in [25, 75]) {
              _commitDimmer(tester, value, last: true);
              await tester.pump();
              expect(overlay().brightness, value);
              await _pumpUntil(tester, () => !form.savingSettings);
              await tester.pump(const Duration(milliseconds: 100));
              expect(overlay().brightness, value);
              expect(reader.preferences.readerBrightness, value);
              expect(tester.element(viewport), same(original));
              expect(
                tester.widget<RawImage>(_paintedImages(viewport).first).image,
                same(frame),
              );
              expect(reader.page, page);
            }
            for (final enabled in [false, true]) {
              tester
                  .widget<ReaderBrightnessControl>(
                    find.byType(ReaderBrightnessControl).last,
                  )
                  .onEnabledChanged(enabled);
              await tester.pump();
              expect(overlay().enabled, enabled);
              await _pumpUntil(tester, () => !form.savingSettings);
              await tester.pump(const Duration(milliseconds: 100));
              expect(overlay().enabled, enabled);
            }
            if (scope != 'global') {
              expect(appdata.settings['readerBrightness'], 50);
            }
            expect(tester.takeException(), isNull);
          } finally {
            await fixture.dispose(tester);
          }
        },
      );
    }
  }

  testWidgets(
    'phone page strip leaves the raster queue idle through key repeats and touch',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(
        tester,
        largeImages: true,
        imageCount: 9,
      );
      late _VolumeLease volume;
      try {
        appdata.settings['readerLineEnhancement'] = true;
        appdata.settings['preloadImageCount'] = 3;
        appdata.settings['showPageNumberInReader'] = true;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          mobile: true,
          volumeConnect: (send) => volume = _VolumeLease(send),
        );
        appdata.settings['enablePageAnimation'] = true;
        final reader = fixture.readerKey.currentState!;
        final shell = reader.scaffoldKey.currentState!;
        final gallery = reader.imageViewController! as GalleryModeState;
        final cache = gallery.pageRasters;
        // Use actual decoded frames. A warm cache used to cause an extra
        // screen-size raster on every selection even when pages were skipped.
        for (final key in gallery.data.images) {
          final provider = ReaderImageProvider(
            key,
            gallery.data.sourceKey,
            gallery.data.comicId,
            gallery.data.chapterId,
            1,
          );
          await tester.runAsync(() => precacheImage(provider, gallery.context));
          await tester.pump();
        }
        final zoom = tester.element(find.byType(PhotoView));
        final slider = find.descendant(
          of: find.byType(ReaderBottomBar),
          matching: find.byType(Slider),
        );
        for (final open in [false, true]) {
          if (shell.isOpen != open) shell.openOrClose();
          reader.toPage(1, animated: false);
          await tester.pumpAndSettle();
          await _pumpUntil(
            tester,
            () =>
                !cache.moving.value &&
                cache.showing(1) &&
                cache.count >= 2 &&
                !cache.busy,
          );
          final initial = cache.count;
          void checkTurn() {
            expect(cache.moving.value, isTrue);
            expect(cache.busy, isFalse);
            expect(cache.count, initial);
            expect(tester.element(find.byType(PhotoView)), same(zoom));
            expect(shell.isOpen, open);
            expect(tester.widget<Slider>(slider).value, reader.page.toDouble());
          }

          // Each pair starts and then interrupts the same 200 ms transition.
          for (var repeat = 0; repeat < 8; repeat++) {
            volume.send(2);
            for (var tick = 0; tick < 6; tick++) {
              await tester.pump(const Duration(microseconds: 8333));
              checkTurn();
            }
          }
          expect(reader.page, 5);
          expect(gallery.controller.page, 5);
          // Continue with a real drag, holding past the gap between repeats.
          final drag = await tester.startGesture(const Offset(355, 400));
          for (var i = 0; i < 9; i++) {
            await drag.moveBy(const Offset(-34, 0));
            await tester.pump(const Duration(milliseconds: 30));
            checkTurn();
          }
          await drag.up();
          await tester.pumpAndSettle(const Duration(milliseconds: 16));
          expect(reader.page, 6);
          expect(gallery.controller.page, 6);
          expect(reader.history!.page, 6);
          await _pumpUntil(
            tester,
            () =>
                !cache.moving.value &&
                gallery.displayingPreparedPage &&
                cache.count == 3 &&
                !cache.busy,
          );
          expect(shell.isOpen, open);
          expect(tester.takeException(), isNull);
        }
      } finally {
        await fixture.dispose(tester);
      }
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'a page command shows motion before rasterizing the next look-ahead',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final fixture = await _ReaderFixture.create(
        tester,
        largeImages: true,
        imageCount: 4,
      );
      try {
        appdata.settings['readerLineEnhancement'] = true;
        appdata.settings['preloadImageCount'] = 2;
        appdata.settings['enablePageAnimation'] = true;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          mobile: true,
        );
        final reader = fixture.readerKey.currentState!;
        final gallery = reader.imageViewController! as GalleryModeState;
        final cache = gallery.pageRasters;
        await _pumpUntil(
          tester,
          () => cache.showing(1) && cache.count == 2 && !cache.busy,
        );
        // Simulate revisiting the chapter. A synchronous hit on page 3 used
        // to start Picture.toImage on the first tick of the 1 -> 2 animation.
        final ahead = ReaderImageProvider(
          gallery.data.images[2],
          gallery.data.sourceKey,
          gallery.data.comicId,
          gallery.data.chapterId,
          1,
        );
        await tester.runAsync(() => precacheImage(ahead, gallery.context));
        await tester.pumpAndSettle();
        expect(tester.binding.imageCache.statusForKey(ahead).keepAlive, isTrue);
        expect(reader.toPage(2), isTrue);
        await tester.pump();
        expect(cache.busy, isFalse);
        await tester.pump(const Duration(milliseconds: 16));
        expect(gallery.controller.page, inExclusiveRange(1, 1.5));
        expect(reader.page, 1);
        expect(cache.busy, isFalse);
        expect(cache.count, 2);
        expect(cache.showing(2), isTrue);
        await _pumpUntil(
          tester,
          () => reader.page == 2 && cache.count == 3 && !cache.busy,
        );
        await tester.pumpAndSettle();
        expect(cache.showing(2), isTrue);
        expect(gallery.controller.page, 2);
        expect(reader.history!.page, 2);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('new look-ahead raster leaves resident artwork untouched', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    final fixture = await _ReaderFixture.create(
      tester,
      largeImages: true,
      imageCount: 4,
    );
    try {
      appdata.settings['readerLineEnhancement'] = true;
      appdata.settings['preloadImageCount'] = 2;
      await fixture.mount(
        tester,
        pushed: false,
        withWindow: false,
        mobile: true,
      );
      final reader = fixture.readerKey.currentState!;
      final gallery = reader.imageViewController! as GalleryModeState;
      final cache = gallery.pageRasters;
      await _pumpUntil(
        tester,
        () => cache.showing(1) && cache.count == 2 && !cache.busy,
      );
      await tester.pumpAndSettle();
      final image = tester.renderObject(
        _paintedImages(find.byType(ReaderScaffold)).first,
      );
      final presentation = image.parent!;
      var paints = 0;
      debugProfilePaintsEnabled = true;
      debugOnProfilePaint = (object) {
        if (object == presentation) paints++;
      };
      gallery.cache(2);
      await _pumpUntil(tester, () => cache.count == 3 && !cache.busy);
      await tester.pump();
      expect(cache.showing(1), isTrue);
      expect(cache.showing(3), isFalse);
      expect(paints, 0);
      final photo = gallery.photoViewController;
      photo.scale = photo.scale! * 2;
      await _pumpUntil(tester, () => !cache.showing(1));
      expect(paints, greaterThan(0));
    } finally {
      debugOnProfilePaint = null;
      debugProfilePaintsEnabled = false;
      await fixture.dispose(tester);
    }
  });

  testWidgets('prepared gallery slides directly while progress drains', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    final fixture = await _ReaderFixture.create(tester, largeImages: true);
    final saving = Completer<void>();
    try {
      appdata.settings['readerLineEnhancement'] = true;
      appdata.settings['preloadImageCount'] = 2;
      await fixture.mount(
        tester,
        pushed: true,
        withWindow: false,
        mobile: true,
        useAppPageRoute: true,
      );
      final reader = fixture.readerKey.currentState!;
      final gallery = reader.imageViewController! as GalleryModeState;
      await _pumpUntil(
        tester,
        () => gallery.displayingPreparedPage && gallery.pageRasters.count == 2,
      );
      final original = gallery.photoViewController;
      final decoded = tester
          .widget<RawImage>(_paintedImages(find.byType(ReaderScaffold)).first)
          .image!;
      expect(decoded.width, 600);
      final preview = tester
          .widget<ReaderColorEffects>(find.byType(ReaderColorEffects))
          .preview!;
      final release = preview.show(ReaderColorAdjustment.lineStrength, .9);
      await tester.pump();
      expect(gallery.displayingPreparedPage, isFalse);
      expect(gallery.pageRasters.busy, isFalse);
      appdata.settings['readerLineEnhancementStrength'] = .9;
      release();
      await tester.pump();
      await _pumpUntil(
        tester,
        () => gallery.displayingPreparedPage && gallery.pageRasters.count == 2,
      );
      expect(gallery.photoViewController, same(original));
      original.scale = original.scale! * 2;
      await _pumpUntil(tester, () => !gallery.displayingPreparedPage);
      expect(gallery.pageRasters.count, 2);
      expect(
        tester
            .widget<RawImage>(_paintedImages(find.byType(ReaderScaffold)).first)
            .image,
        same(decoded),
      );
      original.reset();
      await _pumpUntil(tester, () => gallery.displayingPreparedPage);
      reader.scaffoldKey.currentState!.openOrClose();
      await tester.pumpAndSettle();
      final shell = find.byType(ReaderScaffold);
      final slide = tester.widget<SnapshotWidget>(
        find.ancestor(of: shell, matching: find.byType(SnapshotWidget)).first,
      );
      fixture.history.onProgress = (_) => saving.future;
      reader.updateHistory();
      await tester.tap(find.byTooltip('Back').hitTestable());
      await tester.pump();
      final start = tester.getTopLeft(shell);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(slide.controller.allowSnapshotting, isFalse);
        expect(gallery.pageRasters.count, 2);
      }
      expect(tester.getTopLeft(shell).dx, greaterThan(start.dx));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fixture.readerKey.currentState, isNull);
      expect(find.byIcon(Icons.save_outlined), findsOneWidget);
      expect(gallery.pageRasters.bytes, 0);
      saving.complete();
      await _pumpUntil(
        tester,
        () => find.byIcon(Icons.save_outlined).evaluate().isEmpty,
      );
    } finally {
      if (!saving.isCompleted) saving.complete();
      await fixture.dispose(tester);
    }
  });

  for (final glass in ['off', 'ultra']) {
    for (final open in [false, true]) {
      testWidgets('phone exit reuses the painted page ($glass, open=$open)', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = const Size(780, 1600);
        addTearDown(tester.view.reset);
        final fixture = await _ReaderFixture.create(tester);
        final saving = Completer<void>();
        try {
          await fixture.mount(
            tester,
            pushed: true,
            withWindow: false,
            mobile: true,
            glass: glass,
            useAppPageRoute: true,
          );
          final reader = fixture.readerKey.currentState!;
          final recordings = prism.LiquidGlassDebug.atlasRecorders;
          if (open) reader.scaffoldKey.currentState!.openOrClose();
          await tester.pumpAndSettle();
          final shell = find.byType(ReaderScaffold);
          final original = tester.widget<ReaderScaffold>(shell);
          final image = tester
              .widget<RawImage>(_paintedImages(shell).first)
              .image;
          final slide = tester.widget<SnapshotWidget>(
            find
                .ancestor(of: shell, matching: find.byType(SnapshotWidget))
                .first,
          );
          expect(slide.controller.allowSnapshotting, isFalse);
          fixture.history.onProgress = (_) => saving.future;
          reader.updateHistory();
          if (open) {
            await tester.tap(find.byTooltip('Back').hitTestable());
          } else {
            await tester.binding.handlePopRoute();
          }
          await tester.pump();
          expect(slide.controller.allowSnapshotting, isTrue);
          expect(tester.widget<ReaderScaffold>(shell), same(original));
          final start = tester.getTopLeft(shell);
          expect(prism.LiquidGlassDebug.atlasRecorders, recordings);
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(slide.controller.allowSnapshotting, isTrue);
            expect(prism.LiquidGlassDebug.atlasRecorders, recordings);
          }
          expect(tester.getTopLeft(shell).dx, greaterThan(start.dx));
          expect(
            tester.widget<RawImage>(_paintedImages(shell).first).image,
            same(image),
          );
          await tester.pump(const Duration(milliseconds: 200));
          expect(fixture.readerKey.currentState, isNull);
          expect(find.byIcon(Icons.save_outlined), findsOneWidget);
          saving.complete();
          await _pumpUntil(
            tester,
            () => find.byIcon(Icons.save_outlined).evaluate().isEmpty,
          );
          expect(tester.takeException(), isNull);
        } finally {
          if (!saving.isCompleted) saving.complete();
          await fixture.dispose(tester);
        }
      });
    }
  }

  for (final mode in [
    ReaderMode.galleryLeftToRight,
    ReaderMode.continuousTopToBottom,
    ReaderMode.waterfallTopToBottom,
  ]) {
    testWidgets(
      'reader retains its painted page throughout the exit animation: ${mode.key}',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final saving = Completer<void>();
        try {
          appdata.settings['readerMode'] = mode.key;
          await fixture.mount(
            tester,
            pushed: true,
            withWindow: false,
            useAppPageRoute: true,
          );
          final reader = fixture.readerKey.currentState!;
          final route = ModalRoute.of(reader.context)! as PageRoute;
          final viewport = find.byType(
            mode.isGallery ? ReaderGalleryView : ReaderContinuousView,
          );
          final original = tester.element(viewport);
          final image = tester
              .widget<RawImage>(_paintedImages(viewport).first)
              .image;
          final position = tester.getTopLeft(viewport);
          fixture.history.onProgress = (_) => saving.future;
          reader.updateHistory();
          await reader.requestExit();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(route.animation!.status, AnimationStatus.reverse);
          expect(route.animation!.value, allOf(greaterThan(0), lessThan(1)));
          expect(tester.element(viewport), same(original));
          expect(
            tester.widget<RawImage>(_paintedImages(viewport).first).image,
            same(image),
          );
          expect(tester.getTopLeft(viewport).dx, greaterThan(position.dx));
          expect(find.text('Saving...'), findsNothing);
          await tester.pump(const Duration(milliseconds: 400));
          expect(fixture.readerKey.currentState, isNull);
          expect(find.text('Library home'), findsOneWidget);
          expect(find.byIcon(Icons.save_outlined), findsOneWidget);
          expect(saving.isCompleted, isFalse);
          saving.complete();
          await _pumpUntil(
            tester,
            () => find.byIcon(Icons.save_outlined).evaluate().isEmpty,
          );
          expect(tester.takeException(), isNull);
        } finally {
          if (!saving.isCompleted) saving.complete();
          await fixture.dispose(tester);
        }
      },
    );
  }

  testWidgets(
    'reader back returns while native effects finish in the background',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = _PlatformEffectsProbe()..install();
      final restored = Completer<void>();
      try {
        appdata.settings['showSystemStatusBar'] = false;
        await fixture.mount(tester, pushed: true, withWindow: false);
        final reader = fixture.readerKey.currentState!;
        reader.cycleReaderOrientation();
        await tester.pump();
        platform.onBars = (value) => value ? restored.future : Future.value();
        var left = false;
        final leaving = reader.requestExit().then((_) => left = true);
        await tester.pump();
        expect(left, isTrue);
        expect(
          ModalRoute.of(fixture.readerKey.currentContext!)!.isCurrent,
          isFalse,
        );
        expect(find.byIcon(Icons.save_outlined), findsOneWidget);
        restored.complete();
        await _pumpUntil(tester, () => left);
        await leaving;
        await tester.pump(const Duration(seconds: 1));
        expect(fixture.readerKey.currentState, isNull);
        expect(platform.orientation, isEmpty);
        expect(platform.barsVisible, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        if (!restored.isCompleted) restored.complete();
        await fixture.dispose(tester);
        platform.uninstall();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('reversible window failure resumes reader effects', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final platform = _PlatformEffectsProbe()..install();
    var failing = true;
    try {
      appdata.settings['showSystemStatusBar'] = false;
      await fixture.mount(
        tester,
        pushed: false,
        beforeReaderMount: (frame) {
          frame.addExitTask(() async {
            if (failing) throw StateError('other preparation');
          });
        },
      );
      fixture.readerKey.currentState!.cycleReaderOrientation();
      await tester.pump();
      platform.events.clear();
      fixture.closeWindow(tester);
      await _pumpUntil(
        tester,
        () =>
            platform.events.where((event) => event == 'bars:false').isNotEmpty,
      );
      expect(tester.takeException(), isA<StateError>());
      expect(platform.events, containsAllInOrder(['bars:true', 'bars:false']));
      expect(platform.orientation, contains('portraitUp'));
      expect(fixture.exits, 0);
      failing = false;
      fixture.closeWindow(tester);
      await _pumpUntil(tester, () => fixture.exits == 1);
      expect(platform.orientation, isEmpty);
      expect(platform.barsVisible, isTrue);
      expect(tester.takeException(), isNull);
    } finally {
      failing = false;
      await fixture.dispose(tester);
      platform.uninstall();
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'platform release remains with original registry during reparenting',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = _PlatformEffectsProbe()..install();
      final original = SelectionTaskRegistry(),
          replacement = SelectionTaskRegistry();
      final registries = ValueNotifier(original);
      final restored = Completer<void>();
      try {
        appdata.settings['showSystemStatusBar'] = false;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registries: registries,
        );
        fixture.readerKey.currentState!.cycleReaderOrientation();
        await tester.pump();
        platform.onBars = (value) => value ? restored.future : Future.value();
        registries.value = replacement;
        await tester.pump();
        var closed = false;
        final closing = original.closeAndWait().then((_) => closed = true);
        await tester.pump();
        expect(closed, isFalse);
        restored.complete();
        await _pumpUntil(tester, () => closed);
        await closing;
        var replacementClosed = false;
        final next = replacement.closeAndWait().then(
          (_) => replacementClosed = true,
        );
        await _pumpUntil(tester, () => replacementClosed);
        await next;
        expect(fixture.notifications, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!restored.isCompleted) restored.complete();
        await fixture.dispose(tester);
        registries.dispose();
        platform.uninstall();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'closed host rejects application defaults and reader native work',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = _PlatformEffectsProbe()..install();
      final registry = SelectionTaskRegistry();
      try {
        await registry.closeAndWait();
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: registry,
          expectContent: false,
        );
        expect(platform.events, isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
        platform.uninstall();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'reader exit waits for platform failure and preserves independent save failure',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = _PlatformEffectsProbe()..install();
      final restoring = Completer<void>();
      try {
        appdata.settings['showSystemStatusBar'] = false;
        await fixture.mount(tester, pushed: true, withWindow: false);
        final reader = fixture.readerKey.currentState!;
        final progressError = StateError('progress preparation failed');
        final progressStack = StackTrace.fromString(
          'progress preparation stack',
        );
        fixture.history.onProgress = (_) =>
            Future.error(progressError, progressStack);
        reader.toPage(2, animated: false);
        platform.onBars = (visible) =>
            visible ? restoring.future : Future.value();
        final guard = tester.widget<ReaderExitGuard>(
          find.byType(ReaderExitGuard),
        );
        Object? failure;
        var finished = false;
        final preparation = guard
            .prepare()
            .then<void>(
              (release) => release(),
              onError: (Object error, StackTrace _) {
                failure = error;
              },
            )
            .whenComplete(() => finished = true);
        await tester.pump();
        expect(finished, isFalse);
        restoring.completeError(StateError('platform preparation failed'));
        await _pumpUntil(tester, () => finished);
        await preparation;
        expect(failure, isA<ReaderWindowFailure>());
        final reading =
            (failure as ReaderWindowFailure).failures
                    .singleWhere(
                      (entry) => entry.operation == 'reading preparation',
                    )
                    .error
                as ReaderSessionFailure;
        expect(
          (reading.failures.single.error as ReaderProgressFailure).cause,
          same(progressError),
        );
        expect(
          reading.failures.single.stackTrace.toString(),
          progressStack.toString(),
        );
        expect(failure.toString(), contains('platform preparation failed'));
        expect(reader.controller.isDisposed, isFalse);
        expect(tester.takeException(), isNull);
      } finally {
        if (!restoring.isCompleted) restoring.complete();
        platform.onBars = null;
        await fixture.dispose(tester);
        platform.uninstall();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final visual in [
    (size: const Size(375, 667), dark: false, scale: 1.0),
    (size: const Size(375, 667), dark: true, scale: 2.0),
    (size: const Size(667, 375), dark: false, scale: 2.0),
    (size: const Size(667, 375), dark: true, scale: 1.0),
  ]) {
    testWidgets('reader top bar retains content through window insets $visual', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(visual.size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = await _ReaderFixture.create(tester);
      final native = _NativeWindow();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          windowCoordinator: native.coordinator,
          textScale: visual.scale,
          reducedMotion: visual.scale > 1,
          brightness: visual.dark ? Brightness.dark : Brightness.light,
        );
        final scaffold = tester.state<ReaderScaffoldState>(
          find.byType(ReaderScaffold),
        );
        scaffold.openOrClose();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        fixture.readerKey.currentState!.fullscreen();
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 10));
          expect(tester.takeException(), isNull);
        }
        final top = find.byType(ReaderTopBar);
        expect(
          MediaQuery.textScalerOf(tester.element(top)).scale(16),
          16 * visual.scale,
        );
        final bar = tester.getRect(top);
        for (final label in ['Book', _chapters.titles.first]) {
          final text = find.descendant(of: top, matching: find.text(label));
          expect(text, findsOneWidget);
          final bounds = tester.getRect(text);
          expect(bounds.top, greaterThanOrEqualTo(bar.top));
          expect(bounds.bottom, lessThanOrEqualTo(bar.bottom));
        }
        final back = find.descendant(
          of: top,
          matching: find.byType(BackButton),
        );
        expect(tester.getSize(back).height, greaterThanOrEqualTo(44));
        final directory = Platform.environment['WINDOW_OWNER_QA_DIRECTORY'];
        if (directory != null) {
          await tester.runAsync(() async {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byType(RepaintBoundary).first,
            );
            final image = await boundary.toImage(pixelRatio: 1);
            try {
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$directory/reader-${visual.size.width.toInt()}-${visual.dark ? 'dark' : 'light'}-${visual.scale.toInt()}x.png',
              ).writeAsBytes(data!.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          });
        }
        fixture.readerKey.currentState!.fullscreen();
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 10));
          expect(tester.takeException(), isNull);
        }
      } finally {
        await fixture.dispose(tester);
      }
    });
  }

  testWidgets(
    'production window manager channel acknowledgement gates core close',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var coreCloses = 0;
      final host = await _readerHost(() => coreCloses++);
      final restoring = Completer<void>();
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), (
            call,
          ) async {
            calls.add(call);
            if (call.method == 'setFullScreen' &&
                (call.arguments as Map)['isFullScreen'] == false) {
              await restoring.future;
            }
            return false;
          });
      try {
        await fixture.mount(tester, pushed: false, registry: host.selections);
        fixture.readerKey.currentState!.fullscreen();
        await _pumpUntil(
          tester,
          () => calls.any((call) => call.method == 'show'),
        );
        await tester.pump();
        var closed = false;
        final closing = host.close().then((_) => closed = true);
        await tester.pump();
        expect(
          calls.where((call) => call.method == 'setFullScreen'),
          hasLength(2),
        );
        expect(coreCloses, 0);
        expect(closed, isFalse);
        restoring.complete();
        await _pumpUntil(tester, () => closed);
        await closing;
        expect(coreCloses, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!restoring.isCompleted) restoring.complete();
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    },
  );

  for (final detach in [false, true]) {
    testWidgets('host waits for window restoration; detached=$detach', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester);
      var coreCloses = 0;
      final host = await _readerHost(() => coreCloses++);
      final native = _NativeWindow();
      final restored = Completer<void>();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          registry: host.selections,
          windowCoordinator: native.coordinator,
        );
        fixture.readerKey.currentState!.fullscreen();
        await _pumpUntil(tester, () => native.fullscreen);
        await tester.pump();
        native.onFullscreen = (value) =>
            value ? Future.value() : restored.future;
        if (detach) await tester.pumpWidget(const SizedBox());
        var closed = false;
        final closing = host.close().then((_) => closed = true);
        await tester.pump();
        expect(coreCloses, 0);
        expect(closed, isFalse);
        expect(native.fullscreen, isTrue);
        restored.complete();
        await _pumpUntil(tester, () => closed);
        await closing;
        expect(native.fullscreen, isFalse);
        expect(native.visible, isTrue);
        expect(coreCloses, 1);
        expect(fixture.notifications, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!restored.isCompleted) restored.complete();
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    });
  }

  testWidgets(
    'failed window show blocks core; retry only shows and preserves reader writes',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var coreCloses = 0;
      final host = await _readerHost(() => coreCloses++);
      final native = _NativeWindow();
      var failing = true;
      try {
        await fixture.mount(
          tester,
          pushed: false,
          registry: host.selections,
          windowCoordinator: native.coordinator,
        );
        fixture.readerKey.currentState!.fullscreen();
        await _pumpUntil(tester, () => native.fullscreen && native.visible);
        await tester.pump();
        native.onShow = () async {
          if (failing) throw StateError('native window show');
        };
        Object? failure;
        final closing = host.close().catchError((Object error) {
          failure = error;
        });
        await _pumpUntil(tester, () => failure != null);
        await closing;
        expect(failure.toString(), contains('native window show'));
        expect(coreCloses, 0);
        expect(native.fullscreen, isFalse);
        expect(native.visible, isFalse);
        final progress = fixture.history.progress.length;
        final durations = fixture.history.durations.length;
        native.events.clear();
        failing = false;
        var closed = false;
        final retry = host.close().then((_) => closed = true);
        await _pumpUntil(tester, () => closed);
        await retry;
        expect(native.events, ['show']);
        expect(coreCloses, 1);
        expect(fixture.history.progress, hasLength(progress));
        expect(fixture.history.durations, hasLength(durations));
        expect(fixture.notifications, 1);
        expect(tester.takeException(), isNull);
      } finally {
        failing = false;
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    },
  );

  testWidgets(
    'removing an old reader keeps newer reader fullscreen in the shared frame',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final native = _NativeWindow();
      final nextKey = GlobalKey<_TestReaderState>();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          windowCoordinator: native.coordinator,
        );
        final old = fixture.readerKey.currentState!;
        final oldRoute = ModalRoute.of(old.context)!;
        old.fullscreen();
        await _pumpUntil(tester, () => native.fullscreen && native.visible);
        unawaited(
          appNavigation.rootNavigatorKey.currentState!.push<void>(
            MaterialPageRoute(
              builder: (_) => Scaffold(
                body: _TestReader(
                  key: nextKey,
                  onClosed: () {},
                  windowCoordinator: native.coordinator,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(nextKey.currentState, isNotNull);
        native.events.clear();
        appNavigation.rootNavigatorKey.currentState!.removeRoute(oldRoute);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(fixture.readerKey.currentState, isNull);
        expect(native.fullscreen, isTrue);
        expect(native.events, isEmpty);
        expect(
          tester
              .widget<WindowFrameController>(find.byType(WindowFrameController))
              .isWindowFrameHidden,
          isTrue,
        );
        nextKey.currentState!.fullscreen();
        await _pumpUntil(tester, () => !native.fullscreen);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets(
    'window close restores fullscreen after a later reversible preparation fails',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final native = _NativeWindow();
      var failing = true;
      Future<void> otherPreparation() async {
        if (failing) throw StateError('other window preparation');
      }

      try {
        await fixture.mount(
          tester,
          pushed: false,
          windowCoordinator: native.coordinator,
          beforeReaderMount: (frame) => frame.addExitTask(otherPreparation),
        );
        fixture.readerKey.currentState!.fullscreen();
        await _pumpUntil(tester, () => native.fullscreen && native.visible);
        native.events.clear();
        fixture.closeWindow(tester);
        await _pumpUntil(
          tester,
          () => native.events.where((e) => e == 'fullscreen:true').isNotEmpty,
        );
        await tester.pump();
        expect(tester.takeException(), isA<StateError>());
        expect(
          native.events,
          containsAllInOrder(['fullscreen:false', 'fullscreen:true']),
        );
        expect(native.fullscreen, isTrue);
        expect(fixture.exits, 0);
        failing = false;
        fixture.closeWindow(tester);
        await _pumpUntil(tester, () => fixture.exits == 1);
        expect(native.fullscreen, isFalse);
        expect(native.visible, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets(
    'window release stays with original application after reader reparenting',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final oldRegistry = SelectionTaskRegistry();
      final newRegistry = SelectionTaskRegistry();
      final registries = ValueNotifier(oldRegistry);
      final native = _NativeWindow();
      final release = Completer<void>();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          registries: registries,
          windowCoordinator: native.coordinator,
        );
        fixture.readerKey.currentState!.fullscreen();
        await _pumpUntil(tester, () => native.fullscreen && native.visible);
        native.onFullscreen = (value) =>
            value ? Future.value() : release.future;
        registries.value = newRegistry;
        await tester.pump();
        var oldClosed = false;
        var newClosed = false;
        final oldClose = oldRegistry.closeAndWait().then(
          (_) => oldClosed = true,
        );
        final newClose = newRegistry.closeAndWait().then(
          (_) => newClosed = true,
        );
        await tester.pump();
        expect(oldClosed, isFalse);
        expect(newClosed, isTrue);
        release.complete();
        await _pumpUntil(tester, () => oldClosed);
        await Future.wait([oldClose, newClose]);
        expect(native.fullscreen, isFalse);
        expect(tester.takeException(), isNull);
      } finally {
        if (!release.isCompleted) release.complete();
        await fixture.dispose(tester);
        registries.dispose();
      }
    },
  );

  for (final detach in [false, true]) {
    testWidgets(
      'host waits for native volume acknowledgement; detached=$detach',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        var coreCloses = 0;
        final host = await _readerHost(() => coreCloses++);
        final cancellation = Completer<void>();
        final leases = <_VolumeLease>[];
        try {
          await fixture.mount(
            tester,
            pushed: false,
            withWindow: false,
            registry: host.selections,
            volumeConnect: (send) {
              final lease = _VolumeLease(
                send,
                release: () => cancellation.future,
              );
              leases.add(lease);
              return lease;
            },
          );
          expect(leases, hasLength(1));
          final reader = fixture.readerKey.currentState!;
          if (detach) await tester.pumpWidget(const SizedBox());
          var closed = false;
          final closing = host.close().then((_) => closed = true);
          leases.single.send(2);
          await tester.pump();
          expect(reader.page, 1);
          expect(coreCloses, 0);
          expect(closed, isFalse);
          expect(leases.single.closes, 1);
          cancellation.complete();
          await _pumpUntil(tester, () => closed);
          await closing;
          expect(coreCloses, 1);
          expect(fixture.notifications, 1);
          await host.close();
          expect(leases.single.closes, 1);
          expect(tester.takeException(), isNull);
        } finally {
          if (!cancellation.isCompleted) cancellation.complete();
          await fixture.dispose(tester);
          await host.sync.closeAndWait();
        }
      },
    );
  }

  testWidgets(
    'failed native release blocks host and retry does not replay reader saves',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var coreCloses = 0;
      final host = await _readerHost(() => coreCloses++);
      final error = StateError('native volume release');
      var failing = true;
      final leases = <_VolumeLease>[];
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
          volumeConnect: (send) {
            final lease = _VolumeLease(
              send,
              release: () async {
                if (failing) throw error;
              },
            );
            leases.add(lease);
            return lease;
          },
        );
        fixture.readerKey.currentState!.toPage(2, animated: false);
        Object? failure;
        final closing = host.close().catchError((Object e) {
          failure = e;
        });
        await _pumpUntil(tester, () => failure != null);
        await closing;
        expect(failure.toString(), contains('native volume release'));
        expect(coreCloses, 0);
        expect(leases.single.closes, 1);
        final progressWrites = fixture.history.progress.length;
        final durationWrites = fixture.history.durations.length;
        expect(fixture.notifications, 1);
        failing = false;
        var closed = false;
        final retry = host.close().then((_) => closed = true);
        await _pumpUntil(tester, () => closed);
        await retry;
        expect(coreCloses, 1);
        expect(leases.single.closes, 2);
        expect(fixture.history.progress, hasLength(progressWrites));
        expect(fixture.history.durations, hasLength(durationWrites));
        expect(fixture.notifications, 1);
        expect(tester.takeException(), isNull);
      } finally {
        failing = false;
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    },
  );

  testWidgets(
    'covered and background readers release volume and reject retired input',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final leases = <_VolumeLease>[];
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          volumeConnect: (send) {
            final lease = _VolumeLease(send);
            leases.add(lease);
            return lease;
          },
        );
        final reader = fixture.readerKey.currentState!;
        expect(leases, hasLength(1));
        unawaited(
          appNavigation.rootNavigatorKey.currentState!.push<void>(
            MaterialPageRoute(
              builder: (_) => const Scaffold(body: Text('Cover reader')),
            ),
          ),
        );
        leases.first.send(2);
        expect(reader.page, 1);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(leases.first.closes, 1);
        leases.first.send(2);
        expect(reader.page, 1);
        appNavigation.rootNavigatorKey.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(leases, hasLength(2));
        reader.didChangeAppLifecycleState(AppLifecycleState.inactive);
        leases.last.send(2);
        await tester.pump();
        expect(leases.last.closes, 1);
        expect(reader.page, 1);
        reader.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump();
        expect(leases, hasLength(3));
        leases.first.send(2);
        expect(reader.page, 1);
        leases.last.send(2);
        expect(reader.page, 2);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets(
    'migrated reader keeps pending volume release in its original host',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final oldRegistry = SelectionTaskRegistry();
      final newRegistry = SelectionTaskRegistry();
      final registries = ValueNotifier(oldRegistry);
      final cancellation = Completer<void>();
      final leases = <_VolumeLease>[];
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registries: registries,
          volumeConnect: (send) {
            final lease = _VolumeLease(
              send,
              release: () => cancellation.future,
            );
            leases.add(lease);
            return lease;
          },
        );
        registries.value = newRegistry;
        await tester.pump();
        var oldClosed = false;
        var newClosed = false;
        final oldClose = oldRegistry.closeAndWait().then(
          (_) => oldClosed = true,
        );
        final newClose = newRegistry.closeAndWait().then(
          (_) => newClosed = true,
        );
        await tester.pump();
        expect(oldClosed, isFalse);
        expect(newClosed, isTrue);
        expect(leases, hasLength(1));
        expect(leases.single.closes, 1);
        cancellation.complete();
        await _pumpUntil(tester, () => oldClosed);
        await Future.wait([oldClose, newClose]);
        expect(tester.takeException(), isNull);
      } finally {
        if (!cancellation.isCompleted) cancellation.complete();
        await fixture.dispose(tester);
        registries.dispose();
      }
    },
  );

  testWidgets(
    'window waits for volume release and restores input after another prepare failure',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final cancellation = Completer<void>();
      final leases = <_VolumeLease>[];
      var otherFailing = true;
      Future<void> otherPreparation() async {
        if (otherFailing) throw StateError('other prepare');
      }

      try {
        await fixture.mount(
          tester,
          pushed: false,
          beforeReaderMount: (frame) => frame.addExitTask(otherPreparation),
          volumeConnect: (send) {
            final lease = _VolumeLease(
              send,
              release: leases.isEmpty ? () => cancellation.future : null,
            );
            leases.add(lease);
            return lease;
          },
        );
        final reader = fixture.readerKey.currentState!;
        fixture.closeWindow(tester);
        await tester.pump();
        expect(fixture.exits, 0);
        leases.first.send(2);
        expect(reader.page, 1);
        cancellation.complete();
        await _pumpUntil(tester, () => leases.length == 2);
        expect(tester.takeException(), isA<StateError>());
        await tester.pump();
        expect(fixture.exits, 0);
        expect(reader.controller.isDisposed, isFalse);
        leases.last.send(2);
        expect(reader.page, 2);
        otherFailing = false;
        fixture.closeWindow(tester);
        await _pumpUntil(tester, () => fixture.exits == 1);
        expect(leases.last.closes, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!cancellation.isCompleted) cancellation.complete();
        await fixture.dispose(tester);
      }
    },
  );

  for (final detach in [false, true]) {
    testWidgets('application owns no-window reader saves; detached=$detach', (
      tester,
    ) async {
      final fixture = await _ReaderFixture.create(tester);
      var coreCloses = 0;
      final host = await _readerHost(() => coreCloses++);
      final progress = Completer<void>();
      final duration = Completer<void>();
      final replacement = _ControlledHistory();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
        );
        final reader = fixture.readerKey.currentState!;
        fixture.history.onProgress = (_) => progress.future;
        fixture.history.onDuration = (_) => duration.future;
        reader.toPage(2, animated: false);
        reader.autoReading.start();
        // A later global manager must not receive this session's final writes.
        await _replaceHistory(tester, replacement);
        if (detach) await tester.pumpWidget(const SizedBox());
        var closed = false;
        final closing = host.close().then((_) => closed = true);
        expect(reader.controller.isDisposed, isTrue);
        expect(reader.toNextPage(), isFalse);
        expect(reader.imageWork.start(), isNull);
        await tester.pump();
        expect(coreCloses, 0);
        expect(closed, isFalse);
        expect(fixture.history.progress.last.page, 2);
        expect(fixture.history.durations, isNotEmpty);
        expect(replacement.progress, isEmpty);
        expect(replacement.durations, isEmpty);
        progress.complete();
        await tester.pump();
        expect(coreCloses, 0);
        duration.complete();
        await _pumpUntil(tester, () => closed);
        await closing;
        expect(coreCloses, 1);
        expect(fixture.notifications, 1);
        // Rebuild a still-mounted closed reader, including a new images host.
        if (!detach) {
          reader.mode = ReaderMode.continuousTopToBottom;
          tester.element(find.byType(_TestReader)).markNeedsBuild();
          await tester.pump();
          expect(reader.controller.isDisposed, isTrue);
        }
        await host.close();
        expect(fixture.notifications, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!progress.isCompleted) progress.complete();
        if (!duration.isCompleted) duration.complete();
        await _replaceHistory(tester, fixture.history, images: fixture.images);
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    });
  }

  for (final earlyFinalClose in [false, true]) {
    testWidgets(
      'window preparation and application share reader close; early final=$earlyFinalClose',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        var closes = 0;
        final host = await _readerHost(() => closes++);
        final saving = Completer<void>();
        try {
          await fixture.mount(
            tester,
            pushed: false,
            registry: host.selections,
            finalize: (drain) => host.close(drain: drain),
          );
          final reader = fixture.readerKey.currentState!;
          fixture.history.onProgress = (_) => saving.future;
          reader.toPage(2, animated: false);
          fixture.closeWindow(tester);
          await tester.pump();
          expect(closes, 0);
          expect(fixture.exits, 0);
          expect(reader.controller.isDisposed, isFalse);
          Future<void>? earlyClose;
          if (earlyFinalClose) {
            earlyClose = host.close();
            expect(reader.controller.isDisposed, isTrue);
            await tester.pump();
            expect(closes, 0);
          }
          saving.complete();
          await _pumpUntil(tester, () => fixture.exits == 1);
          await earlyClose;
          expect(closes, 1);
          expect(reader.controller.isDisposed, isTrue);
          expect(fixture.notifications, 1);
          expect(tester.takeException(), isNull);
        } finally {
          if (!saving.isCompleted) saving.complete();
          await fixture.dispose(tester);
          await host.sync.closeAndWait();
        }
      },
    );
  }

  testWidgets(
    'application waits for real reader setting persistence after removal',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var closes = 0;
      final host = await _readerHost(() => closes++);
      final release = Completer<void>();
      Future<void>? exclusive;
      try {
        appdata.settings['readerBrightnessEnabled'] = true;
        appdata.settings['readerBrightness'] = 50;
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
        );
        exclusive = AppDataOperations.instance.run(() => release.future);
        _commitDimmer(tester, 20);
        await tester.pump();
        expect(appdata.settings['readerBrightness'], 50);
        await tester.pumpWidget(const SizedBox());
        var closed = false;
        final closing = host.close().then((_) => closed = true);
        await tester.pump();
        expect(closes, 0);
        expect(closed, isFalse);
        release.complete();
        await _pumpUntil(tester, () => closed);
        await closing;
        expect(closes, 1);
        expect(appdata.settings['readerBrightness'], 20);
        final stored =
            jsonDecode(
                  File(
                    '${fixture.directory.path}/appdata.json',
                  ).readAsStringSync(),
                )
                as Map;
        expect((stored['settings'] as Map)['readerBrightness'], 20);
        expect(tester.takeException(), isNull);
      } finally {
        if (!release.isCompleted) release.complete();
        if (exclusive != null) await exclusive;
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    },
  );

  testWidgets(
    'initial read-later write belongs to original host before child binding',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var closes = 0;
      final host = await _readerHost(() => closes++);
      final reading = Completer<void>();
      final favorites = _favoritesOwner! as _Favorites;
      favorites.reading = reading.future;
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
        );
        expect(favorites.reads, 1);
        await tester.pumpWidget(const SizedBox());
        var closed = false;
        final closing = host.close().then((_) => closed = true);
        await tester.pump();
        expect(closed, isFalse);
        expect(closes, 0);
        reading.complete();
        await _pumpUntil(tester, () => closed);
        await closing;
        expect(closes, 1);
        expect(favorites.reads, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!reading.isCompleted) reading.complete();
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    },
  );

  testWidgets(
    'host retries retain uncertain duration failure without replaying the period',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var closes = 0;
      final host = await _readerHost(() => closes++);
      final cause = StateError('uncertain duration');
      final error = PersistenceFailure(
        stackTrace: StackTrace.current,
        cause: cause,
        commitState: PersistenceCommitState.unknown,
      );
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
        );
        fixture.history.onDuration = (_) async => throw error;
        ApplicationCloseFailure? first;
        for (var attempt = 0; attempt < 2; attempt++) {
          ApplicationCloseFailure? failure;
          var settled = false;
          final closing = host
              .close()
              .catchError((Object error) {
                failure = error as ApplicationCloseFailure;
              })
              .whenComplete(() => settled = true);
          await _pumpUntil(tester, () => settled);
          await closing;
          expect(failure, isNotNull);
          if (first == null) {
            first = failure;
          } else {
            final firstSelection =
                first.failures.first.error as SelectionCleanupFailure;
            final nextSelection =
                failure!.failures.first.error as SelectionCleanupFailure;
            expect(
              (nextSelection.failures.single
                      as ({Object error, StackTrace stack}))
                  .error,
              same(
                (firstSelection.failures.single
                        as ({Object error, StackTrace stack}))
                    .error,
              ),
            );
          }
          expect(fixture.history.durations.length, 1);
          expect(closes, 0);
        }
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    },
  );

  testWidgets(
    'closed application refuses a newly mounted reader before initialization work',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final registry = SelectionTaskRegistry();
      await registry.closeAndWait();
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: registry,
          expectContent: false,
          volumeConnect: (_) =>
              throw StateError('closed host must not activate volume'),
        );
        final reader = fixture.readerKey.currentState!;
        expect(reader.controller.isDisposed, isTrue);
        expect(reader.images, isNull);
        expect(reader.imageWork.start(), isNull);
        expect((_favoritesOwner! as _Favorites).reads, 0);
        expect(fixture.history.progress, isEmpty);
        expect(fixture.history.durations, isEmpty);
        expect(fixture.notifications, 0);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
  );

  testWidgets('reparented reader remains owned by its original application', (
    tester,
  ) async {
    final fixture = await _ReaderFixture.create(tester);
    final first = SelectionTaskRegistry();
    final second = SelectionTaskRegistry();
    final registries = ValueNotifier(first);
    final saving = Completer<void>();
    try {
      await fixture.mount(
        tester,
        pushed: false,
        withWindow: false,
        registries: registries,
      );
      final reader = fixture.readerKey.currentState!;
      fixture.history.onProgress = (_) => saving.future;
      reader.toPage(2, animated: false);
      registries.value = second;
      await tester.pump();
      expect(fixture.readerKey.currentState, same(reader));
      expect(reader.controller.isDisposed, isTrue);
      await second.closeAndWait();
      var closed = false;
      final closing = first.closeAndWait().then((_) => closed = true);
      await tester.pump();
      expect(closed, isFalse);
      saving.complete();
      await _pumpUntil(tester, () => closed);
      await closing;
      expect(fixture.notifications, 1);
      expect(tester.takeException(), isNull);
    } finally {
      if (!saving.isCompleted) saving.complete();
      await fixture.dispose(tester);
      registries.dispose();
    }
  });

  testWidgets(
    'consumed reader image failure still blocks original core close',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      var closes = 0;
      final host = await _readerHost(() => closes++);
      final error = StateError('late reader image cleanup');
      final stack = StackTrace.fromString('original reader task stack');
      try {
        await fixture.mount(
          tester,
          pushed: false,
          withWindow: false,
          registry: host.selections,
        );
        final reader = fixture.readerKey.currentState!;
        final task = reader.imageWork.start()!;
        task.recordFailure(error, stack);
        task.finish();
        final reported = expectLater(
          reader.imageWork.prepareForExit(),
          throwsA(isA<ImageWorkFailure>()),
        );
        await tester.pump();
        await reported;
        await tester.pumpWidget(const SizedBox());
        for (var attempt = 0; attempt < 2; attempt++) {
          ApplicationCloseFailure? failure;
          var settled = false;
          final closing = host
              .close()
              .catchError((Object error) {
                failure = error as ApplicationCloseFailure;
              })
              .whenComplete(() => settled = true);
          await _pumpUntil(tester, () => settled);
          await closing;
          final selection =
              failure!.failures
                      .firstWhere((item) => item.owner == 'selection tasks')
                      .error
                  as SelectionCleanupFailure;
          final original =
              selection.failures
                      .whereType<({Object error, StackTrace stack})>()
                      .where((entry) => entry.error is ImageWorkFailure)
                      .single
                      .error
                  as ImageWorkFailure;
          expect(original.failures, [(error: error, stack: stack)]);
          expect(closes, 0);
        }
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
        await host.sync.closeAndWait();
      }
    },
  );

  for (final detach in [false, true]) {
    testWidgets(
      'real reader dimming previews while saving and blocks ${detach ? 'window after removal' : 'back'}',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final release = Completer<void>();
        Future<void>? exclusive;
        try {
          appdata.settings['readerBrightnessEnabled'] = true;
          appdata.settings['readerBrightness'] = 50;
          appdata.settings['disableSyncFields'] = '';
          await fixture.mount(tester, pushed: true);
          final reader = fixture.readerKey.currentState!;
          exclusive = AppDataOperations.instance.run(() => release.future);
          _commitDimmer(tester, 20);
          await tester.pump();
          expect(appdata.settings['readerBrightness'], 50);
          expect(
            tester
                .widget<ReaderBrightnessOverlay>(
                  find.byType(ReaderBrightnessOverlay),
                )
                .brightness,
            20,
          );
          if (detach) {
            appNavigation.rootNavigatorKey.currentState!.pop();
            await tester.pumpAndSettle();
            expect(fixture.readerKey.currentState, isNull);
            fixture.closeWindow(tester);
          } else {
            await appNavigation.rootNavigatorKey.currentState!.maybePop();
          }
          await tester.pump();
          expect(fixture.exits, 0);
          if (!detach) expect(fixture.readerKey.currentState, same(reader));
          release.complete();
          var saved = false;
          final saving = Future.wait([
            exclusive,
            appdata.saveData(false),
          ]).then((_) => saved = true);
          await _pumpUntil(tester, () => saved);
          await saving;
          await tester.pumpAndSettle();
          expect(appdata.settings['readerBrightness'], 20);
          expect(fixture.readerKey.currentState, isNull);
          expect(fixture.exits, detach ? 1 : 0);
          expect(tester.takeException(), isNull);
        } finally {
          if (!release.isCompleted) release.complete();
          if (exclusive != null) {
            var drained = false;
            final draining = Future.wait([
              exclusive,
              appdata.saveData(false),
            ]).then((_) => drained = true);
            await _pumpUntil(tester, () => drained);
            await draining;
          }
          await fixture.dispose(tester);
        }
      },
      skip: !Platform.isWindows,
    );
  }

  for (final detach in [false, true]) {
    testWidgets(
      'favorite write blocks ${detach ? 'window after forced unmount' : 'reader back'} until real completion',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final pending = Completer<void>();
        final favorites = _favoritesOwner! as _Favorites;
        favorites.reading = pending.future;
        try {
          await fixture.mount(tester, pushed: true);
          expect(favorites.reads, 1);
          if (detach) {
            appNavigation.rootNavigatorKey.currentState!.pop();
            await tester.pumpAndSettle();
            fixture.closeWindow(tester);
            await tester.pump();
            expect(fixture.exits, 0);
          } else {
            unawaited(appNavigation.rootNavigatorKey.currentState!.maybePop());
            await tester.pump(const Duration(milliseconds: 400));
            expect(fixture.readerKey.currentState, isNotNull);
          }
          pending.complete();
          await _pumpUntil(
            tester,
            () => detach
                ? fixture.exits == 1
                : fixture.readerKey.currentState == null,
          );
          expect(tester.takeException(), isNull);
        } finally {
          if (!pending.isCompleted) pending.complete();
          await fixture.dispose(tester);
        }
      },
    );
  }

  for (final nativeFrame in [false, true]) {
    for (final detachReader in [false, true]) {
      testWidgets(
        'visible paged image ${nativeFrame ? 'native frame' : 'file read'} blocks ${detachReader ? 'window exit after forced unmount' : 'reader back'}',
        (tester) async {
          final fixture = await _ReaderFixture.create(tester);
          final native = _NativeFrameGate();
          final read = _LocalReadGate(
            File('${LocalManager().path}/book/one/1.png'),
          );
          final previousIO = IOOverrides.current;
          try {
            appdata.settings['preloadImageCount'] = 0;
            if (nativeFrame) {
              binding.nativeGate = native;
            } else {
              IOOverrides.global = read;
            }
            await fixture.mount(tester, pushed: true, waitForImage: false);
            await _pumpUntil(
              tester,
              () => nativeFrame ? native.pendingFrames > 0 : read.reads > 0,
            );
            final reader = fixture.readerKey.currentState!;
            final originalWork = reader.imageWork;
            final gallery = tester.widget<ReaderGalleryView>(
              find.byType(ReaderGalleryView),
            );
            expect(gallery.imageWork, same(originalWork));
            final photoFinder = find.byWidgetPredicate(
              (widget) =>
                  widget is ComicImage &&
                  widget.image is ReaderDisplayImageProvider,
            );
            expect(photoFinder, findsWidgets);
            final photo = tester.widget<ComicImage>(photoFinder.first);
            expect(
              (photo.image as ReaderDisplayImageProvider).work,
              same(originalWork),
            );
            final photoElement = tester.element(photoFinder.first);
            expect(_paintedImages(photoFinder.first), findsNothing);

            if (detachReader) {
              appNavigation.rootNavigatorKey.currentState!.removeRoute(
                ModalRoute.of(reader.context)!,
              );
              await tester.pumpAndSettle();
              expect(reader.mounted, isFalse);
              expect(photoElement.mounted, isFalse);
              fixture.closeWindow(tester);
            } else {
              unawaited(reader.requestExit());
            }
            await tester.pump(const Duration(seconds: 3));
            expect(originalWork.start(), isNull);
            expect(fixture.notifications, 0);
            expect(fixture.exits, 0);
            if (!detachReader) {
              expect(fixture.readerKey.currentState, same(reader));
              expect(tester.element(photoFinder.first), same(photoElement));
              expect(find.text('Saving...'), findsOneWidget);
              expect(_paintedImages(photoFinder.first), findsNothing);
            }
            if (nativeFrame) {
              expect(native.codecs, isNotEmpty);
              expect(
                native.codecs.every((codec) => codec.disposals == 0),
                isTrue,
              );
              expect(
                native.frames.every((frame) => !frame.image.debugDisposed),
                isTrue,
              );
            } else {
              expect(read.reads, 1);
              expect(read.completedReads, 0);
            }

            native.release();
            read.release();
            await _pumpUntil(tester, () => fixture.notifications > 0);
            await tester.pumpAndSettle();
            expect(fixture.readerKey.currentState, isNull);
            expect(find.text('Library home'), findsOneWidget);
            expect(fixture.exits, detachReader ? 1 : 0);
            expect(reader.imageWork, same(originalWork));
            if (nativeFrame) {
              expect(native.frames, isNotEmpty);
              expect(
                native.frames.every((frame) => frame.image.debugDisposed),
                isTrue,
              );
              expect(
                native.codecs.every((codec) => codec.disposals == 1),
                isTrue,
              );
            } else {
              expect(read.completedReads, 1);
            }
            expect(tester.takeException(), isNull);
          } finally {
            native.release();
            read.release();
            binding.nativeGate = null;
            IOOverrides.global = previousIO;
            await fixture.dispose(tester);
            binding.imageCache.clear();
            binding.imageCache.clearLiveImages();
            await tester.pump();
          }
        },
        skip: !Platform.isWindows,
      );
    }
  }

  for (final continuous in [false, true]) {
    testWidgets(
      'mounted ${continuous ? 'continuous ComicImage' : 'paged ComicImage'} resumes after later window exit failure',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final native = _NativeFrameGate();
        final laterService = Completer<void>();
        var laterCalls = 0;
        try {
          appdata.settings['preloadImageCount'] = 0;
          if (continuous) {
            appdata.settings['readerMode'] =
                ReaderMode.continuousTopToBottom.key;
          }
          binding.nativeGate = native;
          await fixture.mount(
            tester,
            pushed: false,
            waitForImage: false,
            beforeReaderMount: (frame) => frame.addExitTask(() async {
              if (++laterCalls == 1) await laterService.future;
            }),
          );
          await _pumpUntil(tester, () => native.pendingFrames > 0);
          final reader = fixture.readerKey.currentState!;
          final originalWork = reader.imageWork;
          final consumerFinder = find.byType(ComicImage).first;
          final consumer = tester.element(consumerFinder);
          final provider = tester.widget<ComicImage>(consumerFinder).image;
          expect(
            (provider as ReaderDisplayImageProvider).work,
            same(originalWork),
          );
          if (continuous) {
            expect(
              tester
                  .widget<ReaderContinuousView>(
                    find.byType(ReaderContinuousView),
                  )
                  .imageWork,
              same(originalWork),
            );
          } else {
            expect(
              tester
                  .widget<ReaderGalleryView>(find.byType(ReaderGalleryView))
                  .imageWork,
              same(originalWork),
            );
          }
          expect(_paintedImages(consumerFinder), findsNothing);
          fixture.closeWindow(tester);
          await tester.pump(const Duration(seconds: 3));
          expect(laterCalls, 0);
          expect(fixture.notifications, 0);
          expect(fixture.exits, 0);
          expect(originalWork.start(), isNull);
          expect(tester.element(consumerFinder), same(consumer));

          // The original native request must drain before the later service.
          // No new request may start until that service's failure releases hold.
          binding.nativeGate = null;
          native.release();
          await _pumpUntil(tester, () => laterCalls == 1);
          expect(native.frames, isNotEmpty);
          expect(
            native.frames.every((frame) => frame.image.debugDisposed),
            isTrue,
          );
          expect(native.codecs.every((codec) => codec.disposals == 1), isTrue);
          expect(_paintedImages(consumerFinder), findsNothing);
          expect(tester.element(consumerFinder), same(consumer));
          expect(originalWork.start(), isNull);
          laterService.completeError(
            StateError('later visible reader failure'),
          );
          await tester.pump();
          expect(tester.takeException(), isA<StateError>());
          await _pumpUntil(
            tester,
            () => _paintedImages(consumerFinder).evaluate().isNotEmpty,
          );
          expect(fixture.readerKey.currentState, same(reader));
          expect(tester.element(consumerFinder), same(consumer));
          expect(reader.imageWork, same(originalWork));
          expect(fixture.exits, 0);
          expect(find.text('Closing...'), findsNothing);
          expect(_paintedImages(consumerFinder), findsWidgets);
          fixture.closeWindow(tester);
          await tester.pumpAndSettle();
          expect(laterCalls, 2);
          expect(fixture.exits, 1);
          expect(tester.takeException(), isNull);
        } finally {
          binding.nativeGate = null;
          native.release();
          if (!laterService.isCompleted) laterService.complete();
          await fixture.dispose(tester);
          binding.imageCache.clear();
          binding.imageCache.clearLiveImages();
          await tester.pump();
        }
      },
      skip: !Platform.isWindows,
    );
  }

  for (final detachReader in [false, true]) {
    testWidgets(
      'prefetch cleanup blocks ${detachReader ? 'window exit after forced unmount' : 'reader back'}',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final release = Completer<void>();
        var cancelled = false;
        final source = StreamController<ImageDownloadProgress>(
          onCancel: () {
            cancelled = true;
            return release.future;
          },
        );
        ReaderImageDownloads? downloads;
        try {
          await fixture.mount(tester, pushed: true);
          final reader = fixture.readerKey.currentState!;
          expect(
            tester
                .widget<ReaderGalleryView>(find.byType(ReaderGalleryView))
                .imageWork,
            same(reader.imageWork),
          );
          downloads = ReaderImageDownloads(
            work: reader.imageWork,
            loader: (_, _, _, _) => source.stream,
          );
          downloads.preload('owned-prefetch', null, 'book', 'one');
          await tester.pump();
          if (detachReader) {
            appNavigation.rootNavigatorKey.currentState!.removeRoute(
              ModalRoute.of(reader.context)!,
            );
            await tester.pumpAndSettle();
            expect(reader.mounted, isFalse);
            fixture.closeWindow(tester);
          } else {
            unawaited(reader.requestExit());
          }
          await tester.pump(const Duration(seconds: 3));
          expect(cancelled, isTrue);
          expect(fixture.notifications, 0);
          expect(fixture.exits, 0);
          if (!detachReader) {
            expect(fixture.readerKey.currentState, same(reader));
          }
          release.complete();
          await tester.pumpAndSettle();
          expect(fixture.notifications, greaterThan(0));
          expect(fixture.exits, detachReader ? 1 : 0);
          expect(find.text('Library home'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          if (!release.isCompleted) release.complete();
          final disposing = downloads?.dispose();
          await tester.pump();
          // Drain controller futures outside fake async before the next widget
          // pump. A controller never listened to has no close event to await.
          await tester.runAsync(() async {
            await disposing;
            if (cancelled) {
              await source.close();
            } else {
              unawaited(source.close());
            }
          });
          await fixture.dispose(tester);
        }
      },
      skip: !Platform.isWindows,
    );
  }

  testWidgets(
    'reader back joins layout cleanup after its cancelled result has returned',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final probe = _LayoutProbeGate();
      try {
        await fixture.mount(tester, pushed: true);
        final reader = fixture.readerKey.currentState!;
        reader.layoutProbe = probe;
        final originalLayout = appdata.settings.comicLayout('book', 'local');
        final originalMode = reader.mode;
        var resultReturned = false;
        final detecting = reader
            .detectLayout(force: true)
            .then((_) => resultReturned = true);
        expect(probe.started, isTrue);

        // Model the probe's bounded presentation result. Its real worker and
        // cancellation lifetime remains pending after this result returns.
        probe.cancel();
        await tester.pump();
        expect(resultReturned, isTrue);
        expect(reader.isDetectingLayout, isFalse);
        expect(reader.settingsSaves, 0);
        unawaited(reader.requestExit());
        await tester.pump(const Duration(seconds: 3));
        expect(fixture.readerKey.currentState, same(reader));
        expect(find.text('Saving...'), findsOneWidget);
        expect(fixture.notifications, 0);
        expect(fixture.exits, 0);
        expect(reader.mode, originalMode);
        expect(appdata.settings.comicLayout('book', 'local'), originalLayout);

        probe.finish();
        await tester.pumpAndSettle();
        await detecting;
        expect(fixture.readerKey.currentState, isNull);
        expect(find.text('Library home'), findsOneWidget);
        expect(fixture.notifications, greaterThan(0));
        expect(fixture.exits, 0);
        expect(reader.settingsSaves, 0);
        expect(tester.takeException(), isNull);
      } finally {
        probe.finish();
        await tester.pump();
        await fixture.dispose(tester);
      }
    },
    skip: !Platform.isWindows,
  );

  for (final detachReader in [false, true]) {
    testWidgets(
      'window waits for layout settings save ${detachReader ? 'handed off by an unmounted reader' : 'in its root reader'}',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final probe = _LayoutProbeGate();
        final saving = Completer<void>();
        try {
          await fixture.mount(tester, pushed: detachReader);
          final reader = fixture.readerKey.currentState!;
          reader.layoutProbe = probe;
          reader.onSaveSettings = () => saving.future;
          appdata.settings['autoReaderMode'] = true;
          appdata.settings['longStripReaderMode'] =
              ReaderMode.continuousTopToBottom.key;
          final originalMode = reader.mode;
          var resultReturned = false;
          final detecting = reader
              .detectLayout(force: true)
              .then((_) => resultReturned = true);
          probe.finish(ComicLayout.longStrip);
          await tester.pump();
          expect(reader.settingsSaves, 1);
          expect(resultReturned, isFalse);
          expect(reader.mode, originalMode);

          if (detachReader) {
            appNavigation.rootNavigatorKey.currentState!.removeRoute(
              ModalRoute.of(reader.context)!,
            );
            await tester.pumpAndSettle();
            expect(fixture.readerKey.currentState, isNull);
            expect(reader.mounted, isFalse);
          }
          fixture.closeWindow(tester);
          await tester.pump(const Duration(seconds: 3));
          expect(resultReturned, isTrue);
          expect(reader.imageWork.start(), isNull);
          expect(fixture.notifications, 0);
          expect(fixture.exits, 0);
          expect(find.text('Closing...'), findsOneWidget);
          if (detachReader) {
            expect(find.text('Library home'), findsOneWidget);
          } else {
            expect(fixture.readerKey.currentState, same(reader));
          }

          saving.complete();
          await tester.pumpAndSettle();
          await detecting;
          expect(fixture.notifications, 1);
          expect(fixture.exits, 1);
          expect(reader.settingsSaves, 1);
          expect(reader.mode, originalMode);
          expect(find.textContaining('Switched to'), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          probe.finish();
          if (!saving.isCompleted) saving.complete();
          await tester.pump();
          await fixture.dispose(tester);
        }
      },
      skip: !Platform.isWindows,
    );
  }

  for (final windowClose in [false, true]) {
    testWidgets(
      'reader ${windowClose ? 'window close' : 'back'} waits for a cancelled original image read',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final rawRead = Completer<Uint8List>();
        ReaderImageExporter? exporter;
        try {
          await fixture.mount(tester, pushed: true);
          final reader = fixture.readerKey.currentState!;
          var reads = 0;
          var delivered = 0;
          final errors = <Object>[];
          exporter = _exporter(
            reader,
            read: (_) {
              reads++;
              return rawRead.future;
            },
            save: (_) => delivered++,
            onError: (error, _) => errors.add(error),
          );
          final exporting = exporter.export(sharing: false);
          await tester.pump();
          expect(reads, 1);

          if (windowClose) {
            fixture.closeWindow(tester);
          } else {
            unawaited(reader.requestExit());
          }
          expect(reader.imageWork.start(), isNull);
          await tester.pump(const Duration(seconds: 3));
          expect(fixture.readerKey.currentState, same(reader));
          expect(find.text('Saving...'), findsOneWidget);
          expect(fixture.notifications, 0);
          expect(fixture.exits, 0);
          expect(delivered, 0);

          rawRead.complete(Uint8List.fromList([1, 2, 3]));
          await tester.pumpAndSettle();
          await exporting;
          expect(fixture.readerKey.currentState, isNull);
          expect(find.text('Library home'), findsOneWidget);
          expect(delivered, 0);
          expect(errors, isEmpty);
          // Route teardown can submit another progress revision after prepare.
          expect(fixture.notifications, greaterThan(0));
          expect(fixture.exits, 0);
          expect(tester.takeException(), isNull);
        } finally {
          if (!rawRead.isCompleted) rawRead.complete(Uint8List(0));
          await tester.pump();
          await exporter?.dispose();
          await fixture.dispose(tester);
        }
      },
      skip: !Platform.isWindows,
    );
  }

  testWidgets(
    'root reader waits for platform delivery and admits new exports after later exit failure',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = Completer<void>();
      ReaderImageExporter? exporter;
      var laterCalls = 0;
      try {
        await fixture.mount(
          tester,
          pushed: false,
          beforeReaderMount: (frame) => frame.addExitTask(() async {
            if (++laterCalls == 1) throw StateError('later service failure');
          }),
        );
        final reader = fixture.readerKey.currentState!;
        var deliveries = 0;
        final errors = <Object>[];
        exporter = _exporter(
          reader,
          save: (_) async {
            if (++deliveries == 1) await platform.future;
          },
          onError: (error, _) => errors.add(error),
        );
        final exporting = exporter.export(sharing: false);
        await tester.pump();
        expect(deliveries, 1);
        fixture.closeWindow(tester);
        expect(reader.imageWork.start(), isNull);
        await tester.pump(const Duration(seconds: 3));
        expect(laterCalls, 0);
        expect(fixture.notifications, 0);
        expect(fixture.exits, 0);
        expect(fixture.readerKey.currentState, same(reader));

        platform.complete();
        await tester.pump();
        await exporting;
        expect(tester.takeException(), isA<StateError>());
        expect(laterCalls, 1);
        expect(fixture.exits, 0);
        expect(fixture.readerKey.currentState, same(reader));
        final admitted = reader.imageWork.start();
        expect(admitted, isNotNull);
        admitted!.finish();

        final retry = exporter.export(sharing: false);
        await tester.pump();
        await retry;
        expect(deliveries, 2);
        expect(errors, isEmpty);
        fixture.closeWindow(tester);
        await tester.pumpAndSettle();
        expect(laterCalls, 2);
        expect(fixture.exits, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!platform.isCompleted) platform.complete();
        await tester.pump();
        await exporter?.dispose();
        await fixture.dispose(tester);
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'disposed reader retains pending platform delivery until final host exit',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final platform = Completer<void>();
      ReaderImageExporter? exporter;
      try {
        await fixture.mount(tester, pushed: true);
        final reader = fixture.readerKey.currentState!;
        var deliveries = 0;
        exporter = _exporter(
          reader,
          save: (_) {
            deliveries++;
            return platform.future;
          },
        );
        final exporting = exporter.export(sharing: false);
        await tester.pump();
        expect(deliveries, 1);

        appNavigation.rootNavigatorKey.currentState!.removeRoute(
          ModalRoute.of(reader.context)!,
        );
        await tester.pumpAndSettle();
        expect(fixture.readerKey.currentState, isNull);
        expect(reader.mounted, isFalse);
        expect(reader.imageWork.start(), isNull);
        fixture.closeWindow(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(find.text('Library home'), findsOneWidget);
        expect(fixture.notifications, 0);
        expect(fixture.exits, 0);

        platform.complete();
        await tester.pumpAndSettle();
        await exporting;
        expect(fixture.notifications, 1);
        expect(fixture.exits, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!platform.isCompleted) platform.complete();
        await tester.pump();
        await exporter?.dispose();
        await fixture.dispose(tester);
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'reader toolbar retains a failed save, then saves newer progress before pop',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: true);
        final reader = fixture.readerKey.currentState!;
        final saving = Completer<void>();
        fixture.history.onProgress = (_) => saving.future;
        reader.setPage(2);
        tester
            .state<ReaderScaffoldState>(find.byType(ReaderScaffold))
            .openOrClose();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        expect(find.text('Saving...'), findsOneWidget);
        expect(fixture.readerKey.currentState, same(reader));
        expect(appNavigation.rootNavigatorKey.currentState!.canPop(), isTrue);
        expect(fixture.history.progress.last.page, 2);
        saving.completeError(StateError('progress disk failure'));
        await tester.pumpAndSettle();
        expect(fixture.readerKey.currentState, same(reader));
        expect(find.text('Saving...'), findsNothing);
        expect(find.text('Unable to close. Please try again.'), findsOneWidget);

        fixture.history.onProgress = null;
        reader.setPage(3);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(fixture.readerKey.currentState, isNull);
        expect(find.text('Library home'), findsOneWidget);
        expect(fixture.history.progress.last.page, 3);
        expect(fixture.exits, 0);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'native window close waits for the current reader save before leaving its route',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: true);
        final reader = fixture.readerKey.currentState!;
        final saving = Completer<void>();
        fixture.history.onProgress = (_) => saving.future;
        reader.setPage(2);
        fixture.closeWindow(tester);
        fixture.closeWindow(tester);
        await tester.pump();
        expect(find.text('Saving...'), findsOneWidget);
        expect(find.text('Closing...'), findsNothing);
        expect(fixture.readerKey.currentState, same(reader));
        expect(fixture.exits, 0);
        final acceptedWrites = fixture.history.progress.length;
        await tester.pump(const Duration(seconds: 3));
        expect(fixture.history.progress.length, acceptedWrites);
        expect(fixture.readerKey.currentState, same(reader));
        saving.complete();
        await tester.pumpAndSettle();
        expect(fixture.readerKey.currentState, isNull);
        expect(find.text('Library home'), findsOneWidget);
        expect(fixture.history.progress.last.page, 2);
        expect(fixture.exits, 0);
        fixture.closeWindow(tester);
        await tester.pumpAndSettle();
        expect(fixture.exits, 1);
        expect(tester.takeException(), isNull);
      } finally {
        await fixture.dispose(tester);
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'reader offers explicit leave after an uncertain duration save without replaying it',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      try {
        await fixture.mount(tester, pushed: true);
        final reader = fixture.readerKey.currentState!;
        var failedAttempts = 0;
        Duration? uncertainDuration;
        fixture.history.onDuration = (duration) async {
          uncertainDuration ??= duration;
          if (identical(duration, uncertainDuration)) {
            failedAttempts++;
            throw StateError('duration result is unknown');
          }
        };
        final exiting = reader.requestExit();
        await tester.pumpAndSettle();
        await exiting;
        expect(fixture.readerKey.currentState, same(reader));
        expect(find.text('Leave without saving'), findsOneWidget);
        expect(failedAttempts, 1);
        // Further reading can be persisted, but the uncertain earlier segment
        // remains observable and must never be replayed during final disposal.
        await tester.tap(find.text('Leave without saving'));
        await tester.pumpAndSettle();
        expect(fixture.readerKey.currentState, isNull);
        expect(find.text('Library home'), findsOneWidget);
        expect(failedAttempts, 1);
        expect(tester.takeException(), isA<ReaderSessionFailure>());
        expect(fixture.exits, 0);
      } finally {
        await fixture.dispose(tester);
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets(
    'root reader freezes before old saves drain and resumes after a later exit failure',
    (tester) async {
      final fixture = await _ReaderFixture.create(tester);
      final oldSave = Completer<void>();
      var laterCalls = 0;
      try {
        await fixture.mount(
          tester,
          pushed: false,
          beforeReaderMount: (frame) => frame.addExitTask(() async {
            laterCalls++;
            if (laterCalls == 1) throw StateError('later service failure');
          }),
        );
        final reader = fixture.readerKey.currentState!;
        expect(appNavigation.rootNavigatorKey.currentState!.canPop(), isFalse);
        reader.setPage(2);
        reader.autoReading.start();
        final progressRequest = reader.createProgressRequest();
        final durationWrites = fixture.history.durations.length;
        fixture.frame.trackExitTask(oldSave.future);
        fixture.closeWindow(tester);
        // The real session receives the synchronous window notification even
        // though a previously detached owner's save blocks its exit task.
        expect(reader.autoReading.status, AutoReadingStatus.paused);
        expect(progressRequest.selectPage(3), isFalse);
        expect(progressRequest.next(), isFalse);
        expect(reader.toggleAutomaticReading(), isFalse);
        expect(reader.readImagePickContext(), isNull);
        await tester.pump();
        expect(fixture.history.durations.length, durationWrites + 1);
        expect(laterCalls, 0);
        expect(fixture.notifications, 0);
        await tester.pump(const Duration(minutes: 3));
        expect(fixture.history.durations.length, durationWrites + 1);
        expect(reader.page, 2);
        expect(fixture.exits, 0);

        oldSave.complete();
        await tester.pump();
        expect(tester.takeException(), isA<StateError>());
        expect(laterCalls, 1);
        expect(fixture.notifications, 1);
        expect(fixture.history.progress.last.page, 2);
        expect(fixture.readerKey.currentState, same(reader));
        expect(
          reader.autoReading.status,
          isIn([AutoReadingStatus.running, AutoReadingStatus.waiting]),
        );
        expect(find.text('Closing...'), findsNothing);

        reader.autoReading.stop();
        expect(progressRequest.selectPage(3), isTrue);
        fixture.closeWindow(tester);
        // The fixture records a native exit without removing its root reader.
        // A newly visited page can keep its loading animation mounted.
        await _pumpUntil(tester, () => fixture.exits == 1);
        expect(fixture.history.progress.last.page, 3);
        expect(fixture.notifications, 2);
        expect(laterCalls, 2);
        expect(fixture.exits, 1);
        expect(tester.takeException(), isNull);
      } finally {
        if (!oldSave.isCompleted) oldSave.complete();
        await fixture.dispose(tester);
      }
    },
    skip: !Platform.isWindows,
  );

  for (final failLateSave in [false, true]) {
    testWidgets(
      'root reader drains progress arriving after its exit task; late failure=$failLateSave',
      (tester) async {
        final fixture = await _ReaderFixture.create(tester);
        final laterService = Completer<void>();
        final firstLateSave = Completer<void>();
        final lastLateSave = Completer<void>();
        var laterCalls = 0;
        try {
          await fixture.mount(
            tester,
            pushed: false,
            beforeReaderMount: (frame) => frame.addExitTask(() {
              laterCalls++;
              return laterService.future;
            }),
          );
          final reader = fixture.readerKey.currentState!;
          reader.autoReading.start();
          fixture.closeWindow(tester);
          await tester.pump();
          expect(laterCalls, 1);
          expect(fixture.notifications, 1);
          expect(reader.autoReading.status, AutoReadingStatus.paused);
          fixture.history.onProgress = (snapshot) => switch (snapshot.page) {
            2 => firstLateSave.future,
            3 => lastLateSave.future,
            _ => Future.value(),
          };

          // A completed reader preparation must acquire another hold and
          // immediately drain this late snapshot while another owner waits.
          reader.setPage(2);
          await tester.pump();
          expect(fixture.history.progress.last.page, 2);
          expect(fixture.notifications, 1);
          expect(fixture.exits, 0);
          firstLateSave.complete();
          await tester.pump();
          expect(fixture.notifications, 2);
          expect(reader.autoReading.status, AutoReadingStatus.paused);

          // Keep both successful preparation holds alive while a third drain
          // is pending; recovery must release every one of them on failure.
          reader.setPage(3);
          await tester.pump();
          expect(fixture.history.progress.last.page, 3);
          laterService.complete();
          await tester.pump(const Duration(seconds: 3));
          expect(laterCalls, 1);
          expect(fixture.exits, 0);
          expect(reader.autoReading.status, AutoReadingStatus.paused);
          expect(find.text('Closing...'), findsOneWidget);
          expect(tester.takeException(), isNull);

          if (failLateSave) {
            lastLateSave.completeError(StateError('late progress failure'));
          } else {
            lastLateSave.complete();
          }
          await tester.pump();
          expect(fixture.notifications, 3);
          if (failLateSave) {
            expect(tester.takeException(), isA<ReaderSessionFailure>());
            expect(fixture.exits, 0);
            expect(fixture.readerKey.currentState, same(reader));
            expect(find.text('Closing...'), findsNothing);
            expect(
              reader.autoReading.status,
              isIn([AutoReadingStatus.running, AutoReadingStatus.waiting]),
            );
            reader.autoReading.stop();
            fixture.history.onProgress = null;
            reader.setPage(1);
            fixture.closeWindow(tester);
            // This fixture records exit without removing the root reader. A
            // fresh page can retain a loading indicator after image admission
            // closes, so wait for shutdown itself instead of all animations.
            await _pumpUntil(tester, () => fixture.exits == 1);
            expect(fixture.history.progress.last.page, 1);
            expect(laterCalls, 2);
            expect(fixture.exits, 1);
          } else {
            expect(fixture.exits, 1);
          }
          expect(tester.takeException(), isNull);
        } finally {
          if (!laterService.isCompleted) laterService.complete();
          if (!firstLateSave.isCompleted) firstLateSave.complete();
          if (!lastLateSave.isCompleted) lastLateSave.complete();
          await fixture.dispose(tester);
        }
      },
      skip: !Platform.isWindows,
    );
  }
}

const _chapters = ComicChapters({'one': 'One'});

History _resumeHistory({
  int chapter = 1,
  int page = 1,
  int? group,
  int maxPage = 3,
}) => History.fromMap({
  'id': 'book',
  'type': 0,
  'time': 1000,
  'title': 'Book',
  'subtitle': '',
  'cover': '',
  'ep': chapter,
  'page': page,
  'max_page': maxPage,
  'chapter_group': group,
});

Finder _paintedImages(Finder consumer) => find.descendant(
  of: consumer,
  matching: find.byWidgetPredicate(
    (widget) => widget is RawImage && widget.image != null,
  ),
);

void _commitDimmer(WidgetTester tester, int value, {bool last = false}) {
  final controls = find.byType(ReaderBrightnessControl);
  final slider = tester.widget<Slider>(
    find.descendant(
      of: last ? controls.last : controls,
      matching: find.byType(Slider),
    ),
  );
  slider.onChanged!(value.toDouble());
  slider.onChangeEnd!(value.toDouble());
}

double _barOpacity(WidgetTester tester, Finder bar) => tester
    .widget<FadeTransition>(
      find.ancestor(of: bar, matching: find.byType(FadeTransition)).first,
    )
    .opacity
    .value;

Finder _toolbarGlass() => find.descendant(
  of: find.byWidgetPredicate(
    (widget) => widget is ReaderTopBar || widget is ReaderBottomBar,
  ),
  matching: find.byType(prism.LiquidGlass),
);

bool _hasGlass(Element element) =>
    element.getInheritedWidgetOfExactType<prism.LiquidGlassScope>()?.enabled ??
    false;

Future<void> _pumpUntil(WidgetTester tester, bool Function() finished) async {
  // Filesystem/native completion needs a real-time budget under coverage;
  // advancing fake time alone cannot finish it on a busy CI worker.
  final elapsed = Stopwatch()..start();
  while (!finished() && elapsed.elapsed < const Duration(seconds: 10)) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  expect(finished(), isTrue, reason: 'Reader work did not reach its gate');
}

/// Flutter's decoder remains real; only completion of its native frame future
/// is controlled. No reader, host, provider, stream or image-work wiring is
/// replaced, and tests without a gate use the normal binding unchanged.
class _ReaderExitBinding extends AutomatedTestWidgetsFlutterBinding {
  _NativeFrameGate? nativeGate;

  @override
  Future<ui.Codec> instantiateImageCodecWithSize(
    ui.ImmutableBuffer buffer, {
    ui.TargetImageSizeCallback? getTargetSize,
  }) async {
    final gate = nativeGate;
    final codec = await super.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: getTargetSize,
    );
    return gate?.wrap(codec) ?? codec;
  }
}

class _NativeFrameGate {
  final _released = Completer<void>();
  final codecs = <_GatedNativeCodec>[];
  final frames = <ui.FrameInfo>[];
  int pendingFrames = 0;

  ui.Codec wrap(ui.Codec codec) {
    final owned = _GatedNativeCodec(codec, this);
    codecs.add(owned);
    return owned;
  }

  void release() {
    if (!_released.isCompleted) _released.complete();
  }
}

class _GatedNativeCodec implements ui.Codec {
  _GatedNativeCodec(this.raw, this.gate);
  final ui.Codec raw;
  final _NativeFrameGate gate;
  int disposals = 0;

  @override
  int get frameCount => raw.frameCount;
  @override
  int get repetitionCount => raw.repetitionCount;

  @override
  Future<ui.FrameInfo> getNextFrame() async {
    final frame = await raw.getNextFrame();
    gate.frames.add(frame);
    gate.pendingFrames++;
    await gate._released.future;
    gate.pendingFrames--;
    return frame;
  }

  @override
  void dispose() {
    disposals++;
    raw.dispose();
  }
}

/// Override only one fixture file. ReaderImageProvider's exists/length/read,
/// cancellation checks, native decoder and cache lifecycle still execute.
final class _LocalReadGate extends IOOverrides {
  _LocalReadGate(File file) : file = _GatedReadFile(file);
  final _GatedReadFile file;
  int get reads => file.reads;
  int get completedReads => file.completedReads;

  @override
  File createFile(String path) =>
      path.replaceAll('\\', '/') == file.path.replaceAll('\\', '/')
      ? file
      : super.createFile(path);

  void release() => file.release();
}

class _GatedReadFile implements File {
  _GatedReadFile(this.raw);
  final File raw;
  final _released = Completer<void>();
  int reads = 0;
  int completedReads = 0;
  @override
  String get path => raw.path;
  @override
  Future<bool> exists() => raw.exists();
  @override
  bool existsSync() => raw.existsSync();
  @override
  Future<int> length() => raw.length();
  @override
  int lengthSync() => raw.lengthSync();

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    final bytes = await raw.readAsBytes();
    await _released.future;
    completedReads++;
    return bytes;
  }

  void release() {
    if (!_released.isCompleted) _released.complete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ReaderImageExporter _exporter(
  ReaderState reader, {
  Future<Uint8List> Function(ReaderImageSelection)? read,
  required FutureOr<void> Function(ReaderImageExport) save,
  void Function(Object, StackTrace)? onError,
}) => ReaderImageExporter(
  work: reader.imageWork,
  select: () async => const ReaderImageSelection(
    imageKey: '1.png',
    sourceKey: 'local',
    comicId: 'book',
    chapterId: 'one',
    title: 'Book',
    chapter: 1,
    imageNumber: 1,
  ),
  read: read ?? (_) async => img.encodePng(img.Image(width: 1, height: 1)),
  save: save,
  share: save,
  onError: onError ?? (error, _) => fail('Unexpected export failure: $error'),
);

Future<ApplicationHost> _readerHost(void Function() close) async {
  final core = CoreBootstrap(
    environment: () async {},
    settings: () async {},
    infrastructure: () async {},
    sources: () async {},
    stores: () async {},
    finish: () async {},
    failureCleanup: [(name: 'reader store', close: () async => close())],
  );
  await core.start();
  return ApplicationHost(
    core: core,
    sync: SyncTestFixture().controller,
    sourceUpdates: SourceUpdateService(),
    dataOperations: AppDataOperations(),
  );
}

class _GearObserver extends NavigatorObserver {
  bool pushed = false;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed = true;
  }
}

class _ReaderFixture {
  _ReaderFixture()
    : previousSettings = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(appdata.toJson()['settings'])) as Map,
      ),
      previousFavorites = _favoritesOwner,
      previousHistory = _historyOwner,
      previousLogMuted = Log.isMuted;

  final Map<String, dynamic> previousSettings;
  final LocalFavoritesManager? previousFavorites;
  final HistoryManager? previousHistory;
  final bool previousLogMuted;
  final history = _ControlledHistory();
  late final images = ImageFavoriteManager.create(history: history);
  final previousImages = _imageOwner;
  final readerKey = GlobalKey<_TestReaderState>();
  late final Directory directory;
  late WindowFrameController frame;
  int exits = 0;
  int notifications = 0;
  int imageCount = 3;

  static Future<_ReaderFixture> create(
    WidgetTester tester, {
    int imageCount = 3,
    bool largeImages = false,
    ComicLayout? layout,
  }) async {
    final fixture = _ReaderFixture();
    fixture.imageCount = imageCount;
    fixture.directory = Directory.systemTemp.createTempSync('reader-exit-');
    App.dataPath = fixture.directory.path;
    App.cachePath = fixture.directory.path;
    Log.isMuted = true;
    _historyOwner = fixture.history;
    _imageOwner = fixture.images;
    _favoritesOwner = _Favorites();
    final settings = appdata.settings;
    settings['comicSpecificSettings'] = <String, dynamic>{};
    settings['deviceSpecificSettings'] = <String, dynamic>{};
    settings['autoReaderMode'] = false;
    settings['readerMode'] = ReaderMode.galleryLeftToRight.key;
    settings['readerScreenPicNumberForLandscape'] = 1;
    settings['readerScreenPicNumberForPortrait'] = 1;
    settings['autoPageTurningInterval'] = 60;
    settings['autoReadingAcrossChapters'] = false;
    settings['enableClockAndBatteryInfoInReader'] = false;
    settings['showPageNumberInReader'] = false;
    settings['eInkMode'] = false;
    settings['language'] = 'en-US';
    LocalManager.current?.dispose();
    LocalManager(initializeSources: () async {});
    await tester.runAsync(() async {
      final root = fixture.directory.path;
      Directory('$root/comics').createSync();
      File('$root/local_path').writeAsStringSync('$root/comics');
      await fixture.history.init();
      await LocalManager().init();
      final png = img.encodePng(
        img.Image(
          width: largeImages ? 600 : 100,
          height: largeImages
              ? 900
              : layout == ComicLayout.longStrip
              ? 400
              : 150,
        ),
      );
      final cover = layout == null
          ? png
          : img.encodePng(
              img.Image(
                width: 100,
                height: layout == ComicLayout.longStrip ? 150 : 400,
              ),
            );
      final folder = Directory('${LocalManager().path}/book/one')
        ..createSync(recursive: true);
      for (var page = 1; page <= imageCount; page++) {
        File(
          '${folder.path}/$page.png',
        ).writeAsBytesSync(page == 1 ? cover : png);
      }
      await LocalManager().add(
        LocalComic(
          id: 'book',
          title: 'Book',
          subtitle: '',
          tags: const [],
          directory: 'book',
          chapters: _chapters,
          cover: '',
          comicType: ComicType.local,
          downloadedChapters: const ['one'],
          createdAt: DateTime(2026),
        ),
      );
    });
    return fixture;
  }

  Future<void> mount(
    WidgetTester tester, {
    required bool pushed,
    bool waitForImage = true,
    bool expectContent = true,
    bool withWindow = true,
    bool useAppPageRoute = false,
    NavigatorObserver? observer,
    SelectionTaskRegistry? registry,
    ValueNotifier<SelectionTaskRegistry>? registries,
    WindowFinalizer? finalize,
    ReaderVolumeConnection Function(void Function(Object?))? volumeConnect,
    ReaderWindowCoordinator? windowCoordinator,
    double textScale = 1,
    bool reducedMotion = false,
    bool mobile = false,
    String glass = 'ultra',
    Brightness brightness = Brightness.light,
    void Function(WindowFrameController)? beforeReaderMount,
    ComicChapters? chapters = _chapters,
    String comicId = 'book',
    ComicType comicType = ComicType.local,
    History? savedHistory,
    int? initialChapter,
    int? initialPage,
    int? initialChapterGroup,
  }) async {
    var registered = false;
    Widget reader() => Scaffold(
      body: _TestReader(
        key: readerKey,
        onClosed: () => notifications++,
        volumeConnect: volumeConnect,
        windowCoordinator: windowCoordinator,
        chapters: chapters,
        comicId: comicId,
        comicType: comicType,
        savedHistory: savedHistory,
        initialChapter: initialChapter,
        initialPage: initialPage,
        initialChapterGroup: initialChapterGroup,
      ),
    );
    if (volumeConnect != null) {
      appdata.settings['enableTurnPageByVolumeKey'] = true;
      appdata.settings['enablePageAnimation'] = false;
    }
    await tester.pumpWidget(
      _libraryView(
        MaterialApp(
          localizationsDelegates: [if (mobile) MobileUiLocalizations.delegate],
          theme: ThemeData(
            brightness: brightness,
            fontFamily: Platform.environment['WINDOW_OWNER_QA_FONT'] == null
                ? null
                : 'WindowOwnerQA',
          ),
          navigatorKey: appNavigation.rootNavigatorKey,
          navigatorObservers: [?observer],
          builder: (context, child) {
            Widget content = ReaderPlatformEffectsScope(
              child: OverlayWidget(child!),
            );
            if (withWindow) {
              content = WindowFrame(
                Builder(
                  builder: (context) {
                    frame = WindowFrame.of(context);
                    if (!registered) {
                      registered = true;
                      beforeReaderMount?.call(frame);
                    }
                    return ReaderPlatformEffectsScope(
                      child: OverlayWidget(child),
                    );
                  },
                ),
                onExit: () => exits++,
                finalize: finalize,
              );
            }
            content = MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
                disableAnimations: reducedMotion,
              ),
              child: content,
            );
            if (mobile) content = MobileUiTheme(glass: glass, child: content);
            if (registries != null) {
              return ValueListenableBuilder<SelectionTaskRegistry>(
                valueListenable: registries,
                child: content,
                builder: (_, registry, child) =>
                    SelectionTasksScope(registry: registry, child: child!),
              );
            }
            return registry == null
                ? content
                : SelectionTasksScope(registry: registry, child: content);
          },
          home: pushed ? const Scaffold(body: Text('Library home')) : reader(),
        ),
      ),
    );
    if (pushed) {
      unawaited(
        appNavigation.rootNavigatorKey.currentState!.push<void>(
          useAppPageRoute
              ? AppPageRoute(builder: (_) => reader())
              : MaterialPageRoute(builder: (_) => reader()),
        ),
      );
    }
    if (!expectContent) {
      await tester.pump(const Duration(seconds: 1));
      return;
    }
    for (var attempt = 0; attempt < 100; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      final current = readerKey.currentState;
      if (!waitForImage &&
          current?.imageViewController is AutoReadingViewport &&
          current?.isLoading == false) {
        break;
      }
      if (current?.imageViewController case AutoReadingViewport viewport
          when viewport.autoReadingReady && !current!.isLoading) {
        break;
      }
    }
    expect(readerKey.currentState?.images, hasLength(imageCount));
    expect(readerKey.currentState?.isLoading, isFalse);
    expect(
      readerKey.currentState?.imageViewController,
      isA<AutoReadingViewport>(),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  }

  void closeWindow(WidgetTester tester) =>
      (tester.state(find.byType(WindowFrame)) as WindowListener)
          .onWindowClose();

  Future<void> dispose(WidgetTester tester) async {
    history.onProgress = null;
    history.onDuration = null;
    readerKey.currentState?.autoReading.stop();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    // Settings saves can outlive removal. Drain their real data admission while
    // this test's fake async Zone can still pump their continuations; otherwise
    // the next test inherits a queue whose scheduling Zone has been retired.
    var drained = false;
    final draining = AppDataOperations.instance
        .run(() {})
        .then((_) => drained = true);
    await _pumpUntil(tester, () => drained);
    await draining;
    LocalManager.current?.dispose();
    history.close();
    images.dispose();
    _imageOwner = previousImages;
    _historyOwner = previousHistory;
    _favoritesOwner = previousFavorites;
    Log.isMuted = previousLogMuted;
    previousSettings.forEach((key, value) => appdata.settings[key] = value);
    directory.deleteSync(recursive: true);
  }
}

Comment _readerComment(String text) =>
    Comment.fromJson({'id': text, 'userName': 'Reader', 'content': text});

class _ReaderCommentSource extends Fake implements ComicSource {
  Future<Res<List<Comment>>> Function() load = () async => Res([], subData: 1);
  Future<Res<bool>> Function() send = () async => const Res(true);
  @override
  String get key => 'local';
  @override
  ChapterCommentsLoader get chapterCommentsLoader =>
      (_, _, _, _) => load();
  @override
  SendChapterCommentFunc get sendChapterCommentFunc =>
      (_, _, _, _) => send();
  @override
  LikeCommentFunc? get likeCommentFunc => null;
  @override
  VoteCommentFunc? get voteCommentFunc => null;
}

class _ReaderPagesSource extends _ReaderCommentSource {
  _ReaderPagesSource(this._loadPages);
  final LoadComicPagesFunc _loadPages;
  @override
  String get key => 'replacement';
  @override
  LoadComicPagesFunc get loadComicPages => _loadPages;
}

void Function() _readerCommentRegistry(_ReaderCommentSource Function() source) {
  final manager = ComicSourceManager();
  configureComicSourceRegistry(
    all: manager.all,
    find: (key) => key == 'local' ? source() : manager.find(key),
    fromIntKey: manager.fromIntKey,
    isEmpty: () => false,
  );
  return () => configureComicSourceRegistry(
    all: manager.all,
    find: manager.find,
    fromIntKey: manager.fromIntKey,
    isEmpty: () => manager.isEmpty,
  );
}

class _OtherComicType extends ComicType {
  const _OtherComicType() : super(42);
  @override
  String get sourceKey => 'replacement';
}

class _TestReader extends Reader {
  _TestReader({
    required super.key,
    required super.onClosed,
    this.volumeConnect,
    this.windowCoordinator,
    super.chapters = _chapters,
    String comicId = 'book',
    ComicType comicType = ComicType.local,
    History? savedHistory,
    super.initialChapter,
    super.initialPage,
    super.initialChapterGroup,
  }) : super(
         type: comicType,
         cid: comicId,
         name: 'Book',
         author: '',
         tags: const [],
         history: savedHistory ?? _resumeHistory(),
       );

  final ReaderVolumeConnection Function(void Function(Object?))? volumeConnect;
  final ReaderWindowCoordinator? windowCoordinator;

  @override
  ReaderState createState() => _TestReaderState();
}

class _TestReaderState extends ReaderState {
  ComicLayoutProbe? layoutProbe;
  Future<void> Function()? onSaveSettings;
  int settingsSaves = 0;
  int preferenceSnapshots = 0;
  int favoriteQueries = 0;

  @override
  ReaderImageFavoriteQuery? createImageFavoriteQuery() {
    favoriteQueries++;
    return super.createImageFavoriteQuery();
  }

  @override
  resolved.ReaderSettings get preferences {
    preferenceSnapshots++;
    return super.preferences;
  }

  @override
  ReaderWindowCoordinator get windowCoordinator =>
      (widget as _TestReader).windowCoordinator ?? super.windowCoordinator;

  @override
  bool get supportsVolumeKeys => (widget as _TestReader).volumeConnect != null;

  @override
  ReaderVolumeConnection createVolumeConnection(void Function(Object?) send) =>
      (widget as _TestReader).volumeConnect!(send);

  @override
  ComicLayoutProbe createLayoutProbe() =>
      layoutProbe ?? super.createLayoutProbe();

  @override
  Future<void> saveReadingSettings(void Function(Settings draft) edit) {
    settingsSaves++;
    if (onSaveSettings case final save?) {
      edit(appdata.settings);
      return save();
    }
    return super.saveReadingSettings(edit);
  }

  @override
  void setImageCacheSize() {}
}

class _VolumeLease implements ReaderVolumeConnection {
  _VolumeLease(this.send, {this.release});
  final void Function(Object?) send;
  final Future<void> Function()? release;
  int closes = 0;
  @override
  Future<void> get ready => Future.value();
  @override
  Future<void> closeAndWait() async {
    closes++;
    await release?.call();
  }
}

/// Separate UI and cleanup gates; the real reader/session/window owns both.
class _LayoutProbeGate extends ComicLayoutProbe {
  final _result = Completer<ComicLayoutDetection>();
  final _cleanup = Completer<void>();
  bool started = false;
  bool _cancelled = false;

  @override
  bool get isCancelled => _cancelled;
  @override
  Future<void> get done => _cleanup.future;

  @override
  Future<ComicLayoutDetection> detect({
    required List<String> images,
    required String? sourceKey,
    required String comicId,
    required String chapterId,
  }) {
    started = true;
    return _result.future;
  }

  @override
  void cancel() {
    _cancelled = true;
    if (!_result.isCompleted) {
      _result.complete(const ComicLayoutDetection(ComicLayout.unknown, 0));
    }
  }

  void finish([ComicLayout layout = ComicLayout.unknown]) {
    if (!_cleanup.isCompleted) _cleanup.complete();
    if (!_result.isCompleted) _result.complete(ComicLayoutDetection(layout, 6));
  }
}

class _ControlledHistory extends HistoryManager {
  _ControlledHistory() : super.create();

  History? recent;
  final progress = <History>[];
  final durations = <Duration>[];
  Future<void> Function(History)? onProgress;
  Future<void> Function(Duration)? onDuration;

  @override
  History? find(String id, ComicType type) {
    final item = recent;
    if (item != null && item.id == id && item.type == type) return item;
    return super.find(id, type);
  }

  @override
  List<History> getRecent() => recent == null ? super.getRecent() : [recent!];

  @override
  int count() => recent == null ? super.count() : 1;

  @override
  Future<void> addHistory(History history, {bool Function()? shouldWrite}) {
    if (shouldWrite?.call() == false) return Future.value();
    final snapshot = history.copy();
    progress.add(snapshot);
    return onProgress?.call(snapshot) ?? Future.value();
  }

  @override
  Future<void> addReadDuration(
    History history,
    Duration duration, {
    bool Function()? shouldWrite,
  }) async {
    if (shouldWrite?.call() == false) return;
    durations.add(duration);
    await onDuration?.call(duration);
  }
}

class _Favorites extends ChangeNotifier implements LocalFavoritesManager {
  @override
  int get connectionGeneration => 1;
  Future<void>? reading;
  int reads = 0;

  @override
  Future<void> onRead(
    String id,
    ComicType type, {
    int? generation,
    void Function()? checkActive,
  }) async {
    checkActive?.call();
    reads++;
    await reading;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PlatformEffectsProbe {
  final events = <String>[];
  String orientation = '';
  bool barsVisible = true;
  Future<void> Function(String)? onOrientation;
  Future<void> Function(bool)? onBars;

  void install() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          final value = (call.arguments as List).join(',');
          events.add('orientation:$value');
          await onOrientation?.call(value);
          orientation = value;
        } else if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
          final value = call.arguments == 'SystemUiMode.edgeToEdge';
          events.add('bars:$value');
          await onBars?.call(value);
          barsVisible = value;
        }
        return null;
      });

  void uninstall() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
}

class _NativeWindow {
  bool fullscreen = false;
  bool visible = true;
  final events = <String>[];
  Future<void> Function(bool)? onFullscreen;
  Future<void> Function()? onShow;
  late final coordinator = ReaderWindowCoordinator(
    hide: () async {
      events.add('hide');
      visible = false;
    },
    show: () async {
      events.add('show');
      await onShow?.call();
      visible = true;
    },
    setFullscreen: (value) async {
      events.add('fullscreen:$value');
      await onFullscreen?.call(value);
      fullscreen = value;
    },
  );
}

LocalFavoritesManager? _favoritesOwner;
LocalFavoritesManager _favoritesForView() =>
    _favoritesOwner ??= LocalFavoritesManager.independent();
HistoryManager? _historyOwner;
HistoryManager _historyForView() => _historyOwner ??= HistoryManager.create();
Widget? _libraryChild;
ImageFavoriteManager? _imageOwner;
Widget _libraryView(Widget child) {
  _libraryChild = child;
  return FavoritesScope(
    manager: _favoritesForView(),
    child: HistoryScope(
      manager: _historyForView(),
      imageFavorites: _imageOwner,
      child: child,
    ),
  );
}

Future<void> _replaceHistory(
  WidgetTester tester,
  HistoryManager manager, {
  ImageFavoriteManager? images,
}) async {
  _historyOwner = manager;
  final next = images ?? ImageFavoriteManager.create(history: manager);
  if (images == null) addTearDown(next.dispose);
  _imageOwner = next;
  await tester.pumpWidget(_libraryView(_libraryChild!));
}
