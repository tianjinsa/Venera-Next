import 'package:venera_next/features/history/history_scope.dart';
import 'package:flutter/material.dart';
import 'package:prism_ui/popup.dart' as prism;
import 'package:venera_next/components/mobile_collection_ui.dart';
import 'package:venera_next/components/mobile_choice.dart';
import 'package:venera_next/components/mobile_large_sheet.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:intl/intl.dart';
import 'package:venera_next/components/app_date_picker.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/button.dart';
import 'package:venera_next/components/menu.dart';
import 'package:venera_next/components/message.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/components/select.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/image_favorites/image_favorites_item.dart';
import 'package:venera_next/features/image_favorites/type.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/consts.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/extensions.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

class ImageFavoritesPage extends StatefulWidget {
  const ImageFavoritesPage({this.manager, super.key, this.initialKeyword});

  final String? initialKeyword;

  final ImageFavoriteManager? manager;

  @override
  State<ImageFavoritesPage> createState() => _ImageFavoritesPageState();
}

class _ImageFavoritesPageState extends SettingsSaveState<ImageFavoritesPage> {
  late ImageFavoriteManager _manager =
      widget.manager ?? HistoryScope.readImages(context);

  late ImageFavoriteSortType sortType;
  late TimeRange timeFilterSelect;
  late int numFilterSelect;

  // 所有的图片收藏
  List<ImageFavoritesComic> comics = [];

  late var controller = TextEditingController(
    text: widget.initialKeyword ?? "",
  );

  String get keyword => controller.text;

  // 进入关键词搜索模式
  bool searchMode = false;

  bool multiSelectMode = false;

  // 多选的时候选中的图片
  Map<ImageFavorite, bool> selectedImageFavorites = {};

  void update() {
    if (mounted) {
      setState(() {});
    }
  }

  int _refreshGeneration = 0;
  bool _loading = false;
  bool _deleting = false;
  Object? _loadError;
  List<ImageFavoritesComic> _loadedComics = [];

