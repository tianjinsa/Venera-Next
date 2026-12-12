import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/dialog.dart' as prism show AlertDialog;
import 'package:prism_ui/form_sheet.dart' as prism;
import 'package:prism_ui/popup.dart' as prism;
import 'package:prism_ui/switch.dart' as prism;
import 'package:prism_ui/text_field.dart' as prism;
import 'package:venera_next/components/mobile_setting_row.dart';
import 'package:venera_next/components/mobile_content_surface.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_widgets/keyword_hidden_notice.dart';
import 'package:venera_next/components/keyword_match_preview.dart';
import 'package:venera_next/components/image.dart';
import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/features/favorites/favorites_manager.dart';
import 'package:venera_next/features/favorites/favorite_models.dart';
import 'package:venera_next/features/settings/author_blocking.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/components/message.dart' show ContentDialog;
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/features/comic_source/models.dart';
import 'package:venera_next/features/comic_widgets/comic_list.dart';
import 'package:venera_next/features/comic_widgets/comic_tile.dart';
import 'package:venera_next/features/settings/keyword_blocking.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/foundation/keyword_filter.dart';
import 'package:venera_next/foundation/keyword_settings_store.dart';
import 'package:venera_next/foundation/translations.dart';

const _wordKey = ValueKey('keyword-rule-word');
const _sampleKey = ValueKey('keyword-rule-sample');

Directory _prepare() {
  final root = Directory.systemTemp.createTempSync('keyword-rules-widget-');
  final oldPath = App.dataPath;
  final oldSettings =
      jsonDecode(jsonEncode(appdata.toJson()['settings'])) as Map;
  App.dataPath = root.path;
  appdata.settings['language'] = 'en-US';
  appdata.settings['disableSyncFields'] = '';
  appdata.settings['blockedWords'] = ['alpha'];
  appdata.settings['blockedCommentWords'] = ['comment'];
  appdata.settings['blockedWordRules'] = <String, String>{};
  appdata.settings['blockedCommentWordRules'] = <String, String>{};
  addTearDown(() {
    App.dataPath = oldPath;
    oldSettings.forEach((key, value) => appdata.settings[key] = value);
    root.deleteSync(recursive: true);
  });
  return root;
}

Map<String, dynamic> _saved(Directory root) =>
    (jsonDecode(File('${root.path}/appdata.json').readAsStringSync())
            as Map)['settings']
        as Map<String, dynamic>;

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

