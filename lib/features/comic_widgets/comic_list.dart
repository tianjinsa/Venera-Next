import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:venera_next/components/app_dialog.dart';

import 'comic_blocking.dart';

import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/keyword_filter.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/button.dart';
import 'package:venera_next/components/gesture.dart';
import 'package:venera_next/components/layout.dart';
import 'package:venera_next/components/loading.dart';
import 'package:venera_next/components/menu.dart';
import 'package:venera_next/components/message.dart';
import 'package:venera_next/components/mobile_collection_ui.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

import 'comic_tile.dart';
import 'keyword_hidden_notice.dart';

class SliverGridComics extends StatefulWidget {
  const SliverGridComics({
    super.key,
    required this.comics,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.selections,
    this.mobileCollection = false,
    this.selectionMode = false,
    this.suppressTileActions = false,
    this.useFavoriteDisplaySettings = false,
    this.showHiddenCount = true,
    this.filterBlockedWords = true,
    this.filterBlockedComics = true,
    this.unfilteredComics,
  }) : assert(unfilteredComics == null || !filterBlockedComics);

  final List<Comic> comics;

  /// When the parent already filters the list, keep the original
  /// rows for the hidden count and the on-demand reasons dialog.
  final List<Comic>? unfilteredComics;

  final Map<Comic, bool>? selections;
  final bool mobileCollection;
  final bool selectionMode;
  final bool suppressTileActions;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  final bool useFavoriteDisplaySettings;
  final bool showHiddenCount;
  final bool filterBlockedWords;
  final bool filterBlockedComics;

  @override
  State<SliverGridComics> createState() => SliverGridComicsState();
}

class SliverGridComicsState extends State<SliverGridComics> {
  List<Comic> comics = [];
  List<int> heroIDs = [];
  Map<int, int>? _indexes;

  int? _indexOf(int heroID) {
    // A source can return the same comic on two pages. Each occurrence has
    // its own stable Hero, and must map back to its own element as well.
    final indexes = _indexes ??= {
      for (var i = 0; i < heroIDs.length; i++) heroIDs[i]: i,
    };
    return indexes[heroID];
  }

  static int _nextHeroID = 0;
  final _gridKey = GlobalKey();
  List<Comic> _sourceComics = const [];
  ComicBlockFilter? _blockFilter;
  bool? _filterWords;

  Comic? comicAtScrollOffset(double offset) {
    final grid = _gridKey.currentContext?.findRenderObject();
    if (grid is! RenderSliverGrid || grid.geometry == null || comics.isEmpty) {
      return null;
    }
    final layout = grid.gridDelegate.getLayout(grid.constraints);
    final index = layout.getMinChildIndexForScrollOffset(
      offset.clamp(0.0, double.infinity),
    );
    return comics[index.clamp(0, comics.length - 1)];
  }

  static bool _samePrefix(List<Comic> oldRows, List<Comic> next) {
    if (oldRows.length > next.length) return false;
    for (var i = 0; i < oldRows.length; i++) {
      if (!identical(oldRows[i], next[i])) return false;
    }
    return true;
  }

  void _refreshComics() {
    final filter = widget.filterBlockedComics
        ? ComicBlockFilter.fromSettings(appdata.settings)
        : null;
    if (identical(filter, _blockFilter) &&
        _filterWords == widget.filterBlockedWords &&
        _sourceComics.length == widget.comics.length &&
        _samePrefix(_sourceComics, widget.comics)) {
      return;
    }
    _blockFilter = filter;
    _filterWords = widget.filterBlockedWords;
    _sourceComics = List.of(widget.comics);
    final next = filter == null
        ? _sourceComics
        : [
            for (final comic in _sourceComics)
              if (!filter.blocks(
                comic,
                filterBlockedWords: widget.filterBlockedWords,
              ))
                comic,
          ];

    // Compare the visible sequence after filtering. Appending a page needs
    // no source lookups for existing rows and keeps their old callbacks valid.
    if (_samePrefix(comics, next)) {
      final firstNew = comics.length;
      comics = next;
      if (firstNew == next.length) return;
      heroIDs = [
        ...heroIDs,
        for (var i = firstNew; i < next.length; i++) _nextHeroID++,
      ];
      final indexes = _indexes;
      if (indexes != null) {
        for (var i = firstNew; i < next.length; i++) {
          indexes[heroIDs[i]] = i;
        }
      }
      return;
    }

    final previousIDs = <(String, String), List<int>>{};
    for (var i = comics.length - 1; i >= 0; i--) {
      (previousIDs[(comics[i].sourceKey, comics[i].id)] ??= []).add(heroIDs[i]);
    }
    comics = next;
    _indexes = null;
    heroIDs = [
      for (final comic in comics)
        switch (previousIDs[(comic.sourceKey, comic.id)]) {
          final ids? when ids.isNotEmpty => ids.removeLast(),
          _ => _nextHeroID++,
        },
    ];
  }