  Future<void> updateImageFavorites() async {
    final generation = ++_refreshGeneration;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final result = await _manager.getAll(searchMode ? keyword : null);
      if (!mounted || generation != _refreshGeneration) return;
      setState(() {
        _loadedComics = result;
        _loading = false;
        sortImageFavorites();
      });
    } catch (error, stack) {
      Log.error('Image Favorites', error, stack);
      if (!mounted || generation != _refreshGeneration) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  Future<void> deleteSelected() async {
    if (_deleting || selectedImageFavorites.isEmpty) return;
    final owner = _manager;
    bool current() => mounted && identical(owner, _manager);
    setState(() => _deleting = true);
    try {
      await owner.deleteImageFavorite(selectedImageFavorites.keys);
      if (!current()) return;
      setState(() {
        multiSelectMode = false;
        selectedImageFavorites.clear();
      });
    } catch (error, stack) {
      Log.error('Image Favorites', error, stack);
      if (mounted && identical(owner, _manager)) {
        context.showMessage(message: 'Error'.tl);
      }
    } finally {
      if (current()) setState(() => _deleting = false);
    }
  }

  void sortImageFavorites() {
    comics = List.of(_loadedComics);
    // 筛选到最终列表
    comics = comics.where((ele) {
      bool isFilter = true;
      if (timeFilterSelect != TimeRange.all) {
        isFilter = timeFilterSelect.contains(ele.time);
      }
      if (numFilterSelect != numFilterList[0]) {
        isFilter = ele.images.length > numFilterSelect;
      }
      return isFilter;
    }).toList();
    // 给列表排序
    switch (sortType) {
      case ImageFavoriteSortType.title:
        comics.sort((a, b) => a.title.compareTo(b.title));
      case ImageFavoriteSortType.timeAsc:
        comics.sort((a, b) => a.time.compareTo(b.time));
      case ImageFavoriteSortType.timeDesc:
        comics.sort((a, b) => b.time.compareTo(a.time));
      case ImageFavoriteSortType.maxFavorites:
        comics.sort((a, b) => b.images.length.compareTo(a.images.length));
      case ImageFavoriteSortType.favoritesCompareComicPages:
        comics.sort((a, b) {
          double tempA = a.images.length / a.maxPageFromEp;
          double tempB = b.images.length / b.maxPageFromEp;
          return tempB.compareTo(tempA);
        });
    }
  }

  @override
  void initState() {
    if (widget.initialKeyword != null) {
      searchMode = true;
    }
    sortType =
        ImageFavoriteSortType.values.firstWhereOrNull(
          (e) => e.value == appdata.implicitData["image_favorites_sort"],
        ) ??
        ImageFavoriteSortType.title;
    timeFilterSelect = TimeRange.fromString(
      appdata.implicitData["image_favorites_time_filter"],
    );
    numFilterSelect =
        appdata.implicitData["image_favorites_number_filter"] ??
        numFilterList[0];
    updateImageFavorites();
    _manager.addListener(updateImageFavorites);
    super.initState();
  }

  @override
  void didUpdateWidget(ImageFavoritesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.manager ?? HistoryScope.readImages(context);
    if (identical(next, _manager)) return;
    _manager.removeListener(updateImageFavorites);
    _manager = next;
    _deleting = false;
    multiSelectMode = false;
    selectedImageFavorites.clear();
    _loadedComics = [];
    comics = [];
    _manager.addListener(updateImageFavorites);
    updateImageFavorites();
  }

  @override
  void dispose() {
    _manager.removeListener(updateImageFavorites);
    scrollController.dispose();
    controller.dispose();
    super.dispose();
  }

  Widget buildMultiSelectMenu() {
    return MenuButton(
      entries: [
        MenuEntry(
          icon: Icons.delete_outline,
          text: "Delete".tl,
          onClick: deleteSelected,
        ),
      ],
    );
  }

  var scrollController = ScrollController();

  void selectAll() {
    for (var c in comics) {
      for (var i in c.images) {
        selectedImageFavorites[i] = true;
      }
    }
    update();
  }

  void deSelect() {
    setState(() {
      selectedImageFavorites.clear();
    });
  }

  void addSelected(ImageFavorite i) {
    if (selectedImageFavorites[i] == null) {
      selectedImageFavorites[i] = true;
    } else {
      selectedImageFavorites.remove(i);
    }
    if (selectedImageFavorites.isEmpty) {
      multiSelectMode = false;
    } else {
      multiSelectMode = true;
    }
    update();
  }

  void _saveMobileSort(ImageFavoriteSortType value) {
    if (!acceptsSettingsChanges || savingSettings || hasSettingsSaveError) {
      return;
    }
    saveSetting(
      'image_favorites_sort',
      () => appdata.updateImplicit((draft) {
        draft['image_favorites_sort'] = value.value;
      }),
      onSaved: () {
        setState(() {
          sortType = value;
          sortImageFavorites();
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MobileUi.enabledOf(context);
    List<Widget> selectActions = [
      IconButton(
        icon: const Icon(Icons.select_all),
        tooltip: "Select All".tl,
        onPressed: selectAll,
      ),
      IconButton(
        icon: const Icon(Icons.deselect),
        tooltip: "Deselect".tl,
        onPressed: deSelect,
      ),
      buildMultiSelectMenu(),
    ];

    void closeSearch() {
      controller.clear();
      setState(() => searchMode = false);
      updateImageFavorites();
    }

    prism.PopupMenuItem selectEntry() => collectionSelectionEntry(
      comics.isEmpty || _loading || _deleting
          ? null
          : () {
              if (mounted && !_loading && !_deleting && comics.isNotEmpty) {
                setState(() => multiSelectMode = true);
              }
            },
    );

    var scrollWidget = SmoothCustomScrollView(
      controller: scrollController,
      slivers: [
        if (!multiSelectMode && (mobile || !searchMode))
          SliverAppbar(
            mobileSearch: mobile
                ? CollectionBarSearch(
                    open: searchMode,
                    controller: controller,
                    onOpen: () => setState(() => searchMode = true),
                    onClose: closeSearch,
                    onChanged: (_) => updateImageFavorites(),
                    more: MobileMenuButton(items: [selectEntry()]),
                  )
                : null,
            title: Text("Image Favorites".tl),
            mobileMore: !mobile
                ? null
                : savingSettings || hasSettingsSaveError
                ? MobileToolbarButton(
                    label: (hasSettingsSaveError ? 'Retry' : 'Save').tl,
                    icon: const Icon(Icons.refresh),
                    onPressed: savingSettings ? null : retrySettingsSave,
                  )
                : MobileMenuButton(
                    items: [
                      selectEntry(),
                      prism.PopupMenuItem(
                        label: 'Sort'.tl,
                        subItems: [
                          for (final value in ImageFavoriteSortType.values)
                            collectionOption(
                              label: value.value.tl,
                              value: value,
                              current: sortType,
                              onSelected: _saveMobileSort,
                            ),
                        ],
                      ),
                      prism.PopupMenuItem(
                        label: 'Filter'.tl,
                        onPressed: () => sort(filterOnly: true),
                      ),
                    ],
                  ),
            actions: mobile
                ? null
                : [
                    Tooltip(
                      message: "Search".tl,
                      child: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: () {
                          setState(() {
                            searchMode = true;
                          });
                        },
                      ),
                    ),
                    Tooltip(
                      message: "Sort".tl,
                      child: IconButton(
                        isSelected:
                            timeFilterSelect != TimeRange.all ||
                            numFilterSelect != numFilterList[0],
                        icon: const Icon(Icons.sort_rounded),
                        onPressed: sort,
                      ),
                    ),
                    Tooltip(
                      message: multiSelectMode
                          ? "Exit Multi-Select".tl
                          : "Multi-Select".tl,
                      child: IconButton(
                        icon: const Icon(Icons.checklist),
                        onPressed: () {
                          setState(() {
                            multiSelectMode = !multiSelectMode;
                          });
                        },
                      ),
                    ),
                  ],
          )
        else if (multiSelectMode)
          SliverAppbar(
            leading: Tooltip(
              message: "Cancel".tl,
              child: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() {
                    multiSelectMode = false;
                    selectedImageFavorites.clear();
                  });
                },
              ),
            ),
            title: Text(selectedImageFavorites.length.toString()),
            mobileMore: mobile && selectedImageFavorites.isNotEmpty
                ? MobileToolbarButton(
                    label: 'Delete'.tl,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _deleting ? null : deleteSelected,
                  )
                : null,
            actions: mobile
                ? [
                    collectionShortcut(
                      context,
                      label: 'Select All'.tl,
                      icon: const Icon(Icons.select_all),
                      onPressed: _deleting ? null : selectAll,
                    ),
                    collectionShortcut(
                      context,
                      label: 'Deselect'.tl,
                      icon: const Icon(Icons.deselect),
                      onPressed: _deleting ? null : deSelect,
                    ),
                  ]
                : selectActions,
          )
        else if (searchMode)
          SliverAppbar(
            leading: Tooltip(
              message: "Cancel".tl,
              child: IconButton(
                icon: const Icon(Icons.close),
                onPressed: closeSearch,
              ),
            ),
            title: TextField(
              autofocus: true,
              controller: controller,
              decoration: InputDecoration(
                hintText: "Search".tl,
                border: InputBorder.none,
              ),
              onChanged: (v) {
                updateImageFavorites();
              },
            ),
          ),
        if (_loading || _deleting)
          const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (_loadError != null)
          SliverToBoxAdapter(
            child: TextButton.icon(
              onPressed: updateImageFavorites,
              icon: const Icon(Icons.refresh),
              label: Text('Retry'.tl),
            ),
          ),
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            return ImageFavoritesItem(
              manager: _manager,
              imageFavoritesComic: comics[index],
              selectedImageFavorites: selectedImageFavorites,
              addSelected: addSelected,
              multiSelectMode: multiSelectMode,
            );
          }, childCount: comics.length),
        ),
        SliverPadding(padding: EdgeInsets.only(top: context.padding.bottom)),
      ],
    );
    Widget body = Scrollbar(
      controller: scrollController,
      thickness: App.isDesktop ? 8 : 12,
      radius: const Radius.circular(8),
      interactive: true,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: context.width > changePoint
            ? scrollWidget.paddingHorizontal(8)
            : scrollWidget,
      ),
    );
    return PopScope(
      canPop: !multiSelectMode && !searchMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (multiSelectMode) {
          setState(() {
            multiSelectMode = false;
            selectedImageFavorites.clear();
          });
        } else if (searchMode) {
          closeSearch();
        }
      },
      child: body,
    );
  }

  void sort({bool filterOnly = false}) {
    // The phone menu exposes sorting separately; its filter form needs only
    // one scroll owner, not a single tab in a two-tab dialog.
    final sheet = filterOnly && MobileUi.enabledOf(context);
    Widget form(BuildContext _) => _ImageFavoritesDialog(
      initSortType: sortType,
      filterOnly: filterOnly,
      mobileSheet: sheet,
      initTimeFilterSelect: timeFilterSelect,
      initNumFilterSelect: numFilterSelect,
      updateConfig: (sort, range, number) {
        if (!mounted) return;
        setState(() {
          sortType = sort;
          timeFilterSelect = range;
          numFilterSelect = number;
          sortImageFavorites();
        });
      },
    );
    if (sheet) {
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(mobileLargeSheetRoute<void>(context: context, builder: form));
    } else {
      showDialog<void>(context: context, builder: form);
    }
  }
}

