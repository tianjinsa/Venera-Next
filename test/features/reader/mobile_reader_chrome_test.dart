import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/button.dart' as prism;
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:prism_ui/popup.dart' as prism;
import 'package:prism_ui/press_surface.dart' as prism;
import 'package:prism_ui/switch.dart' as prism;
import 'package:prism_ui/slider.dart' as prism;
import 'package:prism_ui/text_field.dart' as prism;
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_details/action_button.dart';
import 'package:venera_next/features/comic_source/models.dart';
import 'package:venera_next/features/reader/chapter_comments.dart';
import 'package:venera_next/features/reader/chapter_menu.dart';
import 'package:venera_next/features/reader/chapters.dart';
import 'package:venera_next/features/reader/comments_controller.dart';
import 'package:venera_next/features/reader/brightness.dart';
import 'package:venera_next/features/reader/bottom_actions.dart';
import 'package:venera_next/features/reader/image_favorite_controller.dart';
import 'package:venera_next/features/reader/platform_effects_controller.dart';
import 'package:venera_next/features/reader/chrome_action.dart';
import 'package:venera_next/features/reader/progress_bar.dart';
import 'package:venera_next/features/reader/top_bar.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/foundation/res.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: const [MobileUiLocalizations.delegate],
  builder: (_, widget) => MobileUiTheme(glass: 'off', child: widget!),
  home: Scaffold(body: child),
);