  @override
  void didUpdateWidget(covariant SliverGridComics oldWidget) {
    _refreshComics();
    super.didUpdateWidget(oldWidget);
  }

  @override
  void initState() {
    _displaySettings = _readDisplaySettings();
    _refreshComics();
    addComicWidgetStateListener(update);
    appdata.settings.addListener(_onSettingsChanged);
    super.initState();
  }

  @override
  void dispose() {
    removeComicWidgetStateListener(update);
    appdata.settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    final filter = widget.filterBlockedComics
        ? ComicBlockFilter.fromSettings(appdata.settings)
        : null;
    final display = _readDisplaySettings();
    if (identical(filter, _blockFilter) && display == _displaySettings) return;
    _displaySettings = display;
    setState(() {
      if (!identical(filter, _blockFilter)) _refreshComics();
    });
  }

  Object _readDisplaySettings() {
    final preferences = GlobalPreferenceStore(appdata.settings);
    return (
      preferences.read(DiscoveryPreferences.comicDisplayMode),
      preferences.read(DiscoveryPreferences.comicTileScale),
      preferences.read(AppPreferences.language),
      preferences.read(DiscoveryPreferences.showFavoriteStatusOnTile),
      preferences.read(DiscoveryPreferences.showHistoryStatusOnTile),
      preferences.read(DiscoveryPreferences.showDetailedReadingProgress),
      preferences.read(DiscoveryPreferences.showUpdateStatusOnTile),
      preferences.read(FavoritePreferences.displayMode),
      preferences.read(FavoritePreferences.galleryColumns),
    );
  }

  late Object _displaySettings;

  void update() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final favoriteDisplayState = comicFavoriteDisplayState();
    final favoriteDisplayMode = widget.useFavoriteDisplaySettings
        ? (favoriteDisplayState.isGallery
              ? ComicTileDisplayMode.gallery
              : ComicTileDisplayMode.detailed)
        : null;
    final grid = _SliverGridComics(
      gridKey: _gridKey,
      comics: comics,
      heroIDs: heroIDs,
      indexOf: _indexOf,
      selection: widget.selections,
      mobileCollection: widget.mobileCollection && MobileUi.enabledOf(context),
      selectionMode: widget.selectionMode,
      suppressTileActions: widget.suppressTileActions,
      onLastItemBuild: widget.onLastItemBuild,
      badgeBuilder: widget.badgeBuilder,
      menuBuilder: widget.menuBuilder,
      onTap: widget.onTap,
      onLongPressed: widget.onLongPressed,
      onBlocked: update,
      favoriteDisplayMode: favoriteDisplayMode,
      galleryColumns: favoriteDisplayMode == ComicTileDisplayMode.gallery
          ? favoriteDisplayState.galleryColumns
          : null,
    );
    final hidden =
        (widget.unfilteredComics ?? widget.comics).length - comics.length;
    if (!widget.showHiddenCount || hidden == 0) return grid;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: KeywordHiddenNotice(
            filterBlockedWords: widget.filterBlockedWords,
            count: hidden,
            comics: () =>
                mounted ? widget.unfilteredComics ?? widget.comics : const [],
          ),
        ),
        grid,
      ],
    );
  }
}