class _ImageFavoritesDialog extends StatefulWidget {
  const _ImageFavoritesDialog({
    required this.initSortType,
    this.filterOnly = false,
    this.mobileSheet = false,
    required this.initTimeFilterSelect,
    required this.initNumFilterSelect,
    required this.updateConfig,
  });

  final ImageFavoriteSortType initSortType;
  final bool filterOnly;
  final bool mobileSheet;
  final TimeRange initTimeFilterSelect;
  final int initNumFilterSelect;
  final void Function(ImageFavoriteSortType, TimeRange, int) updateConfig;

  @override
  State<_ImageFavoritesDialog> createState() => _ImageFavoritesDialogState();
}

class _ImageFavoritesDialogState extends State<_ImageFavoritesDialog> {
  List<String> get optionTypes =>
      widget.filterOnly ? ['Filter'] : ['Sort', 'Filter'];
  late var sortType = widget.initSortType;
  late var numFilter = widget.initNumFilterSelect;
  late TimeRangeType timeRangeType;
  DateTime? start;
  DateTime? end;
  TimeRange? _unchangedRollingRange;

  TimeRange? get _selectedTimeRange {
    if (timeRangeType == TimeRangeType.custom) {
      if (_unchangedRollingRange != null) return _unchangedRollingRange;
      final first = start, last = end;
      if (first == null || last == null || first.isAfter(last)) return null;
      return TimeRange(end: last, duration: last.difference(first));
    }
    return switch (timeRangeType) {
      TimeRangeType.all => TimeRange.all,
      TimeRangeType.lastWeek => TimeRange.lastWeek,
      TimeRangeType.lastMonth => TimeRange.lastMonth,
      TimeRangeType.lastHalfYear => TimeRange.lastHalfYear,
      TimeRangeType.lastYear => TimeRange.lastYear,
      TimeRangeType.custom => null,
    };
  }