void _narrowPhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 720);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  for (final (size, direction) in [
    (const Size(320, 720), TextDirection.ltr),
    (const Size(568, 320), TextDirection.rtl),
  ]) {
    testWidgets('plain reader toolbar at $size $direction', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final calls = <String>[];
      Widget action(String label, IconData icon) => ReaderChromeAction(
        overArtwork: true,
        label: label,
        icon: Icon(icon),
        onPressed: () => calls.add(label),
      );
      const title = 'Very long comic title that must yield to the controls';
      const chapter = 'Very long chapter title';
      const insets = EdgeInsets.fromLTRB(16, 24, 20, 0);
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Directionality(
              textDirection: direction,
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(padding: insets, textScaler: TextScaler.linear(2.3)),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ReaderTopBar(
                    title: title,
                    chapterTitle: chapter,
                    toolbarHeight: 130,
                    usePrism: true,
                    onBack: () => calls.add('Back'),
                    leadingActions: [
                      action('Reading diagnostics', Icons.speed),
                    ],
                    trailingAccessory: action(
                      'Chapter Comments',
                      Icons.comment,
                    ),
                    actions: [
                      action('Lock reader menu', Icons.lock_outline),
                      action('Settings', Icons.settings),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(prism.TonalButtonGroup), findsNothing);
      expect(find.byType(prism.IconButton), findsNothing);
      const labels = [
        'Back',
        'Reading diagnostics',
        'Chapter Comments',
        'Lock reader menu',
        'Settings',
      ];
      for (final (index, label) in labels.indexed) {
        final button = find.byTooltip(label).hitTestable();
        expect(button, findsOneWidget);
        expect(tester.getSize(button), const Size.square(44));
        final glyph = find.descendant(of: button, matching: find.byType(Icon));
        final theme = IconTheme.of(tester.element(glyph));
        expect(theme.color, Colors.white);
        expect(theme.shadows, ReaderChromeAction.shadows);
        final node = tester.getSemantics(button).getSemanticsData();
        expect(node.tooltip, label);
        expect(node.hasAction(SemanticsAction.tap), isTrue);
        if (index > 0) {
          final x = tester.getCenter(button).dx;
          final previous = tester
              .getCenter(find.byTooltip(labels[index - 1]))
              .dx;
          expect(
            x,
            direction == TextDirection.ltr
                ? greaterThan(previous)
                : lessThan(previous),
          );
        }
        final rect = tester.getRect(button);
        expect(rect.left, greaterThanOrEqualTo(insets.left));
        expect(rect.right, lessThanOrEqualTo(size.width - insets.right));
        expect(rect.top, greaterThanOrEqualTo(insets.top));
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(calls, labels);
      expect(find.text(chapter), findsOneWidget);
      expect(
        tester.widget<Text>(find.text(title)).overflow,
        TextOverflow.ellipsis,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'phone chrome floats over the image; only two quick image commands',
    (tester) async {
      _narrowPhone(tester);
      final calls = <String>[];
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  onTap: () => calls.add('image'),
                  child: const ColoredBox(color: Color(0xFF992255)),
                ),
                Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    height: 56,
                    child: ReaderTopBar(
                      title: 'Comic',
                      actions: const [],
                      usePrism: true,
                      onBack: () {},
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ReaderBottomBar(
                    label: 'E1 : P2',
                    actions: [
                      ReaderFavoriteAction(
                        usePrism: true,
                        imageFavoriteStatus:
                            ReaderImageFavoriteStatus.uncollected,
                        onCollect: () => calls.add('collect'),
                      ),
                      ...buildReaderBottomActions(
                        context,
                        usePrism: true,
                        orientation: ReaderOrientation.system,
                        onRotate: () => calls.add('rotate'),
                        brightnessEnabled: true,
                        onBrightness: () => calls.add('picture'),
                        automaticReading: ReaderAutomaticReadingAction(
                          tooltip: 'Auto',
                          active: false,
                          playing: false,
                          onPressed: () => calls.add('auto'),
                        ),
                        onChapters: () => calls.add('chapters'),
                        onSave: () => calls.add('save'),
                        onShare: () => calls.add('share'),
                      ),
                    ],
                    usePrism: true,
                    page: 2,
                    maxPage: 12,
                    reversed: true,
                    isOpen: true,
                    onPageChanged: (value) => calls.add('page $value'),
                    onPrevious: () {},
                    onNext: () => calls.add('next'),
                    nextTooltip: 'Next chapter',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(prism.TonalButtonGroup), findsNothing);
      expect(find.byType(prism.IconButton), findsNothing);
      expect(find.byType(ReaderChromeAction), findsNWidgets(6));
      for (final button in tester.widgetList<IconButton>(
        find.byType(IconButton),
      )) {
        expect(button.style!.backgroundColor!.resolve({}), Colors.transparent);
      }
      final quick = find.byIcon(Icons.tune);
      expect(IconTheme.of(tester.element(quick)).color, Colors.amberAccent);
      expect(
        IconTheme.of(tester.element(quick)).shadows,
        ReaderChromeAction.shadows,
      );
      final more = find.byKey(const ValueKey('reader-bottom-more'));
      expect(
        tester.getRect(find.byIcon(Icons.favorite_border)).right,
        lessThan(tester.getRect(quick).left),
      );
      expect(tester.getRect(quick).right, lessThan(tester.getRect(more).left));
      for (final key in [ReaderTopBar, ReaderBottomBar]) {
        final bar = find.byType(key);
        final backings = find.descendant(
          of: bar,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Material && w.type != MaterialType.transparency ||
                w is ColoredBox ||
                w is DecoratedBox,
          ),
        );
        for (final box in backings.evaluate()) {
          expect(
            box.size!.width,
            lessThan(320),
            reason: 'the artwork, not a toolbar backing, must fill the width',
          );
        }
      }
      await tester.tapAt(const Offset(140, 26)); // empty top/title
      await tester.tapAt(
        const Offset(5, 701),
      ); // lower edge outside the controls
      Finder icon(String label) => find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == label,
      );
      await tester.tap(icon('Next chapter'));
      await tester.tap(icon('Collect the image'));
      await tester.tap(icon('Adjust picture'));
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.semanticFormatterCallback!(5), contains('5 / 12'));
      slider.onChanged!(5);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Chapters').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Chapters').hitTestable());
      await tester.pumpAndSettle();
      expect(calls, [
        'image',
        'image',
        'next',
        'collect',
        'picture',
        'page 5',
        'chapters',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'More opens an opaque, scrollable action list and dismisses safely',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(568, 320);
      addTearDown(tester.view.reset);
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: MobileUiTheme(glass: 'ultra', child: child!),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.bottomCenter,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: buildReaderBottomActions(
                    context,
                    usePrism: true,
                    orientation: ReaderOrientation.system,
                    onRotate: () => calls.add('rotate'),
                    brightnessEnabled: false,
                    onBrightness: () => calls.add('picture'),
                    automaticReading: ReaderAutomaticReadingAction(
                      tooltip: 'Auto',
                      active: true,
                      playing: true,
                      onPressed: () => calls.add('auto'),
                    ),
                    onChapters: () => calls.add('chapters'),
                    onSave: () => calls.add('save'),
                    onSaveAs: () => calls.add('save as'),
                    onShare: () => calls.add('share'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final more = find.byKey(const ValueKey('reader-bottom-more'));
      final before = prism.LiquidGlassDebug.atlasRecorders;
      Future<void> open() async {
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.byType(prism.PopupAnchor), findsNothing);
        expect(find.byType(prism.PopupMenu), findsNothing);
        expect(find.byType(prism.LiquidGlass), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byIcon(Icons.check), findsOneWidget);
        expect(prism.LiquidGlassDebug.atlasRecorders, before);
      }

      await open();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Auto'), findsNothing);
      expect(calls, isEmpty);
      await open();
      final last = find.text('Share');
      await Scrollable.ensureVisible(tester.element(last));
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(calls, ['share']);
      expect(more.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reader appearance uses a Prism switch and keeps slider commands',
    (tester) async {
      _narrowPhone(tester);
      final changes = <bool>[];
      final edits = <int>[], releases = <int>[];
      await tester.pumpWidget(
        _app(
          ReaderBrightnessControl(
            enabled: true,
            brightness: 75,
            onEnabledChanged: changes.add,
            previewBrightness: (value) {
              edits.add(value);
              return () {};
            },
            commitBrightness: (value) async => releases.add(value),
          ),
        ),
      );
      await tester.tap(find.byType(prism.Switch));
      await tester.pumpAndSettle();
      expect(changes, [false]);
      final slider = tester.widget<prism.Slider>(find.byType(prism.Slider));
      slider.onChanged!(55);
      expect(edits, [55]);
      expect(releases, isEmpty);
      slider.onChangeEnd!(55);
      expect(releases, [55]);
      await tester.pump();
    },
  );

  testWidgets('Prism comic action distinguishes tap, long press and cancel', (
    tester,
  ) async {
    _narrowPhone(tester);
    var taps = 0, holds = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: ComicDetailActionButton(
            icon: const Icon(Icons.bookmark_outline),
            text: 'Favorite',
            onPressed: () => taps++,
            onLongPressed: () => holds++,
          ),
        ),
      ),
    );
    final action = find.byType(prism.PressSurface);
    expect(action, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(action));
    await tester.pump(const Duration(milliseconds: 180));
    await gesture.cancel();
    await tester.pump();
    expect(taps, 0);
    expect(holds, 0);

    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.longPress(action);
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(holds, 1);
  });

  testWidgets('Prism chapter row still selects the original chapter index', (
    tester,
  ) async {
    _narrowPhone(tester);
    final selected = <int>[];
    final data = ReaderChapterMenuData(
      ComicChapters.grouped({
        'Volume 1': {'alpha': 'Opening', 'beta': 'Return'},
      }),
      currentChapter: 2,
      downloaded: ['beta'],
    );
    await tester.pumpWidget(
      _app(
        ReaderChaptersView(
          data: data,
          usePrism: true,
          onSelect: selected.add,
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final current = find.ancestor(
      of: find.text('Return'),
      matching: find.byType(prism.PressSurface),
    );
    expect(tester.widget<prism.PressSurface>(current).selected, isTrue);
    await tester.tap(find.text('Return').hitTestable());
    expect(selected, [2]);
  });

  testWidgets('Prism chapter reply composer shares original send and exit', (
    tester,
  ) async {
    _narrowPhone(tester);
    final work = ImageWork();
    final sent = <String>[];
    var exits = 0;
    final request = ReaderChapterCommentsRequest(
      identity: Object(),
      sourceKey: 'test',
      comicTitle: 'Book',
      chapterTitle: 'Opening',
      isCurrent: () => true,
      load: (_, _) async => const Res(<Comment>[], subData: 1),
      send: (text, _) async {
        sent.add(text);
        return const Res(true);
      },
    );
    await tester.pumpWidget(
      _app(
        EmbeddedChapterCommentsPage(
          request: request,
          work: work,
          onExit: () async {
            exits++;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byType(prism.TextField);
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Hello');
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is prism.IconButton && widget.tooltip == 'Send',
      ),
    );
    await tester.pumpAndSettle();
    expect(sent, ['Hello']);
    expect(tester.widget<prism.TextField>(field).controller!.text, isEmpty);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is prism.IconButton && widget.tooltip == 'Exit',
      ),
    );
    expect(exits, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