class _SliverGridComics extends StatelessWidget {
  final GlobalKey gridKey;
  const _SliverGridComics({
    required this.gridKey,
    required this.comics,
    required this.heroIDs,
    required this.indexOf,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.onBlocked,
    this.selection,
    required this.mobileCollection,
    required this.selectionMode,
    required this.suppressTileActions,
    this.favoriteDisplayMode,
    this.galleryColumns,
  });

  final List<Comic> comics;

  final List<int> heroIDs;
  final int? Function(int) indexOf;

  final Map<Comic, bool>? selection;
  final bool mobileCollection;
  final bool selectionMode;
  final bool suppressTileActions;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  final VoidCallback? onBlocked;

  final ComicTileDisplayMode? favoriteDisplayMode;

  final int? galleryColumns;

  @override
  Widget build(BuildContext context) {
    return SliverGrid(
      key: gridKey,
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          if (index == comics.length - 1) {
            onLastItemBuild?.call();
          }
          var badge = badgeBuilder?.call(comics[index]);
          var isSelected = selection == null
              ? false
              : selection![comics[index]] ?? false;
          final key = ValueKey(heroIDs[index]);
          var comic = ComicTile(
            key: key,
            comic: comics[index],
            badge: badge,
            enableLongPressed: !suppressTileActions,
            enableContextMenu: !suppressTileActions,
            menuBuilder: menuBuilder,
            onTap: onTap != null
                ? () => onTap!(comics[index], heroIDs[index])
                : null,
            onLongPressed: onLongPressed != null
                ? () => onLongPressed!(comics[index], heroIDs[index])
                : null,
            onBlocked: onBlocked,
            heroID: heroIDs[index],
            displayMode: favoriteDisplayMode,
            mobileSelected: mobileCollection && selectionMode && isSelected,
          );
          if (mobileCollection) {
            return MobileCollectionTileFrame(
              key: key,
              selectionMode: selectionMode,
              selected: isSelected,
              child: comic,
            );
          }
          if (selection == null) {
            return comic;
          }
          return AnimatedContainer(
            key: key,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              color: isSelected
                  ? Theme.of(
                      context,
                    ).colorScheme.secondaryContainer.toOpacity(0.72)
                  : null,
              borderRadius: BorderRadius.circular(12),
            ),
            margin: const EdgeInsets.all(4),
            child: suppressTileActions
                ? Semantics(
                    selected: isSelected,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        comic,
                        PositionedDirectional(
                          start: 8,
                          top: 8,
                          child: IgnorePointer(
                            child: ExcludeSemantics(
                              child: Icon(
                                isSelected
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: context.colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : comic,
          );
        },
        childCount: comics.length,
        findChildIndexCallback: (key) {
          return key is ValueKey<int> ? indexOf(key.value) : null;
        },
      ),
      gridDelegate: SliverGridDelegateWithComics(
        galleryColumns: galleryColumns,
        forceDetailed: favoriteDisplayMode == ComicTileDisplayMode.detailed,
      ),
    );
  }
}

/// return the first blocked keyword, or null if not blocked
String? isBlocked(
  Comic item, {
  KeywordFilter? filter,
  bool filterBlockedWords = true,
}) {
  if (filter != null) {
    return filter.firstComicMatch(
      title: item.title,
      subtitle: item.subtitle,
      description: item.description,
      tags: item.tags ?? const [],
    );
  }
  return ComicBlockFilter.fromSettings(
    appdata.settings,
  ).firstReason(item, filterBlockedWords: filterBlockedWords);
}

class ComicList extends StatefulWidget {
  const ComicList({
    super.key,
    this.loadPage,
    this.loadNext,
    this.leadingSliver,
    this.buildFavoriteSelectionLeading,
    this.trailingSliver,
    this.errorLeading,
    this.menuBuilder,
    this.controller,
    this.refreshHandlerCallback,
    this.reloadHandlerCallback,
    this.enablePageStorage = false,
    this.useFavoriteDisplaySettings = false,
    this.mobileCollection = false,
    this.filterBlockedComics = true,
  });

  final Future<Res<List<Comic>>> Function(int page)? loadPage;

  final Future<Res<List<Comic>>> Function(String? next)? loadNext;

  final Widget? leadingSliver;
  final Widget Function(VoidCallback? selectComics)?
  buildFavoriteSelectionLeading;

  final Widget? trailingSliver;

  final Widget? errorLeading;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final ScrollController? controller;

  final void Function(VoidCallback c)? refreshHandlerCallback;

  final void Function(VoidCallback c)? reloadHandlerCallback;

  final bool enablePageStorage;

  final bool useFavoriteDisplaySettings;
  final bool mobileCollection;
  final bool filterBlockedComics;

  @override
  State<ComicList> createState() => ComicListState();
}

typedef _ListSettings = ({
  bool paging,
  String language,
  ComicBlockFilter? filter,
});

class ComicListState extends State<ComicList> {
  final _visibility = ComicBlockCache();
  late _ListSettings _settings = _readSettings();

  int? _maxPage;

  // PageStorage shares the immutable pages. Replace just the affected page
  // on reload or removal, without copying all previous rows on every append.
  final Map<int, List<Comic>> _data = {};

  int _page = 1;

  String? _error;

  final Map<int, bool> _loading = {};

  bool _isReloading = false;
  int _generation = 0;

  String? _nextUrl;
  Set<Comic>? _favoriteSelection;
  bool _addingFavorites = false;

  late bool enablePageStorage = widget.enablePageStorage;

  void _restoreState(Object? state) {
    if (state is! _ComicListSnapshot || !enablePageStorage) {
      return;
    }
    _maxPage = state.maxPage;
    _data
      ..clear()
      ..addAll(state.data);
    _page = state.page;
    _error = state.error;
    _nextUrl = state.nextUrl;
  }

  void storeState() {
    if (mounted && enablePageStorage) {
      PageStorage.of(context).writeState(
        context,
        _ComicListSnapshot(
          maxPage: _maxPage,
          data: _data,
          page: _page,
          error: _error,
          nextUrl: _nextUrl,
        ),
      );
    }
  }

  void refresh() {
    if (!mounted) return;
    _generation++;
    _isReloading = false;
    _favoriteSelection = null;
    _data.clear();
    _visibility.clear();
    _page = 1;
    _maxPage = null;
    _error = null;
    _nextUrl = null;
    _loading.clear();
    storeState();
    setState(() {});
  }

  Future<void> reload() async {
    if (!mounted || _isReloading) return;
    final loadPage = widget.loadPage;
    if (loadPage == null || _data.isEmpty) {
      refresh();
      return;
    }
    _isReloading = true;
    final generation = _generation;
    final pages = _data.keys.toList()..sort();
    try {
      final results = await Future.wait([
        for (final page in pages) loadPage(page),
      ]);
      if (!_isCurrent(generation)) return;
      setState(() {
        for (var index = 0; index < pages.length; index++) {
          final result = results[index];
          if (!result.success) continue;
          _data[pages[index]] = List<Comic>.unmodifiable(result.data);
          if (result.subData is int) {
            _maxPage = result.subData as int;
          }
        }
        final maxPage = _maxPage;
        if (maxPage != null) {
          _data.removeWhere((page, _) => page > maxPage);
        }
      });
      storeState();
    } finally {
      if (_isCurrent(generation)) _isReloading = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restoreState(PageStorage.of(context).readState(context));
    widget.refreshHandlerCallback?.call(refresh);
    widget.reloadHandlerCallback?.call(() {
      unawaited(reload());
    });
  }

  bool _isCurrent(int generation) => mounted && generation == _generation;

  @override
  void initState() {
    super.initState();
    appdata.settings.addListener(_onSettingsChanged);
  }

  @override
  void dispose() {
    appdata.settings.removeListener(_onSettingsChanged);
    _generation++;
    super.dispose();
  }

  void remove(Comic c) {
    bool removeFrom(int page) {
      final rows = _data[page];
      if (rows == null) return false;
      final index = rows.indexOf(c);
      if (index < 0) return false;
      _data[page] = List<Comic>.unmodifiable(
        List<Comic>.of(rows)..removeAt(index),
      );
      return true;
    }

    if (removeFrom(_page) || _data.keys.any(removeFrom)) {
      storeState();
      setState(() {});
    }
  }

  _ListSettings _readSettings() {
    final preferences = GlobalPreferenceStore(appdata.settings);
    return (
      paging:
          preferences.read(DiscoveryPreferences.comicListDisplayMode) ==
          'paging',
      language: preferences.read(AppPreferences.language),
      filter: widget.filterBlockedComics
          ? ComicBlockFilter.fromSettings(appdata.settings)
          : null,
    );
  }

  void _onSettingsChanged() {
    if (mounted && _readSettings() != _settings) setState(() {});
  }

  List<Comic> _selectedComics(List<Comic> visible) {
    final selection = _favoriteSelection;
    if (selection == null) return const [];
    return visible.where(selection.contains).toSet().toList();
  }

  void _stopFavoriteSelection() {
    setState(() => _favoriteSelection = null);
  }

  void _showPage(int page) {
    setState(() {
      if (_page != page) _favoriteSelection = null;
      _error = null;
      _page = page;
    });
  }

  Future<void> _addFavoriteSelection(List<Comic> comics) async {
    final selection = _favoriteSelection;
    if (selection == null || _addingFavorites || comics.isEmpty) return;
    bool isCurrent() {
      if (!mounted || !identical(_favoriteSelection, selection)) return false;
      final current = _readSettings();
      final loaded = current.paging
          ? _data[_page] ?? const <Comic>[]
          : _continuousResults().rows;
      return _selectedComics(
        _visibility.visible(loaded, current.filter),
      ).toSet().containsAll(comics);
    }

    if (!isCurrent()) return;
    setState(() => _addingFavorites = true);
    try {
      await addComicsToFavorites(
        context,
        comics,
        isCurrent: isCurrent,
        onAdded: () {
          if (mounted && identical(_favoriteSelection, selection)) {
            _stopFavoriteSelection();
          }
        },
      );
    } catch (error, stack) {
      Log.error('Add search favorites', error, stack);
      if (mounted) context.showMessage(message: 'Error'.tl);
    } finally {
      if (mounted) setState(() => _addingFavorites = false);
    }
  }

  Widget? _buildResultsLeading(List<Comic> visible) {
    final buildSelectionLeading = widget.buildFavoriteSelectionLeading;
    if (buildSelectionLeading == null) {
      return widget.leadingSliver;
    }
    final selection = _favoriteSelection;
    if (selection == null) {
      return buildSelectionLeading(
        visible.isEmpty || _addingFavorites
            ? null
            : () => setState(() => _favoriteSelection = <Comic>{}),
      );
    }
    final selected = _selectedComics(visible);
    final allSelected = visible.isNotEmpty && visible.every(selection.contains);
    return SliverAppbar(
      leading: IconButton(
        autofocus: true,
        tooltip: 'Cancel'.tl,
        icon: const Icon(Icons.close),
        onPressed: _addingFavorites ? null : _stopFavoriteSelection,
      ),
      title: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          liveRegion: true,
          child: Text('Selected @c comics'.tlParams({'c': selected.length})),
        ),
      ),
      actions: [
        IconButton(
          tooltip: (allSelected ? 'Deselect all' : 'Select all').tl,
          icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
          onPressed: _addingFavorites || visible.isEmpty
              ? null
              : () => setState(() {
                  if (allSelected) {
                    selection.clear();
                  } else {
                    selection.addAll(visible);
                  }
                }),
        ),
        IconButton(
          tooltip: 'Add to favorites'.tl,
          icon: const Icon(Icons.favorite_border),
          onPressed: _addingFavorites || selected.isEmpty
              ? null
              : () => _addFavoriteSelection(selected),
        ),
      ],
    );
  }

  Widget _buildResultsGrid(
    List<Comic> comics, {
    required List<Comic> visible,
    VoidCallback? onLastItemBuild,
  }) {
    final selection = _favoriteSelection;
    return SliverGridComics(
      // Selection, the grid and the empty-page action share one snapshot.
      comics: visible,
      unfilteredComics: comics,
      filterBlockedComics: false,
      mobileCollection: widget.mobileCollection,
      menuBuilder: widget.menuBuilder,
      useFavoriteDisplaySettings: widget.useFavoriteDisplaySettings,
      onLastItemBuild: onLastItemBuild,
      selections: selection == null
          ? null
          : {for (final c in selection) c: true},
      selectionMode: selection != null,
      suppressTileActions: selection != null,
      onTap: selection == null
          ? null
          : (comic, _) {
              if (_addingFavorites) return;
              setState(() {
                if (!selection.remove(comic)) selection.add(comic);
              });
            },
    );
  }

  Widget _buildPageSelector() {
    return Row(
      children: [
        FilledButton(
          onPressed: _page > 1 ? () => _showPage(_page - 1) : null,
          child: Text("Back".tl),
        ).fixWidth(84),
        Expanded(
          child: Center(
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
              child: ClickInkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  String value = '';
                  showAppDialog(
                    context: appNavigation.rootContext,
                    builder: (context) {
                      return ContentDialog(
                        title: "Jump to page".tl,
                        content: TextField(
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: "Page".tl),
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (v) {
                            value = v;
                          },
                        ).paddingHorizontal(16),
                        actions: [
                          Button.filled(
                            onPressed: () {
                              Navigator.of(context).pop();
                              var page = int.tryParse(value);
                              if (page == null) {
                                context.showMessage(message: "Invalid page".tl);
                              } else {
                                if (page > 0 &&
                                    (_maxPage == null || page <= _maxPage!)) {
                                  _showPage(page);
                                } else {
                                  context.showMessage(
                                    message: "Invalid page".tl,
                                  );
                                }
                              }
                            },
                            child: Text("Jump".tl),
                          ),
                        ],
                      );
                    },
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Text(
                    "Page @page".tlParams({
                      "page": "$_page / ${_maxPage ?? '?'}",
                    }),
                  ),
                ),
              ),
            ),
          ),
        ),
        FilledButton(
          onPressed: _page < (_maxPage ?? (_page + 1))
              ? () => _showPage(_page + 1)
              : null,
          child: Text("Next".tl),
        ).fixWidth(84),
      ],
    ).paddingVertical(8).paddingHorizontal(16);
  }

  Widget _buildSliverPageSelector() {
    return SliverToBoxAdapter(child: _buildPageSelector());
  }

  Future<void> _loadPage(int page) async {
    final generation = _generation;
    final loadPage = widget.loadPage;
    final loadNext = widget.loadNext;
    if (loadPage == null && loadNext == null) {
      _error = "loadPage and loadNext can't be null at the same time";
      Future.microtask(() {
        if (_isCurrent(generation)) setState(() {});
      });
      return;
    }
    if (_data[page] != null || _loading[page] == true) {
      return;
    }
    _loading[page] = true;
    try {
      if (loadPage != null) {
        var res = await loadPage(page);
        if (!_isCurrent(generation)) return;
        if (res.success) {
          setState(() {
            _data[page] = List<Comic>.unmodifiable(res.data);
            if (res.subData is int) {
              _maxPage = res.subData;
            } else if (res.data.isEmpty) {
              _maxPage ??= page;
            }
          });
        } else {
          setState(() {
            _error = res.errorMessage ?? "Unknown error".tl;
          });
        }
      } else {
        // A manual jump can ask for a page beyond an unknown cursor range.
        // Stop as soon as the source reports its end and show the last page.
        while (_isCurrent(generation) &&
            _data[page] == null &&
            _maxPage == null) {
          await _fetchNext(loadNext!, generation);
        }
        if (_isCurrent(generation)) {
          setState(() {
            final last = _maxPage;
            if (last != null && _page > last) _page = last;
          });
        }
      }
    } catch (error) {
      if (_isCurrent(generation)) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (_isCurrent(generation)) {
        _loading[page] = false;
        storeState();
      }
    }
  }

  Future<void> _fetchNext(
    Future<Res<List<Comic>>> Function(String?) loadNext,
    int generation,
  ) async {
    var res = await loadNext(_nextUrl);
    if (!_isCurrent(generation)) return;
    res.throwIfError();
    _data[_data.length + 1] = List<Comic>.unmodifiable(res.data);
    _nextUrl = res.subData as String?;
    if (_nextUrl == null) _maxPage = _data.length;
  }

  @override
  Widget build(BuildContext context) {
    _settings = _readSettings();
    final results = _settings.paging
        ? buildPagingMode()
        : buildContinuousMode();
    if (widget.buildFavoriteSelectionLeading == null) return results;
    return PopScope(
      canPop: _favoriteSelection == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _favoriteSelection != null && !_addingFavorites) {
          _stopFavoriteSelection();
        }
      },
      child: results,
    );
  }

  Widget buildPagingMode() {
    if (_error != null) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
              },
            ),
          ),
        ],
      );
    }
    if (_data[_page] == null) {
      _loadPage(_page);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    final comics = _data[_page]!;
    final visible = _visibility.visible(comics, _settings.filter);
    final leading = _buildResultsLeading(visible);
    return SmoothCustomScrollView(
      key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
      controller: widget.controller,
      slivers: [
        ?leading,
        if (_maxPage != 1) _buildSliverPageSelector(),
        _buildResultsGrid(comics, visible: visible),
        if (_data[_page]!.length > 6 && _maxPage != 1)
          _buildSliverPageSelector(),
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }

  // Numbered mode may have jumped over pages. Show the contiguous prefix,
  // then fill the first gap before exposing any later cached results.
  ({List<Comic> rows, int next}) _continuousResults() {
    final rows = <Comic>[];
    var next = 1;
    while (true) {
      final page = _data[next];
      if (page == null) break;
      rows.addAll(page);
      next++;
    }
    return (rows: rows, next: next);
  }

  Widget buildContinuousMode() {
    if (_error != null && _data.isEmpty) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: NetworkError(
              withAppbar: false,
              message: _error!,
              retry: () {
                setState(() {
                  _error = null;
                });
              },
            ),
          ),
        ],
      );
    }
    if (_data[1] == null) {
      _loadPage(1);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    final (rows: comics, next: next) = _continuousResults();
    final visible = _visibility.visible(comics, _settings.filter);
    final hasMore = _maxPage == null || next <= _maxPage!;
    // The last tile of an earlier page must not keep fetching hidden pages.
    final manual =
        hasMore &&
        (visible.isEmpty ||
            !_data[next - 1]!.any((row) => identical(row, visible.last)));
    final generation = _generation;
    void requestNextPage() {
      if (!_isCurrent(generation) ||
          _loading[next] == true ||
          _data.containsKey(next)) {
        return;
      }
      setState(() => _error = null);
      unawaited(_loadPage(next));
    }

    final leading = _buildResultsLeading(visible);
    return SmoothCustomScrollView(
      key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
      controller: widget.controller,
      slivers: [
        ?leading,
        _buildResultsGrid(
          comics,
          visible: visible,
          onLastItemBuild: hasMore && !manual && _error == null
              ? () => unawaited(_loadPage(next))
              : null,
        ),
        if (_error != null)
          SliverToBoxAdapter(
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.error_outline),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!, maxLines: 3)),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: OutlinedButton(
                    onPressed: requestNextPage,
                    child: Text("Retry".tl),
                  ),
                ),
              ],
            ).paddingHorizontal(16).paddingVertical(8),
          )
        // A fully filtered result has no last tile to request another page.
        // Let the user advance once, even for sources with no known end.
        else if (manual && _loading[next] != true)
          SliverToBoxAdapter(
            child: Center(
              child: OutlinedButton.icon(
                onPressed: requestNextPage,
                icon: const Icon(Icons.arrow_forward),
                label: Text('Next page'.tl),
              ),
            ).paddingVertical(8),
          )
        else if (hasMore)
          const SliverListLoadingIndicator(),
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }
}

/// PageStorage is an in-memory UI snapshot, not a persisted data format. Active
/// requests belong to their original State and are never restored as loading.
class _ComicListSnapshot {
  _ComicListSnapshot({
    required this.maxPage,
    required Map<int, List<Comic>> data,
    required this.page,
    required this.error,
    required this.nextUrl,
  }) : data = Map.unmodifiable(data);

  final int? maxPage;
  final Map<int, List<Comic>> data;
  final int page;
  final String? error;
  final String? nextUrl;
}
