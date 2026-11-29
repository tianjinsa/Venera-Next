import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/settings/home_layout.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/application_preferences.dart';

void main() {
  testWidgets('mobile home layout saves order and visibility independently', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('home-layout-');
    final previousPath = App.dataPath;
    final previousSettings = {
      for (final preference in HomePreferences.all)
        preference.key: appdata.settings[preference.key],
      'language': appdata.settings['language'],
    };
    App.dataPath = directory.path;
    addTearDown(() {
      App.dataPath = previousPath;
      for (final entry in previousSettings.entries) {
        appdata.settings[entry.key] = entry.value;
      }
      directory.deleteSync(recursive: true);
    });
    appdata.settings['language'] = 'en-US';
    appdata.settings[HomePreferences.moduleOrder.key] = [
      'unknown',
      'local-comics',
      'local-comics',
    ];
    final initial = HomeLayout.read();
    expect(initial.order.first, HomeModule.localComics);
    expect(initial.order, hasLength(HomeModule.values.length));

    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MobileUiTheme(
        glass: 'off',
        child: MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      ),
    );
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const HomeLayoutPage()),
    );
    await tester.pumpAndSettle();
    final local = find.byKey(const ValueKey('local-comics'));
    await tester.tap(find.descendant(of: local, matching: find.text('Local')));
    await tester.tap(
      find.descendant(of: local, matching: find.byTooltip('Move down')),
    );
    await tester.tap(find.text('Show home layout shortcut'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    final deadline = Stopwatch()..start();
    while (navigator.currentState!.canPop() && deadline.elapsed.inSeconds < 5) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(navigator.currentState!.canPop(), isFalse);
    final result = HomeLayout.read();
    expect(result.order.take(2), [HomeModule.history, HomeModule.localComics]);
    expect(result.hidden, {HomeModule.localComics});
    expect(result.showLayoutShortcut, isFalse);
    expect(tester.takeException(), isNull);
  });
}
