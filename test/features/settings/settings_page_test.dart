import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/card.dart' as prism;
import 'package:venera_next/components/mobile_setting_row.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/local_comics/local.dart';
import 'package:venera_next/features/settings/settings.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/cache_manager.dart';

class _Cache extends Fake implements CacheManager {
  @override
  int get currentSize => 0;
}

void main() {
  testWidgets('settings lists reading statistics as a top-level entry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));

    expect(find.text('Reading statistics'), findsOneWidget);
    expect(find.byIcon(Icons.query_stats), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide settings switches detail routes on every selection', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1000, 780);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.tap(find.byIcon(Icons.color_lens));
    await tester.pumpAndSettle();
    expect(find.byType(AppearanceSettings), findsOneWidget);
    await tester.tap(find.byIcon(Icons.public));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final mid = tester.getTopLeft(find.byType(NetworkSettings)).dx;
    await tester.pumpAndSettle();
    final end = tester.getTopLeft(find.byType(NetworkSettings)).dx;
    expect(mid, greaterThan(end));
    expect(mid, lessThan(1000));
    expect(find.byType(NetworkSettings), findsOneWidget);
    expect(find.byType(AppearanceSettings), findsNothing);
    await tester.tap(find.byIcon(Icons.color_lens));
    await tester.pumpAndSettle();
    expect(find.byType(AppearanceSettings), findsOneWidget);
    expect(find.byType(NetworkSettings), findsNothing);
  });

  testWidgets('wide settings honors reduced motion and exposes selection', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1000, 780);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: Size(1000, 780), disableAnimations: true),
          child: SettingsPage(initialPage: 3),
        ),
      ),
    );
    final start = tester.getTopLeft(find.byType(AppearanceSettings)).dx;
    expect(start, lessThan(300));
    await tester.tap(find.byIcon(Icons.public));
    await tester.pump();
    expect(tester.getTopLeft(find.byType(NetworkSettings)).dx, start);
    expect(find.byType(AppearanceSettings), findsNothing);
    final selected = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.selected == true,
    );
    expect(
      find.descendant(of: selected, matching: find.byIcon(Icons.public)),
      findsOneWidget,
    );
  });

  Future<void> showMobile(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final language = appdata.settings['language'];
    appdata.settings['language'] = 'en-US';
    addTearDown(() => appdata.settings['language'] = language);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
        home: Material(child: page),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  final cards = find.descendant(
    of: find.byType(SettingRow),
    matching: find.byType(prism.Card),
  );
  double gap(WidgetTester tester, int index) =>
      tester.getTopLeft(cards.at(index + 1)).dy -
      tester.getBottomLeft(cards.at(index)).dy;

  testWidgets(
    'mobile settings separates navigation groups and preserves destinations',
    (tester) async {
      await showMobile(tester, const SettingsPage());
      expect(cards, findsNWidgets(9));
      for (var i = 0; i < 8; i++) {
        expect(gap(tester, i), i == 2 || i == 6 ? settingGroupSpacing : 0);
      }
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();
      expect(find.byType(AppearanceSettings), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Network'));
      await tester.pumpAndSettle();
      expect(find.byType(NetworkSettings), findsOneWidget);
    },
  );

  testWidgets('mobile appearance keeps related rows joined and home separate', (
    tester,
  ) async {
    await showMobile(tester, const AppearanceSettings());
    expect(cards, findsNWidgets(4));
    expect(
      tester.getTopLeft(cards.first).dy -
          tester.getBottomLeft(find.byType(MobileToolbar)).dy,
      8,
    );
    expect(gap(tester, 0), 0);
    expect(gap(tester, 1), 0);
    expect(gap(tester, 2), 12);
  });

  testWidgets('mobile storage, cache and transfer groups each have a gutter', (
    tester,
  ) async {
    final previousCache = CacheManager.instance;
    CacheManager.instance = _Cache();
    addTearDown(() => CacheManager.instance = previousCache);
    LocalManager().path = '/comics';
    await showMobile(tester, const AppSettings());
    expect(gap(tester, 0), 0);
    expect(gap(tester, 1), 12);
    expect(gap(tester, 2), 0);
    expect(gap(tester, 5), 12);
  });

  testWidgets('mobile network separates proxy and downloads', (tester) async {
    await showMobile(tester, const NetworkSettings());
    expect(gap(tester, 0), 0);
    expect(gap(tester, 1), greaterThanOrEqualTo(12));
    expect(gap(tester, 2), 0);
  });

  testWidgets(
    'mobile debug separates evaluator controls from settings and results',
    (tester) async {
      await showMobile(tester, const DebugPage());
      expect(
        tester.getTopLeft(find.text('JS Evaluator')).dy -
            tester.getBottomLeft(cards.last).dy,
        greaterThanOrEqualTo(12),
      );
      expect(
        tester.getTopLeft(find.text('Result')).dy -
            tester.getBottomLeft(find.widgetWithText(TextButton, 'Run')).dy,
        greaterThanOrEqualTo(12),
      );
    },
  );

  testWidgets('standalone mobile settings share one gutter', (tester) async {
    await showMobile(
      tester,
      const Column(
        children: [
          SettingRow(title: Text('One')),
          SettingRow(title: Text('Two')),
        ],
      ),
    );
    expect(gap(tester, 0), 12);
  });
}