Future<void> _flush(WidgetTester tester, Future<void> operation) async {
  var done = false;
  Object? failure;
  operation.then(
    (_) => done = true,
    onError: (Object error) {
      failure = error;
      done = true;
    },
  );
  for (var i = 0; i < 500 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(done, isTrue);
  expect(failure, isNull);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _add(WidgetTester tester) async =>
    _tap(tester, find.text('Add'.tl));

Future<void> _mode(WidgetTester tester, String label) async {
  await _tap(tester, find.byType(DropdownButtonFormField<KeywordMatchMode>));
  await _tap(tester, find.text(label).last);
}

Future<void> _save(WidgetTester tester, {bool adding = false}) async {
  final button = find.widgetWithText(
    FilledButton,
    adding ? 'Add'.tl : 'Save'.tl,
  );
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  await _flush(tester, appdata.saveData(false));
}

Future<void> _capture(WidgetTester tester, String name) async {
  final output = Platform.environment['KEYWORD_RULES_SCREENSHOTS'];
  if (output == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('keyword-rules-capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$output/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

Comic _comic(String title) =>
    Comic(title, '', title, null, null, '', 'webdav_library', null, null);

class _ScanFavorites extends Fake
    with ChangeNotifier
    implements LocalFavoritesManager {
  int reads = 0;
  @override
  int get connectionGeneration => 1;
  @override
  Future<List<FavoriteItem>> getAllComicsAsync() async {
    reads++;
    return [
      FavoriteItem(
        id: 'keyword',
        name: 'alpha comic',
        author: 'Other',
        coverPath: '',
        type: ComicType.local,
        tags: const [],
      ),
      FavoriteItem(
        id: 'author',
        name: 'Other comic',
        author: 'Excluded',
        coverPath: '',
        type: ComicType.local,
        tags: const [],
      ),
    ];
  }
}

void main() {
  App.dataPath = Directory.systemTemp.path;
  setUpAll(() async {
    await AppTranslation.init();
    final fontPath = Platform.environment['KEYWORD_RULES_FONT'];
    if (fontPath != null) {
      final loader = FontLoader('KeywordRulesPreview')
        ..addFont(
          Future.value(ByteData.sublistView(File(fontPath).readAsBytesSync())),
        );
      await loader.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    }
  });

  testWidgets(
    'new abbreviation previews and persists independent matching across disk reload',
    (tester) async {
      final root = _prepare();
      await tester.pumpWidget(_host(const KeywordBlockingSettings()));
      await _add(tester);
      await tester.enterText(find.byKey(_wordKey), 'bl');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButtonFormField<KeywordMatchMode>>(
              find.byType(DropdownButtonFormField<KeywordMatchMode>),
            )
            .initialValue,
        KeywordMatchMode.wholeWord,
      );
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await _tap(tester, find.text('Ignore case'));
      await _tap(tester, find.text('Test match'));
      await tester.enterText(find.byKey(_sampleKey), 'black and white');
      await tester.pumpAndSettle();
      expect(find.text('Will stay visible'), findsOneWidget);
      await tester.enterText(find.byKey(_sampleKey), '[BL] Story');
      await tester.pumpAndSettle();
      expect(find.text('Will be hidden'), findsOneWidget);
      final match = tester
          .widget<KeywordMatchPreview>(find.byType(KeywordMatchPreview))
          .match;
      expect(match.text.substring(match.start, match.end), 'BL');
      await _save(tester, adding: true);
      expect(_saved(root)['blockedWords'], ['alpha', 'bl']);
      expect(_saved(root)['blockedWordRules'], {'bl': 'wholeWord:insensitive'});
      appdata.settings['blockedWords'] = <String>[];
      appdata.settings['blockedWordRules'] = <String, String>{};
      await tester.runAsync(() => appdata.loadDataForTesting(root.path));
      final filter = KeywordFilter.fromSettings(appdata.settings);
      expect(filter.firstComicMatch(title: 'black', description: ''), isNull);
      expect(filter.firstComicMatch(title: '[BL]', description: ''), 'bl');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'saving an unchanged old rule preserves substring and case behavior',
    (tester) async {
      final root = _prepare();
      appdata.settings['blockedWords'] = ['bl'];
      await tester.pumpWidget(_host(const KeywordBlockingSettings()));
      await _tap(tester, find.widgetWithText(ListTile, 'bl'));
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await _tap(tester, find.text('Test match'));
      await tester.enterText(find.byKey(_sampleKey), 'black');
      await tester.pumpAndSettle();
      expect(find.text('Will be hidden'), findsOneWidget);
      await _save(tester);
      expect(_saved(root)['blockedWordRules'], isEmpty);
      expect(isBlocked(_comic('black')), 'bl');
      expect(isBlocked(_comic('BLACK')), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'phone reason notice opens an expandable diagnostic sheet; cover and rule have distinct actions',
    (tester) async {
      _prepare();
      appdata.settings['comicDisplayMode'] = 'detailed';
      appdata.settings['comicTileScale'] = 1;
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final edits = <String>[];
      final opens = <String>[];
      final comics = List.generate(18, (i) => _comic('alpha ${i + 1}'));
      configureComicWidgets(
        keywordRuleEditor: (_, rule) async => edits.add(rule.keyword),
        comicPageBuilder:
            ({required id, required sourceKey, cover, title, heroID}) {
              opens.add(id);
              return const Scaffold(body: Text('Review detail'));
            },
        tileImageProviderResolver: (_) =>
            const AssetImage('assets/app_icon.png'),
      );
      addTearDown(() => configureComicWidgets());
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: Scaffold(
            body: Column(
              children: [
                KeywordHiddenNotice(count: comics.length, comics: () => comics),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverGridComics(comics: [_comic('Visible comic')]),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final detailedCover = tester.getSize(find.byType(AnimatedImage));
      await tester.tap(find.text('View reasons'));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('mobile-large-sheet-surface'));
      expect(sheet, findsOneWidget);
      expect(find.byType(ContentDialog), findsNothing);
      final initial = tester.getRect(sheet);
      expect(
        initial.top,
        greaterThan(300),
      ); // diagnostic presentation, not an anchored selector
      final image = find.descendant(
        of: find.byTooltip('Details').first,
        matching: find.byType(AnimatedImage),
      );
      final coverSize = tester.getSize(image);
      final card = find
          .ancestor(of: image, matching: find.byType(MobileContentSurface))
          .first;
      expect(coverSize.width, closeTo(detailedCover.width, 1));
      expect(coverSize.width, greaterThan(38.08));
      expect(coverSize.width / coverSize.height, closeTo(0.68, 0.001));
      final coverBounds = tester.getRect(image);
      final cardBounds = tester.getRect(card);
      final expectedInset = 8 * coverBounds.height / coverSize.height;
      expect(tester.getSize(card).height - coverSize.height, closeTo(16, .01));
      expect(coverBounds.top - cardBounds.top, closeTo(expectedInset, .01));
      expect(
        cardBounds.bottom - coverBounds.bottom,
        closeTo(expectedInset, .01),
      );
      await tester.tap(find.byType(KeywordMatchPreview).first);
      await tester.pumpAndSettle();
      expect(edits, ['alpha']);
      expect(opens, isEmpty);
      await tester.tap(find.byTooltip('Details').first);
      await tester.pumpAndSettle();
      expect(opens, ['alpha 1']);
      expect(edits, ['alpha']);
      expect(find.text('Review detail'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
      await tester.dragFrom(
        Offset(initial.center.dx, initial.top + 12),
        const Offset(0, -420),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(sheet).top, lessThan(initial.top - 100));
      expect(find.byTooltip('Details').hitTestable(), findsWidgets);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('reason cover fits a narrow phone independently of long text', (
    tester,
  ) async {
    _prepare();
    tester.view
      ..physicalSize = const Size(238, 676)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final edits = <String>[];
    final opened = <String>[];
    configureComicWidgets(
      tileImageProviderResolver: (_) => const AssetImage('assets/app_icon.png'),
      keywordRuleEditor: (_, rule) async => edits.add(rule.keyword),
      comicPageBuilder:
          ({required id, required sourceKey, cover, title, heroID}) {
            opened.add(id);
            return const Scaffold(body: Text('Details page'));
          },
    );
    addTearDown(configureComicWidgets);
    const comic = Comic(
      'A much longer alpha comic title with several words for the layout',
      '',
      'long',
      null,
      null,
      'An extended description where the rule finds alpha in a long caption.',
      'webdav_library',
      null,
      null,
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.8)),
          child: MobileUiTheme(glass: 'off', child: child!),
        ),
        home: Scaffold(
          body: KeywordHiddenNotice(count: 1, comics: () => [comic]),
        ),
      ),
    );
    await _tap(tester, find.text('View reasons'));
    final sheet = find.byKey(const ValueKey('mobile-large-sheet-surface'));
    final initial = tester.getRect(sheet);
    await tester.dragFrom(
      Offset(initial.center.dx, initial.top + 12),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    final cover = find.byTooltip('Details');
    final scrollable = find
        .descendant(of: sheet, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(cover, 80, scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(cover, findsOneWidget);
    final image = find.descendant(
      of: cover,
      matching: find.byType(AnimatedImage),
    );
    final card = find
        .ancestor(of: cover, matching: find.byType(MobileContentSurface))
        .first;
    final preview = find.byType(KeywordMatchPreview);
    final imageBounds = tester.getRect(image);
    final cardBounds = tester.getRect(card);
    expect(imageBounds.width, greaterThan(38.08));
    expect(imageBounds.width, lessThan(90));
    expect(imageBounds.width / imageBounds.height, closeTo(.68, .001));
    expect(cardBounds.height, greaterThan(imageBounds.height + 16));
    expect(tester.getRect(preview).left, greaterThan(imageBounds.right));
    expect(tester.getRect(preview).right, lessThanOrEqualTo(cardBounds.right));
    await _tap(tester, cover);
    expect(opened, ['long']);
    expect(edits, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    expect(preview.hitTestable(), findsOneWidget);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(edits, ['alpha']);
    expect(opened, ['long']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'phone reason opens the native keyword form and preserves validation, cancel and save',
    (tester) async {
      final root = _prepare();
      appdata.settings['blockedWords'] = ['alpha', 'beta'];
      appdata.settings['blockedWordRules'] = {'alpha': 'contains:insensitive'};
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      configureComicWidgets(
        keywordRuleEditor: (context, rule) => showKeywordRuleEditor(
          context,
          target: BlockedKeywordList.comics,
          rule: rule,
        ),
        tileImageProviderResolver: (_) =>
            const AssetImage('assets/app_icon.png'),
      );
      addTearDown(configureComicWidgets);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(1.45),
            ),
            child: MobileUiTheme(glass: 'off', child: child!),
          ),
          home: Scaffold(
            body: KeywordHiddenNotice(
              count: 1,
              comics: () => [_comic('alpha story')],
            ),
          ),
        ),
      );

      await _tap(tester, find.text('View reasons'));
      final reason = find.text('Keyword filter reasons');
      expect(reason, findsOneWidget);
      Future<void> openEditor() => _tap(tester, find.text('Keyword: alpha'));
      await openEditor();
      final editor = find.byType(KeywordRuleEditor);
      final route = ModalRoute.of(tester.element(editor));
      expect(route, isA<prism.FormSheetRoute<void>>());
      expect(route!.isCurrent, isTrue);
      expect(find.byType(ContentDialog), findsNothing);
      expect(find.text('Edit keyword'), findsOneWidget);
      expect(find.text('Keyword'), findsOneWidget);
      expect(find.byType(SettingChoiceRow), findsOneWidget);
      expect(find.byType(prism.Switch), findsOneWidget);
      final word = find.byKey(_wordKey);
      final save = find.widgetWithText(prism.FilledButton, 'Save');
      expect(
        tester.widget<prism.TextFormField>(word).controller!.text,
        'alpha',
      );
      await _tap(tester, find.widgetWithText(prism.TextButton, 'Delete'));
      final alert = find.byType(prism.AlertDialog);
      expect(tester.widget<prism.AlertDialog>(alert).destructive, isTrue);
      expect(
        ModalRoute.of(tester.element(alert))!.transitionDuration,
        Duration.zero,
      );
      await _tap(
        tester,
        find.descendant(of: alert, matching: find.text('Cancel')),
      );
      expect(route.isCurrent, isTrue);
      expect(appdata.settings['blockedWords'], ['alpha', 'beta']);

      await tester.enterText(word, ' ');
      await tester.pumpAndSettle();
      expect(find.text('Keyword cannot be blank'), findsOneWidget);
      await tester.enterText(word, 'beta');
      await tester.pumpAndSettle();
      await _tap(tester, save);
      expect(find.text('Keyword already exists'), findsOneWidget);
      expect(appdata.settings['blockedWords'], ['alpha', 'beta']);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const ValueKey('keyword-editor-close')));
      expect(editor, findsNothing);
      expect(reason, findsOneWidget);
      expect(appdata.settings['blockedWords'], ['alpha', 'beta']);

      await openEditor();
      expect(
        tester.widget<prism.TextFormField>(word).controller!.text,
        'alpha',
      );
      await _tap(tester, find.text('Matching method'));
      final menu = find.byType(prism.PopupMenu);
      expect(menu, findsOneWidget);
      expect(
        tester
            .widget<prism.PopupMenu>(menu)
            .items
            .where((item) => item.checked == true),
        hasLength(1),
      );
      await _tap(tester, find.text('Whole word').hitTestable());
      await _tap(tester, find.text('Test match'));
      final sample = find.byKey(_sampleKey);
      expect(tester.widget(sample), isA<prism.TextField>());
      expect(find.text('Sample title'), findsOneWidget);
      await tester.ensureVisible(sample);
      await tester.enterText(sample, 'Alpha story');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: sample,
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
      expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(844 - 300));
      expect(find.text('Will be hidden'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      await tester.ensureVisible(word);
      await tester.enterText(word, 'gamma');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Ignore case'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pump();
      await _flush(tester, appdata.saveData(false));
      expect(editor, findsNothing);
      expect(reason, findsOneWidget);
      expect(_saved(root)['blockedWords'], ['gamma', 'beta']);
      expect(_saved(root)['blockedWordRules'], {
        'gamma': 'wholeWord:sensitive',
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'hidden reasons edit the actual rule on a narrow large-text screen and refresh the grid',
    (tester) async {
      _prepare();
      configureComicWidgets(
        keywordRuleEditor: (context, rule) => showKeywordRuleEditor(
          context,
          target: BlockedKeywordList.comics,
          rule: rule,
        ),
      );
      addTearDown(() => configureComicWidgets());
      appdata.settings['blockedWords'] = ['bl'];
      final comics = [
        _comic('black and white'),
        _comic('[bl] Story'),
        _comic('Other title'),
      ];
      tester.view.physicalSize = const Size(375, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: Brightness.dark,
            fontFamily: Platform.environment['KEYWORD_RULES_FONT'] == null
                ? null
                : 'KeywordRulesPreview',
          ),
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('keyword-rules-capture'),
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(1.8),
                disableAnimations: true,
              ),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: CustomScrollView(slivers: [SliverGridComics(comics: comics)]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final hero = tester.widget<ComicTile>(find.byType(ComicTile)).heroID;
      await _tap(tester, find.text('Hidden by keyword filters: 2 comics'));
      expect(find.text('Keyword filter reasons'), findsOneWidget);
      expect(find.text('Keyword: bl'), findsWidgets);
      expect(find.text('Matched in Title'), findsWidgets);
      await _capture(tester, 'phone-reasons');
      expect(
        tester
            .widgetList<KeywordMatchPreview>(find.byType(KeywordMatchPreview))
            .first
            .match
            .rule
            .isLegacy,
        isTrue,
      );
      await _tap(tester, find.text('Keyword: bl').first);
      await _mode(tester, 'Whole word');
      await _tap(tester, find.byType(SwitchListTile));
      await _save(tester);
      expect(
        find.text('No comics in this list are hidden by keywords.'),
        findsNothing,
      );
      expect(isBlocked(comics[0]), isNull);
      expect(isBlocked(comics[1]), 'bl');
      await _tap(tester, find.widgetWithText(TextButton, 'Close'));
      expect(find.byType(ComicTile), findsNWidgets(2));
      expect(find.text('Hidden by keyword filters: 1 comics'), findsOneWidget);
      expect(
        tester
            .widgetList<ComicTile>(find.byType(ComicTile))
            .singleWhere((tile) => tile.comic.title == 'Other title')
            .heroID,
        hero,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final deleted in [false, true]) {
    testWidgets(
      'open editors reject changed or deleted rules: deleted=$deleted',
      (tester) async {
        final root = _prepare();
        appdata.settings['blockedWords'] = ['bl'];
        await tester.pumpWidget(_host(const KeywordBlockingSettings()));
        await _tap(tester, find.widgetWithText(ListTile, 'bl'));
        await _mode(tester, 'Whole word');
        if (deleted) {
          appdata.settings['blockedWords'] = ['keep'];
        } else {
          appdata.settings['blockedWordRules'] = {'bl': 'exactTag:insensitive'};
        }
        await _save(tester);
        expect(
          find.text('The rule changed. Close and reopen the editor.'),
          findsOneWidget,
        );
        expect(_saved(root)['blockedWords'], deleted ? ['keep'] : ['bl']);
        expect(
          _saved(root)['blockedWordRules'],
          deleted ? <String, String>{} : {'bl': 'exactTag:insensitive'},
        );
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
              .onPressed,
          isNull,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'reason editing retains the original reader save after its dialog is removed',
    (tester) async {
      final root = _prepare();
      final work = ImageWork();
      configureComicWidgets(
        keywordRuleEditor: (context, rule) => showKeywordRuleEditor(
          context,
          target: BlockedKeywordList.comics,
          rule: rule,
        ),
      );
      addTearDown(() => configureComicWidgets());
      appdata.settings['blockedWords'] = ['bl'];
      await tester.pumpWidget(
        _host(
          SettingsSaveScope(
            work: work,
            child: CustomScrollView(
              slivers: [
                SliverGridComics(comics: [_comic('black')]),
              ],
            ),
          ),
        ),
      );
      await _tap(tester, find.text('Hidden by keyword filters: 1 comics'));
      await _tap(tester, find.text('Keyword: bl'));
      await _mode(tester, 'Whole word');
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final exclusive = AppDataOperations.instance.run(() => release.future);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      var drained = false;
      final drain = work.prepareForExit().then((resume) {
        drained = true;
        resume();
      });
      final editor = tester.element(find.byType(KeywordRuleEditor));
      Navigator.of(editor).removeRoute(ModalRoute.of(editor)!);
      await tester.pumpAndSettle();
      final drainedEarly = drained;
      release.complete();
      await _flush(
        tester,
        Future.wait([exclusive, drain, appdata.saveData(false)]),
      );
      expect(drainedEarly, isFalse);
      expect(drained, isTrue);
      expect(_saved(root)['blockedWordRules'], {'bl': 'wholeWord:sensitive'});
      expect(find.text('Keyword filter reasons'), findsOneWidget);
      expect(
        find.text('No comics in this list are hidden by keywords.'),
        findsOneWidget,
      );
      expect(find.byType(ComicTile), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'failed additions retry both words and options without duplicates',
    (tester) async {
      final root = _prepare();
      await tester.pumpWidget(_host(const KeywordBlockingSettings()));
      await _add(tester);
      await tester.enterText(find.byKey(_wordKey), 'bl');
      await tester.pumpAndSettle();
      final blocked = Directory('${root.path}/appdata.json')..createSync();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add'));
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      for (var i = 0; i < 500 && find.text('Retry').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('Retry'), findsOneWidget);
      expect(appdata.settings['blockedWordRules'], {
        'bl': 'wholeWord:sensitive',
      });
      blocked.deleteSync();
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await _flush(tester, appdata.saveData(false));
      expect(_saved(root)['blockedWords'], ['alpha', 'bl']);
      expect(_saved(root)['blockedWordRules'], {'bl': 'wholeWord:sensitive'});
      expect(find.byType(KeywordRuleEditor), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'comment rules offer word matching and omit irrelevant tag matching',
    (tester) async {
      final root = _prepare();
      await tester.pumpWidget(
        _host(const KeywordBlockingSettings(comments: true)),
      );
      await _add(tester);
      await tester.enterText(find.byKey(_wordKey), 'BL');
      await tester.pumpAndSettle();
      await _tap(
        tester,
        find.byType(DropdownButtonFormField<KeywordMatchMode>),
      );
      expect(find.text('Exact tag'), findsNothing);
      expect(find.text('Contains text'), findsOneWidget);
      await _tap(tester, find.text('Whole word').last);
      await _tap(tester, find.text('Test match'));
      await tester.enterText(find.byKey(_sampleKey), 'black comment');
      await tester.pumpAndSettle();
      expect(find.text('Will stay visible'), findsOneWidget);
      await _save(tester, adding: true);
      expect(_saved(root)['blockedCommentWordRules'], {
        'BL': 'wholeWord:sensitive',
      });
      expect(
        KeywordFilter.fromSettings(
          appdata.settings,
          comments: true,
        ).blocksComment('black'),
        isFalse,
      );
      expect(
        KeywordFilter.fromSettings(
          appdata.settings,
          comments: true,
        ).blocksComment('[bl]'),
        isFalse,
      );
      expect(
        KeywordFilter.fromSettings(
          appdata.settings,
          comments: true,
        ).blocksComment('[BL]'),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'sync exclusions and old imports preserve the intended matching policy',
    (tester) async {
      final root = _prepare();
      final store = KeywordSettingsStore(
        readSettings: () => appdata.settings,
        updateSettings: (change) => appdata.updateSettings(change),
      );
      await _flush(
        tester,
        store
            .saveRule(
              BlockedKeywordList.comics,
              const KeywordRule(
                'bl',
                mode: KeywordMatchMode.wholeWord,
                caseSensitive: false,
              ),
            )
            .then((_) {}),
      );
      appdata.settings['disableSyncFields'] = 'blockedWords';
      await _flush(
        tester,
        appdata.syncData({
          'settings': <String, dynamic>{
            'blockedWords': ['remote'],
            'blockedWordRules': {'bl': 'contains:insensitive'},
          },
        }),
      );
      expect(_saved(root)['blockedWords'], ['alpha', 'bl']);
      expect(_saved(root)['blockedWordRules'], {'bl': 'wholeWord:insensitive'});
      final sync =
          (jsonDecode(File('${root.path}/syncdata.json').readAsStringSync())
                  as Map)['settings']
              as Map;
      expect(sync.containsKey('blockedWords'), isFalse);
      expect(sync.containsKey('blockedWordRules'), isFalse);
      appdata.settings['disableSyncFields'] = '';
      await _flush(
        tester,
        appdata.syncData({
          'settings': <String, dynamic>{
            'blockedWords': ['bl'],
          },
        }),
      );
      expect(_saved(root)['blockedWordRules'], isEmpty);
      expect(isBlocked(_comic('black')), 'bl');
    },
  );

  for (final (name, size, scale, dark, insets) in [
    ('phone-light', const Size(375, 740), 1.0, false, 0.0),
    ('phone-dark-large', const Size(375, 740), 1.8, true, 0.0),
    ('landscape-large', const Size(740, 375), 2.0, false, 0.0),
    ('tablet-dark', const Size(834, 1112), 2.0, true, 0.0),
    ('phone-keyboard', const Size(375, 740), 1.0, false, 280.0),
  ]) {
    testWidgets('rule editing and previews fit $name with reduced motion', (
      tester,
    ) async {
      _prepare();
      appdata.settings['language'] = dark ? 'zh-CN' : 'en-US';
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
            fontFamily: Platform.environment['KEYWORD_RULES_FONT'] == null
                ? null
                : 'KeywordRulesPreview',
          ),
          builder: (context, child) => RepaintBoundary(
            key: const ValueKey('keyword-rules-capture'),
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
                padding: const EdgeInsets.only(top: 24, bottom: 24),
                viewInsets: EdgeInsets.only(bottom: insets),
              ),
              child: child!,
            ),
          ),
          home: const Scaffold(body: KeywordBlockingSettings()),
        ),
      );
      await _add(tester);
      expect(find.byTooltip('Close'.tl), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ContentDialog),
          matching: find.byType(AnimatedSize),
        ),
        findsNothing,
      );
      await tester.enterText(find.byKey(_wordKey), 'bl');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Test match'.tl));
      await tester.ensureVisible(find.byKey(_sampleKey));
      await tester.enterText(find.byKey(_sampleKey), 'black and white');
      await tester.pumpAndSettle();
      expect(find.text('Will stay visible'.tl), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (insets == 0) await _capture(tester, name);
      await tester.enterText(find.byKey(_sampleKey), '[bl] Story');
      await tester.pumpAndSettle();
      expect(find.text('Will be hidden'.tl), findsOneWidget);
      if (name == 'phone-light') await _capture(tester, 'phone-highlight');
      final colors = Theme.of(
        tester.element(find.byType(KeywordMatchPreview)),
      ).colorScheme;
      final a = colors.primaryContainer.computeLuminance();
      final b = colors.onPrimaryContainer.computeLuminance();
      expect(
        ((a > b ? a : b) + 0.05) / ((a > b ? b : a) + 0.05),
        greaterThanOrEqualTo(4.5),
      );
      await _save(tester, adding: true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
    'keyword deletion can be cancelled and rejects a restored identical rule',
    (tester) async {
      final root = _prepare();
      await tester.pumpWidget(_host(const KeywordBlockingSettings()));
      await _tap(tester, find.widgetWithText(ListTile, 'alpha'));
      final remove = find.widgetWithText(TextButton, 'Delete');
      await _tap(tester, remove);
      await _tap(tester, find.widgetWithText(TextButton, 'Cancel'));
      expect(appdata.settings['blockedWords'], ['alpha']);

      await _tap(tester, remove);
      appdata.settings['blockedWords'] = <String>[];
      appdata.settings['blockedWords'] = ['alpha'];
      await tester.tap(
        find.byKey(const ValueKey('keyword-rule-delete-confirm')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await _flush(tester, appdata.saveData(false));
      expect(
        find.text('The rule changed. Close and reopen the editor.'),
        findsOneWidget,
      );
      expect(_saved(root)['blockedWords'], ['alpha']);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final restoreBeforeRetry in [false, true]) {
    testWidgets(
      'keyword deletion retries only its own write: restored=$restoreBeforeRetry',
      (tester) async {
        final root = _prepare();
        await tester.pumpWidget(_host(const KeywordBlockingSettings()));
        await _tap(tester, find.widgetWithText(ListTile, 'alpha'));
        await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
        final blocked = Directory('${root.path}/appdata.json')..createSync();
        await tester.tap(
          find.byKey(const ValueKey('keyword-rule-delete-confirm')),
        );
        await tester.pump(const Duration(milliseconds: 300));
        for (var i = 0; i < 500 && find.text('Retry').evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(find.text('Retry'), findsOneWidget);
        expect(appdata.settings['blockedWords'], isEmpty);
        blocked.deleteSync();
        if (restoreBeforeRetry) appdata.settings['blockedWords'] = ['alpha'];
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await _flush(tester, appdata.saveData(false));
        expect(
          _saved(root)['blockedWords'],
          restoreBeforeRetry ? ['alpha'] : isEmpty,
        );
        expect(
          find.byType(KeywordRuleEditor),
          restoreBeforeRetry ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'phone reason and author settings open the shared form for the original author rule',
    (tester) async {
      final root = _prepare();
      appdata.settings['blockedAuthors'] = ['Excluded', 'Other'];
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      configureComicWidgets(
        authorRuleEditor: showAuthorRuleEditor,
        tileImageProviderResolver: (_) =>
            const AssetImage('assets/app_icon.png'),
      );
      addTearDown(configureComicWidgets);
      final showSettings = ValueNotifier(false);
      addTearDown(showSettings.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (context, child) =>
              MobileUiTheme(glass: 'off', child: child!),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: showSettings,
              builder: (_, settings, _) => settings
                  ? const AuthorBlockingSettings()
                  : KeywordHiddenNotice(
                      count: 1,
                      comics: () => const [
                        Comic(
                          'Story',
                          '',
                          'story',
                          'Excluded',
                          null,
                          '',
                          'webdav_library',
                          null,
                          null,
                        ),
                      ],
                    ),
            ),
          ),
        ),
      );

      final word = find.byKey(_wordKey);
      final save = find.widgetWithText(prism.FilledButton, 'Save');
      final editor = find.byType(KeywordRuleEditor);
      final close = find.byKey(const ValueKey('keyword-editor-close'));
      void expectAuthorForm(String value) {
        expect(
          ModalRoute.of(tester.element(editor)),
          isA<prism.FormSheetRoute<void>>(),
        );
        expect(
          tester.widget<prism.TextFormField>(word).controller!.text,
          value,
        );
        expect(find.text('Author'), findsOneWidget);
        expect(find.text('Matching method'), findsNothing);
        expect(save, findsOneWidget);
      }

      await _tap(tester, find.text('View reasons'));
      final reason = find.text('Keyword filter reasons');
      await _tap(tester, find.text('Author: Excluded'));
      expectAuthorForm('Excluded');
      await tester.enterText(word, ' ');
      await tester.pumpAndSettle();
      expect(find.text('Author cannot be blank'), findsOneWidget);
      await tester.enterText(word, 'Other');
      await _tap(tester, save);
      expect(find.text('Author already exists'), findsOneWidget);
      await _tap(tester, close);
      expect(reason, findsOneWidget);
      expect(appdata.settings['blockedAuthors'], ['Excluded', 'Other']);

      await _tap(tester, find.text('Author: Excluded'));
      expectAuthorForm('Excluded');
      await tester.enterText(word, '  Renamed  ');
      final blocked = Directory('${root.path}/appdata.json')..createSync();
      await tester.tap(save);
      await tester.pump();
      final retry = find.widgetWithText(TextButton, 'Retry');
      for (var i = 0; i < 500 && retry.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(retry, findsOneWidget);
      expect(tester.widget<prism.TextFormField>(word).enabled, isFalse);
      expect(editor, findsOneWidget);
      blocked.deleteSync();
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      for (var i = 0; i < 500 && editor.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(editor, findsNothing);
      expect(reason, findsOneWidget);
      expect(
        find.text('No comics in this list are hidden by keywords.'),
        findsOneWidget,
      );
      expect(_saved(root)['blockedAuthors'], ['Renamed', 'Other']);
      expect(_saved(root)['blockedWords'], ['alpha']);
      expect(_saved(root)['blockedWordRules'], isEmpty);
      await _flush(tester, appdata.loadDataForTesting(root.path));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      showSettings.value = true;
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Renamed'));
      expectAuthorForm('Renamed');
      await _tap(tester, find.widgetWithText(prism.TextButton, 'Delete'));
      expect(find.byType(prism.AlertDialog), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('keyword-rule-delete-confirm')),
      );
      await tester.pump();
      await _flush(tester, appdata.saveData(false));
      expect(_saved(root)['blockedAuthors'], ['Other']);
      expect(editor, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'reason rows show covers and edit or delete keyword and author rules',
    (tester) async {
      final root = _prepare();
      appdata.settings['blockedAuthors'] = ['Excluded'];
      configureComicWidgets(
        tileImageProviderResolver: (_) =>
            const AssetImage('assets/app_icon.png'),
        keywordRuleEditor: (context, rule) => showKeywordRuleEditor(
          context,
          target: BlockedKeywordList.comics,
          rule: rule,
        ),
        authorRuleEditor: showAuthorRuleEditor,
      );
      addTearDown(configureComicWidgets);
      await tester.pumpWidget(
        _host(
          CustomScrollView(
            slivers: [
              SliverGridComics(
                comics: [
                  _comic('alpha comic'),
                  const Comic(
                    'Other comic',
                    '',
                    'author',
                    'Excluded',
                    null,
                    '',
                    'webdav_library',
                    null,
                    null,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      await _tap(tester, find.text('Hidden by keyword filters: 2 comics'));
      expect(find.byType(AnimatedImage), findsNWidgets(2));
      expect(find.text('Edit rule'), findsNothing);
      await _tap(tester, find.text('Author: Excluded'));
      expect(
        tester.widget<TextFormField>(find.byKey(_wordKey)).controller!.text,
        'Excluded',
      );
      await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
      await _tap(tester, find.widgetWithText(TextButton, 'Cancel'));
      expect(appdata.settings['blockedAuthors'], ['Excluded']);
      await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
      await tester.tap(
        find.byKey(const ValueKey('keyword-rule-delete-confirm')),
      );
      await tester.pump();
      await _flush(tester, appdata.saveData(false));
      expect(_saved(root)['blockedAuthors'], isEmpty);
      await _tap(tester, find.text('Keyword: alpha'));
      await _tap(tester, find.widgetWithText(TextButton, 'Delete'));
      await tester.tap(
        find.byKey(const ValueKey('keyword-rule-delete-confirm')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await _flush(tester, appdata.saveData(false));
      expect(_saved(root)['blockedWords'], isEmpty);
      expect(
        find.text('No comics in this list are hidden by keywords.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final scanFavorites in [false, true]) {
    testWidgets(
      'reason covers open comic details and keep rule editing separate: favorites=$scanFavorites',
      (tester) async {
        _prepare();
        appdata.settings['blockedAuthors'] = ['Excluded'];
        final favorites = _ScanFavorites();
        addTearDown(favorites.dispose);
        final opened = <(String, String, String?, String?)>[];
        var keywordEdits = 0;
        var authorEdits = 0;
        configureComicWidgets(
          tileImageProviderResolver: (_) =>
              const AssetImage('assets/app_icon.png'),
          comicPageBuilder:
              ({required id, required sourceKey, cover, title, heroID}) {
                opened.add((id, sourceKey, cover, title));
                return const Scaffold(body: Text('Comic details'));
              },
          keywordRuleEditor: (_, _) async => keywordEdits++,
          authorRuleEditor: (_, _) async => authorEdits++,
        );
        addTearDown(configureComicWidgets);
        await tester.pumpWidget(
          FavoritesScope(
            manager: favorites,
            child: _host(
              scanFavorites
                  ? const KeywordBlockingSettings()
                  : CustomScrollView(
                      slivers: [
                        SliverGridComics(
                          comics: [
                            _comic('alpha comic'),
                            const Comic(
                              'Other comic',
                              '',
                              'author',
                              'Excluded',
                              null,
                              '',
                              'webdav_library',
                              null,
                              null,
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
        );
        await _tap(
          tester,
          find.text(
            scanFavorites
                ? 'Scan local favorites'
                : 'Hidden by keyword filters: 2 comics',
          ),
        );
        for (var index = 0; index < 2; index++) {
          await _tap(
            tester,
            find.descendant(
              of: find.byTooltip('Details').at(index),
              matching: find.byType(InkWell),
            ),
          );
          expect(find.text('Comic details'), findsOneWidget);
          expect(opened.last, (
            index == 0 ? (scanFavorites ? 'keyword' : 'alpha comic') : 'author',
            scanFavorites ? 'local' : 'webdav_library',
            '',
            index == 0 ? 'alpha comic' : 'Other comic',
          ));
          expect(keywordEdits, 0);
          expect(authorEdits, 0);
          Navigator.of(tester.element(find.text('Comic details'))).pop();
          await tester.pumpAndSettle();
          expect(find.text('Keyword filter reasons'), findsOneWidget);
        }
        await _tap(tester, find.text('Keyword: alpha'));
        await _tap(tester, find.text('Author: Excluded'));
        expect(keywordEdits, 1);
        expect(authorEdits, 1);
        expect(opened, hasLength(2));
        expect(appdata.settings['blockedWords'], ['alpha']);
        expect(appdata.settings['blockedAuthors'], ['Excluded']);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'local favorite scan reviews matches without changing the library',
    (tester) async {
      _prepare();
      appdata.settings['blockedAuthors'] = ['Excluded'];
      final favorites = _ScanFavorites();
      addTearDown(favorites.dispose);
      await tester.pumpWidget(
        FavoritesScope(
          manager: favorites,
          child: _host(const KeywordBlockingSettings()),
        ),
      );
      await _tap(tester, find.text('Scan local favorites'));
      expect(favorites.reads, 1);
      expect(find.text('Keyword: alpha'), findsOneWidget);
      expect(find.text('Author: Excluded'), findsOneWidget);
      expect(
        find.text(
          'Favorites are always visible. Review matches here to improve your rules.',
        ),
        findsOneWidget,
      );
      expect(appdata.settings['blockedWords'], ['alpha']);
      expect(appdata.settings['blockedAuthors'], ['Excluded']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
