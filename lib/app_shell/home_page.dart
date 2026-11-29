import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/features/history/history_scope.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/components/button.dart';
import 'package:venera_next/components/mobile_scroll_top.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/foundation/consts.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/favorites/favorites.dart';
import 'package:venera_next/features/local_comics/local_comics.dart';
import 'package:venera_next/features/follow_updates/follow_updates.dart';
import 'package:venera_next/features/image_favorites/image_favorites.dart';
import 'package:venera_next/features/search/search.dart';
import 'package:venera_next/features/settings/home_layout.dart';
import 'package:venera_next/features/sync/sync.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _mobileScroll = ScrollController();
  late HomeLayout _layout;

  @override
  void initState() {
    super.initState();
    _layout = HomeLayout.read();
    appdata.settings.addListener(_refreshLayout);
  }

  void _refreshLayout() {
    final layout = HomeLayout.read();
    if (!_layout.sameLayout(layout)) setState(() => _layout = layout);
  }

  @override
  void dispose() {
    appdata.settings.removeListener(_refreshLayout);
    _mobileScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MobileUi.enabledOf(context);
    final scrollView = SmoothCustomScrollView(
      controller: mobile ? _mobileScroll : null,
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: context.padding.top)),
        const SearchEntry(),
        const SyncStatusSummary(),
        if (_layout.showLayoutShortcut)
          SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Button.text(
                onPressed: () => context.to(() => const HomeLayoutPage()),
                child: Text('Customize home'.tl),
              ),
            ),
          ),
        for (final module in _layout.order)
          if (!_layout.hidden.contains(module))
            KeyedSubtree(
              key: ValueKey(module),
              child: _summary(context, module),
            ),
        if (!mobile)
          SliverPadding(padding: EdgeInsets.only(top: context.padding.bottom)),
      ],
    );
    if (mobile) {
      return MobileScrollTopOverlay(
        controller: _mobileScroll,
        child: scrollView,
      );
    }
    return context.width > changePoint
        ? scrollView.paddingHorizontal(8)
        : scrollView;
  }

  Widget _summary(BuildContext context, HomeModule module) => switch (module) {
    HomeModule.history => HistorySummary(
      manager: HistoryScope.read(context),
      favoriteChanges: FavoritesScope.read(context),
    ),
    HomeModule.readLater => const ReadLaterSummary(),
    HomeModule.localComics => const LocalComicsSummary(),
    HomeModule.followUpdates => const FollowUpdatesWidget(),
    HomeModule.comicSources => ComicSourceSummary(
      manager: ComicSourceManager.current,
    ),
    HomeModule.imageFavorites => const ImageFavoritesSummary(),
  };
}
