import 'package:venera_next/features/agent/agent_integration.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/features/discovery/discovery.dart';
import 'package:venera_next/features/favorites/favorites.dart';
import 'package:venera_next/features/search/search.dart';
import 'package:venera_next/features/settings/settings.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/translations.dart';

import '../components/navigation_bar.dart';
import '../components/mobile_ui.dart';

import 'package:venera_next/routing/app_navigation.dart';

import '../foundation/context.dart';
import 'home_page.dart';

class MainPage extends StatefulWidget {
  const MainPage({this.additionalObservers = const [], super.key});

  final List<NavigatorObserver> additionalObservers;

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  late final NaviObserver _observer;
  final _agentModelHeader = AgentModelHeaderBridge();

  GlobalKey<NavigatorState>? _navigatorKey;

  void to(Widget Function() widget, {bool preventDuplicate = false}) async {
    if (preventDuplicate) {
      var page = widget();
      if ("/${page.runtimeType}" == _observer.routes.last.toString()) return;
    }
    _navigatorKey!.currentContext!.to(widget);
  }

  @override
  void initState() {
    _observer = NaviObserver();
    _navigatorKey = GlobalKey();
    appNavigation.mainNavigatorKey = _navigatorKey;
    index = agentInitialPage(
      GlobalPreferenceStore(
        appdata.settings,
      ).read(DiscoveryPreferences.initialPage),
    );
    super.initState();
  }

  @override
  void dispose() {
    if (identical(appNavigation.mainNavigatorKey, _navigatorKey)) {
      appNavigation.mainNavigatorKey = null;
    }
    _agentModelHeader.dispose();
    super.dispose();
  }

  late final _pages = [
    const HomePage(key: PageStorageKey('home')),
    const FavoritesPage(key: PageStorageKey('favorites')),
    AgentPage(
      key: const PageStorageKey('agent'),
      modelHeaderBridge: _agentModelHeader,
    ),
    const ExplorePage(key: PageStorageKey('explore')),
    const CategoriesPage(key: PageStorageKey('categories')),
  ];

  var index = 0;

  @override
  Widget build(BuildContext context) {
    return NaviPane(
      initialPage: index,
      mobileTitleAccessory: index == agentTabIndex
          ? AgentModelHeader(bridge: _agentModelHeader)
          : null,
      mobileDockBadge: agentMobileDockBadge,
      observer: _observer,
      navigatorKey: _navigatorKey!,
      additionalObservers: widget.additionalObservers,
      paneItems: [
        PaneItemEntry(
          label: 'Home'.tl,
          icon: Icons.home_outlined,
          activeIcon: Icons.home,
          mobileGlyph: MobileNavGlyphs.home,
        ),
        PaneItemEntry(
          label: 'Favorites'.tl,
          icon: Icons.local_activity_outlined,
          activeIcon: Icons.local_activity,
          mobileGlyph: MobileNavGlyphs.favorites,
          ownsAppBar: true,
        ),
        agentPaneItem,
        PaneItemEntry(
          label: 'Explore'.tl,
          icon: Icons.explore_outlined,
          activeIcon: Icons.explore,
          mobileGlyph: MobileNavGlyphs.explore,
          ownsAppBar: true,
        ),
        PaneItemEntry(
          label: 'Categories'.tl,
          icon: Icons.category_outlined,
          activeIcon: Icons.category,
          mobileGlyph: MobileNavGlyphs.categories,
          ownsAppBar: true,
        ),
      ],
      onPageChanged: (i) {
        setState(() {
          index = i;
        });
      },
      paneActions: [
        if (index != 0)
          PaneActionEntry(
            icon: Icons.search,
            label: "Search".tl,
            onMobileTapFrom: openGlobalSearch,
            onTap: () {
              to(() => const SearchPage(), preventDuplicate: true);
            },
          ),
        PaneActionEntry(
          icon: Icons.settings,
          label: "Settings".tl,
          onTap: () {
            to(() => const SettingsPage(), preventDuplicate: true);
          },
        ),
      ],
      pageBuilder: (index) {
        return _pages[index];
      },
    );
  }
}
