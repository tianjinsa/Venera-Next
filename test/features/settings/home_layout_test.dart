import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/app_shell/home_page.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/tv_navigation.dart';
import 'package:venera_next/features/settings/home_layout.dart';
import 'package:venera_next/features/settings/settings_page.dart';
import 'package:venera_next/features/sync/data_sync_scope.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/application_preferences.dart';

import '../../support/data_sync_fixture.dart';

Future<void> _waitForLayoutSave(WidgetTester tester) async {
  final page = find.byType(HomeLayoutPage);
  final deadline = Stopwatch()..start();
  while (page.evaluate().isNotEmpty && deadline.elapsed.inSeconds < 5) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
  expect(page, findsNothing);
}

void main() {
  setUp(() {
    final directory = Directory.systemTemp.createTempSync('home-layout-');
    final previousSettings = {
      for (final preference in HomePreferences.all)
        preference.key: appdata.settings[preference.key],
      'language': appdata.settings['language'],
    };
    App.dataPath = App.cachePath = directory.path;
    addTearDown(() {
      for (final entry in previousSettings.entries) {
        appdata.settings[entry.key] = entry.value;
      }
      directory.deleteSync(recursive: true);
    });
    appdata.settings['language'] = 'en-US';
  });

  testWidgets('home has no layout entry even with a saved shortcut', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    appdata.settings[HomePreferences.showLayoutShortcut.key] = true;
    appdata.settings[HomePreferences.hiddenModules.key] = [
      for (final module in HomeModule.values) module.id,
    ];
    final sync = SyncTestFixture();
    addTearDown(sync.disposeController);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => DataSyncScope(
          controller: sync.controller,
          child: MobileUiTheme(glass: 'off', child: child!),
        ),
        home: const Scaffold(body: HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Customize home'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Appearance opens home layout, saves changes and restores defaults',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(375, 812);
      addTearDown(tester.view.reset);
      appdata.settings[HomePreferences.showLayoutShortcut.key] = false;
      appdata.settings[HomePreferences.moduleOrder.key] = [
        'unknown',
        'local-comics',
        'local-comics',
      ];
      final initial = HomeLayout.read();
      expect(initial.order.first, HomeModule.localComics);
      expect(initial.order, hasLength(HomeModule.values.length));

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: const Scaffold(body: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Customize home'), findsNothing);
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();

      final entry = find.text('Customize home');
      final page = find.byType(HomeLayoutPage);
      Future<void> openLayout() async {
        expect(entry, findsOneWidget);
        await tester.tap(entry);
        await tester.pumpAndSettle();
        expect(page, findsOneWidget);
        expect(find.text('Show home layout shortcut'), findsNothing);
      }

      Future<void> saveLayout() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await _waitForLayoutSave(tester);
        expect(entry, findsOneWidget);
      }

      await openLayout();
      final local = find.byKey(const ValueKey('local-comics'));
      await tester.tap(
        find.descendant(of: local, matching: find.text('Local')),
      );
      await tester.tap(
        find.descendant(of: local, matching: find.byTooltip('Move down')),
      );
      await saveLayout();
      final result = HomeLayout.read();
      expect(result.order.take(2), [
        HomeModule.history,
        HomeModule.localComics,
      ]);
      expect(result.hidden, {HomeModule.localComics});
      await openLayout();
      await tester.tap(find.text('Restore defaults'));
      await tester.pump();
      await saveLayout();
      expect(HomeLayout.read().order, HomeModule.values);
      expect(HomeLayout.read().hidden, isEmpty);
      expect(appdata.settings[HomePreferences.showLayoutShortcut.key], isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'TV starts on the first module and can reorder, save and go back',
    (tester) async {
      appdata.settings[HomePreferences.moduleOrder.key] = [];
      appdata.settings[HomePreferences.hiddenModules.key] = [];
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          builder: (_, child) => TvNavigation(
            enabled: true,
            onBack: () => navigator.currentState!.maybePop(),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => navigator.currentState!.push<void>(
                  MaterialPageRoute(builder: (_) => const HomeLayoutPage()),
                ),
                child: const Text('Open layout'),
              ),
            ),
          ),
        ),
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Open layout'));
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.select);
      final history = find.widgetWithText(SwitchListTile, 'History');
      expect(tester.widget<SwitchListTile>(history).value, isFalse);
      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.select);
      expect(
        tester.getTopLeft(history).dy,
        greaterThan(tester.getTopLeft(find.text('Read later')).dy),
      );

      bool saveHasFocus() {
        final save = tester.element(find.widgetWithText(FilledButton, 'Save'));
        var found = false;
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements(
          (element) => !(found = element == save),
        );
        return found;
      }

      for (var step = 0; step < 8 && !saveHasFocus(); step++) {
        await press(LogicalKeyboardKey.arrowDown);
      }
      expect(saveHasFocus(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await _waitForLayoutSave(tester);
      expect(HomeLayout.read().order.take(2), [
        HomeModule.readLater,
        HomeModule.history,
      ]);
      expect(HomeLayout.read().hidden, {HomeModule.history});
      await tester.tap(find.text('Open layout'));
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.escape);
      expect(find.byType(HomeLayoutPage), findsNothing);
      expect(find.text('Open layout'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