  @override
  void initState() {
    super.initState();
    timeRangeType = switch (widget.initTimeFilterSelect) {
      TimeRange.all => TimeRangeType.all,
      TimeRange.lastWeek => TimeRangeType.lastWeek,
      TimeRange.lastMonth => TimeRangeType.lastMonth,
      TimeRange.lastHalfYear => TimeRangeType.lastHalfYear,
      TimeRange.lastYear => TimeRangeType.lastYear,
      _ => TimeRangeType.custom,
    };
    if (timeRangeType == TimeRangeType.custom) {
      final initial = widget.initTimeFilterSelect;
      // Non-preset rolling ranges remain rolling until a date is edited.
      if (initial.end == null) _unchangedRollingRange = initial;
      end = initial.end ?? DateTime.now();
      start = end!.subtract(widget.initTimeFilterSelect.duration);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedRange = _selectedTimeRange;
    final filters = Column(
      children: [
        if (widget.mobileSheet)
          MobileChoiceRow(
            title: Text('Time Filter'.tl),
            choice: MobileChoice<TimeRangeType>(
              label: 'Time Filter'.tl,
              value: timeRangeType,
              options: [
                for (final e in TimeRangeType.values)
                  MobileChoiceOption(e, e.value.tl),
              ],
              onChanged: (value) => setState(() => timeRangeType = value),
            ),
          )
        else
          ListTile(
            title: Text("Time Filter".tl),
            trailing: Select(
              current: timeRangeType.value.tl,
              values: TimeRangeType.values.map((e) => e.value.tl).toList(),
              minWidth: 64,
              onTap: (index) {
                setState(() {
                  timeRangeType = TimeRangeType.values[index];
                });
              },
            ),
          ),
        if (timeRangeType == TimeRangeType.custom)
          Column(
            children: [
              ListTile(
                title: Text("Start Time".tl),
                trailing: TextButton(
                  onPressed: () async {
                    final last = end ?? DateTime.now();
                    final initial = start ?? last;
                    final minimum = DateTime(2000);
                    final date = await showAppDatePicker(
                      context: context,
                      initialDate: initial,
                      firstDate: initial.isBefore(minimum) ? initial : minimum,
                      lastDate: last,
                    );
                    if (date != null &&
                        mounted &&
                        timeRangeType == TimeRangeType.custom) {
                      setState(() {
                        _unchangedRollingRange = null;
                        start = date;
                      });
                    }
                  },
                  child: Text(
                    start == null
                        ? "Select Date".tl
                        : DateFormat("yyyy-MM-dd").format(start!),
                  ),
                ),
              ),
              ListTile(
                title: Text("End Time".tl),
                trailing: TextButton(
                  onPressed: () async {
                    final initial = end ?? start ?? DateTime.now();
                    final minimum = start ?? DateTime(2000);
                    final today = DateTime.now();
                    final date = await showAppDatePicker(
                      context: context,
                      initialDate: initial,
                      firstDate: initial.isBefore(minimum) ? initial : minimum,
                      lastDate: initial.isAfter(today) ? initial : today,
                    );
                    if (date != null &&
                        mounted &&
                        timeRangeType == TimeRangeType.custom) {
                      setState(() {
                        _unchangedRollingRange = null;
                        end = date;
                      });
                    }
                  },
                  child: Text(
                    end == null
                        ? "Select Date".tl
                        : DateFormat("yyyy-MM-dd").format(end!),
                  ),
                ),
              ),
            ],
          ),
        if (widget.mobileSheet)
          MobileChoiceRow(
            title: Text('Image Favorites Greater Than'.tl),
            choice: MobileChoice<int>(
              label: 'Image Favorites Greater Than'.tl,
              value: numFilter,
              options: [
                for (final e in numFilterList)
                  MobileChoiceOption(e, e.toString()),
              ],
              onChanged: (value) => setState(() => numFilter = value),
            ),
          )
        else
          ListTile(
            title: Text("Image Favorites Greater Than".tl),
            trailing: Select(
              current: numFilter.toString(),
              values: numFilterList.map((e) => e.toString()).toList(),
              minWidth: 64,
              onTap: (index) {
                setState(() {
                  numFilter = numFilterList[index];
                });
              },
            ),
          ),
      ],
    );
    final confirm = FilledButton(
      onPressed: selectedRange == null
          ? null
          : () {
              if (ModalRoute.of(context)?.isCurrent != true) return;
              appdata.implicitData["image_favorites_sort"] = sortType.value;
              final timeRange = selectedRange;
              appdata.implicitData["image_favorites_time_filter"] = timeRange
                  .toString();
              appdata.implicitData["image_favorites_number_filter"] = numFilter;
              appdata.writeImplicitData();
              if (mounted) {
                Navigator.pop(context);
                widget.updateConfig(sortType, timeRange, numFilter);
              }
            },
      child: Text("Confirm".tl),
    );
    if (widget.mobileSheet) {
      return MobileChoiceSheetFrame(
        title: 'Filter'.tl,
        onClose: () => Navigator.pop(context),
        child: ListView(
          primary: true,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          children: [
            filters,
            const SizedBox(height: 12),
            Align(alignment: AlignmentDirectional.centerEnd, child: confirm),
          ],
        ),
      );
    }
    Widget tabBar = Material(
      borderRadius: BorderRadius.circular(8),
      child: AppTabBar(
        key: PageStorageKey(optionTypes),
        tabs: optionTypes.map((e) => Tab(text: e.tl, key: Key(e))).toList(),
      ),
    ).paddingTop(context.padding.top);
    return ContentDialog(
      content: DefaultTabController(
        length: optionTypes.length,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            tabBar,
            TabViewBody(
              children: [
                if (!widget.filterOnly)
                  RadioGroup<ImageFavoriteSortType>(
                    groupValue: sortType,
                    onChanged: (v) {
                      setState(() {
                        sortType = v ?? sortType;
                      });
                    },
                    child: Column(
                      children: ImageFavoriteSortType.values
                          .map(
                            (e) => RadioListTile<ImageFavoriteSortType>(
                              title: Text(e.value.tl),
                              value: e,
                            ),
                          )
                          .toList(),
                    ),
                  ),
                filters,
              ],
            ),
          ],
        ),
      ),
      actions: [confirm],
    );
  }
}
