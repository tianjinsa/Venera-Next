import 'package:flutter/material.dart';

import 'mobile_setting_row.dart';

import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:venera_next/components/gesture.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/settings/about.dart';
import 'package:venera_next/features/settings/appearance.dart';
import 'package:venera_next/features/settings/local_favorites.dart';
import 'package:venera_next/features/settings/debug.dart';
import 'package:venera_next/features/settings/network.dart';
import 'package:venera_next/features/settings/explore_settings.dart';
import 'package:venera_next/features/settings/app.dart';
import 'package:venera_next/features/settings/reader.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialPage = -1, super.key});

  final int initialPage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int currentPage = -1;

  ColorScheme get colors => Theme.of(context).colorScheme;

  bool get enableTwoViews => context.width > 720;

  // Keep the route indices shared by both layouts and external shortcuts.
  static const _groupStarts = [0, 3, 7];

  Duration get _motion => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 200);

  final categories = <String>[
    "Explore",
    "Reading",
    "Reading statistics",
    "Appearance",
    "Local Favorites",
    "APP",
    "Network",
    "About",
    "Debug",
  ];

  final icons = <IconData>[
    Icons.explore,
    Icons.book,
    Icons.query_stats,
    Icons.color_lens,
    Icons.collections_bookmark_rounded,
    Icons.apps,
    Icons.public,
    Icons.info,
    Icons.bug_report,
  ];

  @override
  void initState() {
    currentPage = widget.initialPage;
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Material(child: buildBody());
  }

  Widget buildBody() {
    if (enableTwoViews) {
      return Row(
        children: [
          SizedBox(width: 280, height: double.infinity, child: buildLeft()),
          Container(
            height: double.infinity,
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: context.colorScheme.outlineVariant,
                  width: 0.6,
                ),
              ),
            ),
          ),
          Expanded(child: buildRight()),
        ],
      );
    } else {
      return buildLeft();
    }
  }

  Widget buildLeft() {
    if (!enableTwoViews && MobileUi.enabledOf(context)) {
      final rows = [
        for (final (index, category) in categories.indexed)
          SettingRow(
            leading: Icon(icons[index], size: 22, color: colors.primary),
            title: Text(category.tl),
            trailing: const prism.GlyphIcon(prism.Glyphs.chevronForward),
            onTap: () =>
                context.to(() => _SettingsDetailPage(pageIndex: index)),
          ),
      ];
      return Column(
        children: [
          MobileToolbar(title: Text('Settings'.tl), showBack: true),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(
                top: settingsPageInsets.top,
                bottom: context.padding.bottom + settingsPageInsets.bottom,
              ),
              children: [
                for (final (group, start) in _groupStarts.indexed) ...[
                  if (group > 0) settingGroupGap,
                  ...settingGroup(
                    context,
                    rows.sublist(
                      start,
                      _groupStarts.elementAtOrNull(group + 1),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }
    return Material(
      child: Column(
        children: [
          SizedBox(height: MediaQuery.of(context).padding.top),
          SizedBox(
            height: 56,
            child: Row(
              children: [
                const SizedBox(width: 8),
                Tooltip(
                  message: "Back".tl,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: context.pop,
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Text(
                    "Settings".tl,
                    style: ts.s20,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(child: buildCategories()),
        ],
      ),
    );
  }

  Widget buildCategories() {
    final wide = enableTwoViews;
    final radius = wide ? BorderRadius.circular(12) : BorderRadius.zero;
    final duration = _motion;

    Widget buildItem(String name, int id) {
      final selected = wide && id == currentPage;
      final foreground = selected
          ? colors.onPrimaryContainer
          : colors.onSurface;

      final content = AnimatedContainer(
        key: ValueKey(id),
        duration: duration,
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.primaryContainer : Colors.transparent,
          borderRadius: radius,
        ),
        child: Row(
          children: [
            Icon(
              icons[id],
              size: 22,
              color: selected ? foreground : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                name,
                style: ts.s16.copyWith(
                  color: foreground,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (selected) Icon(Icons.arrow_right, color: foreground),
          ],
        ),
      );

      return Padding(
        padding: wide
            ? EdgeInsets.fromLTRB(
                8,
                id > 0 && _groupStarts.contains(id) ? 8 : 0,
                8,
                0,
              )
            : EdgeInsets.zero,
        child: ClickInkWell(
          borderRadius: radius,
          onTap: () {
            if (wide) {
              if (!selected) setState(() => currentPage = id);
            } else {
              context.to(() => _SettingsDetailPage(pageIndex: id));
            }
          },
          child: Semantics(selected: wide ? selected : null, child: content),
        ).paddingVertical(2),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: categories.length,
      itemBuilder: (context, index) => buildItem(categories[index].tl, index),
    );
  }

  Widget buildRight() {
    if (currentPage == -1) {
      return const SizedBox();
    }
    final page = currentPage;
    // The nested route owns the selected category. Translate its painted
    // surface without re-laying out a full-width Stack on every tick.
    return ClipRect(
      child: TweenAnimationBuilder<Offset>(
        key: ValueKey(page),
        tween: Tween(begin: const Offset(1, 0), end: Offset.zero),
        curve: Curves.easeOutCubic,
        duration: _motion,
        builder: (_, offset, child) =>
            FractionalTranslation(translation: offset, child: child),
        child: RepaintBoundary(
          child: Navigator(
            onGenerateRoute: (settings) => PageRouteBuilder(
              settings: settings,
              pageBuilder: (_, _, _) => _buildSettingsContent(page),
              transitionDuration: Duration.zero,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsContent(int pageIndex) {
    return switch (pageIndex) {
      0 => const ExploreSettings(),
      1 => const ReaderSettings(),
      2 => const ReadingStatsPage(),
      3 => const AppearanceSettings(),
      4 => const LocalFavoritesSettings(),
      5 => const AppSettings(),
      6 => const NetworkSettings(),
      7 => const AboutSettings(),
      8 => const DebugPage(),
      _ => throw UnimplementedError(),
    };
  }
}

class _SettingsDetailPage extends StatelessWidget {
  const _SettingsDetailPage({required this.pageIndex});

  final int pageIndex;

  @override
  Widget build(BuildContext context) {
    return Material(child: _buildPage(context));
  }

  Widget _buildPage(BuildContext context) {
    return switch (pageIndex) {
      0 => const ExploreSettings(),
      1 => SettingsSaveRoute(
        route: ModalRoute.of(context),
        child: const ReaderSettings(),
      ),
      2 => const ReadingStatsPage(),
      3 => const AppearanceSettings(),
      4 => const LocalFavoritesSettings(),
      5 => const AppSettings(),
      6 => const NetworkSettings(),
      7 => const AboutSettings(),
      8 => const DebugPage(),
      _ => throw UnimplementedError(),
    };
  }
}
