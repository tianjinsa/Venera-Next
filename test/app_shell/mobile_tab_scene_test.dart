import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/navigation_dock.dart' as prism;
import 'package:venera_next/app_shell/home_page.dart';
import 'package:venera_next/app_shell/main_page.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/navigation_bar.dart';
import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/features/search/search_entry.dart';
import 'package:venera_next/features/settings/home_layout.dart';
import 'package:venera_next/features/sync/data_sync_scope.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/routing/discovery_toolbar.dart';

import '../support/data_sync_fixture.dart';
import '../support/discovery_fixture.dart';

void main() {
  testWidgets(
    'home and self-titled tabs keep their own geometry during fades',
    (tester) async {
      final fixture = DiscoveryFixture();
      await fixture.prepare(tester, count: 2);
      final sync = SyncTestFixture();
      addTearDown(sync.disposeController);
      appdata.settings['initialPage'] = '0';
      appdata.settings[HomePreferences.hiddenModules.key] = [
        for (final module in HomeModule.values) module.id,
      ];
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844)
        ..padding = const FakeViewPadding(top: 32, bottom: 24)
        ..viewPadding = const FakeViewPadding(top: 32, bottom: 24);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: appNavigation.rootNavigatorKey,
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => DataSyncScope(
            controller: sync.controller,
            child: FavoritesScope(
              manager: fixture.favorites,
              child: MobileUiTheme(glass: 'off', child: child!),
            ),
          ),
          home: const Scaffold(body: MainPage()),
        ),
      );
      await tester.pumpAndSettle();
      final pane = tester.state<NaviPaneState>(find.byType(NaviPane));
      final home = find.byType(HomePage);
      final toolbar = find.widgetWithText(MobileToolbar, 'Home');
      final destination = find.byType(DiscoveryToolbar);
      final dock = find.byType(prism.NavigationDock);
      final dockElement = tester.element(dock);
      final search = find.descendant(
        of: find.byType(SearchEntry),
        matching: find.text('Search'),
      );
      final origin = tester.getRect(home);
      final content = tester.getTopLeft(search);
      expect(origin.top, greaterThan(32));
      expect(origin.bottom, 844);

      void checkHome() {
        expect(home, findsOneWidget);
        expect(toolbar, findsOneWidget);
        expect(tester.getRect(toolbar).bottom, origin.top);
        expect(tester.getRect(home), origin);
        expect(tester.getTopLeft(search), content);
        expect(MediaQuery.paddingOf(tester.element(home)).top, 0);
      }

      void checkDock(int index) {
        expect(tester.element(dock), same(dockElement));
        expect(tester.widget<prism.NavigationDock>(dock).selectedIndex, index);
      }

      for (final index in [1, 3, 4]) {
        pane.updatePage(index);
        await tester.pump();
        final rect = tester.getRect(destination);
        expect(rect.top, 0);
        expect(rect.height, greaterThanOrEqualTo(32 + 56));
        expect(MediaQuery.paddingOf(tester.element(destination)).top, 32);
        for (final step in [16, 60, 65]) {
          await tester.pump(Duration(milliseconds: step));
          checkHome();
          checkDock(index);
          expect(tester.getRect(destination), rect);
          expect(search.hitTestable(), findsNothing);
        }
        await tester.pumpAndSettle();
        expect(home, findsNothing);
        expect(tester.getRect(destination), rect);
        pane.updatePage(0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        checkHome();
        checkDock(0);
        expect(tester.getRect(destination), rect);
        expect(MediaQuery.paddingOf(tester.element(destination)).top, 32);
        await tester.pumpAndSettle();
        expect(destination, findsNothing);
      }

      final first = tester.element(home);
      for (final index in [1, 3, 0, 4, 0]) {
        pane.updatePage(index);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 22));
        checkHome();
        checkDock(index);
        expect(tester.element(home), same(first));
      }
      await tester.pumpAndSettle();
      expect(destination, findsNothing);
      checkHome();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Dock drag commits once, keeps tab scroll and pops nested routes',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final nav = GlobalKey<NavigatorState>();
      final selected = <int>[];
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final key = GlobalKey<NaviPaneState>();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: Material(
            child: NaviPane(
              key: key,
              observer: NaviObserver(),
              navigatorKey: nav,
              onPageChanged: selected.add,
              paneActions: const [],
              paneItems: [
                for (final (label, glyph) in [
                  ('Home', MobileNavGlyphs.home),
                  ('Favorites', MobileNavGlyphs.favorites),
                  ('Explore', MobileNavGlyphs.explore),
                ])
                  PaneItemEntry(
                    label: label,
                    icon: Icons.home,
                    activeIcon: Icons.home,
                    mobileGlyph: glyph,
                    ownsAppBar: label != 'Home',
                  ),
              ],
              pageBuilder: (i) => i == 0
                  ? ListView.builder(
                      key: const PageStorageKey('home'),
                      controller: scroll,
                      itemCount: 100,
                      itemExtent: 64,
                      itemBuilder: (_, i) => Text('item $i'),
                    )
                  : Text('page $i'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      scroll.jumpTo(424);
      await tester.pumpAndSettle();
      final dock = find.byType(prism.NavigationDock);
      Offset center(String label) => tester.getCenter(
        find.descendant(of: dock, matching: find.text(label)),
      );
      final gesture = await tester.startGesture(center('Home'));
      await tester.pump(const Duration(milliseconds: 150));
      await gesture.moveTo(center('Explore'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(selected, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(selected, [2]);
      expect(scroll.hasClients, isFalse);
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('details')),
      );
      await tester.pumpAndSettle();
      expect(nav.currentState!.canPop(), isTrue);
      key.currentState!.updatePage(0);
      await tester.pumpAndSettle();
      expect(nav.currentState!.canPop(), isFalse);
      expect(selected, [2, 0]);
      expect(scroll.offset, 424);
    },
  );
}
