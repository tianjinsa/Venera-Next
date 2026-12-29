import 'dart:async';

import 'package:venera_next/features/comic_widgets/comic_blocking.dart';
import 'package:venera_next/features/comic_widgets/keyword_hidden_notice.dart';
import 'package:venera_next/network/request_scope.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/global_preference_store.dart';
import "package:flutter/material.dart";
import 'package:shimmer_animation/shimmer_animation.dart';
import "package:venera_next/components/appbar.dart";
import "package:venera_next/components/gesture.dart";
import 'package:venera_next/components/mobile_content_surface.dart';
import 'package:venera_next/components/mobile_search_route.dart';
import 'package:venera_next/components/mobile_setting_row.dart';
import 'package:venera_next/components/mobile_ui.dart';
import "package:venera_next/components/scroll.dart";
import "package:venera_next/features/comic_widgets/comic_widgets.dart";
import "package:venera_next/foundation/appdata.dart";
import "package:venera_next/foundation/context.dart";
import "package:venera_next/features/comic_source/comic_source.dart";
import "package:venera_next/foundation/translations.dart";
import "package:venera_next/foundation/widget_utils.dart";

import 'mobile_search_widgets.dart';
import "search_result_page.dart";

class AggregatedSearchPage extends StatefulWidget {
  const AggregatedSearchPage({super.key, required this.keyword});

  final String keyword;

  @override
  State<AggregatedSearchPage> createState() => _AggregatedSearchPageState();
}

class _AggregatedSearchPageState extends State<AggregatedSearchPage> {
  late final List<ComicSource> sources;
  late ComicBlockFilter _filter;

  void _settingsChanged() {
    final next = ComicBlockFilter.fromSettings(appdata.settings);
    if (!identical(next, _filter)) setState(() => _filter = next);
  }

  @override
  void dispose() {
    appdata.settings.removeListener(_settingsChanged);
    super.dispose();
  }

  late final SearchBarController controller;

  var _keyword = "";

  @override
  void initState() {
    super.initState();
    _filter = ComicBlockFilter.fromSettings(appdata.settings);
    appdata.settings.addListener(_settingsChanged);
    final available = {
      for (final source in ComicSource.all())
        if (source.searchPageData != null) source.key: source,
    };
    final settings =
        GlobalPreferenceStore(
          appdata.settings,
        ).read(DiscoveryPreferences.searchSources) ??
        const <String>[];
    sources = [for (final key in settings.toSet()) ?available[key]];
    _keyword = widget.keyword;
    controller = SearchBarController(
      currentText: widget.keyword,
      onSearch: (text) {
        setState(() {
          _keyword = text;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scroll = SmoothCustomScrollView(
      slivers: [
        SliverSearchBar(controller: controller),
        SliverList(
          key: ValueKey(_keyword),
          delegate: SliverChildBuilderDelegate((context, index) {
            final source = sources[index];
            return _SliverSearchResult(
              key: ValueKey(source.key),
              source: source,
              keyword: _keyword,
              filter: _filter,
            );
          }, childCount: sources.length),
        ),
      ],
    );
    return MobileUi.enabledOf(context) ? Scaffold(body: scroll) : scroll;
  }
}

class _SliverSearchResult extends StatefulWidget {
  const _SliverSearchResult({
    required this.source,
    required this.keyword,
    required this.filter,
    super.key,
  });

  final ComicSource source;
  final ComicBlockFilter filter;

  final String keyword;

  @override
  State<_SliverSearchResult> createState() => _SliverSearchResultState();
}

class _SliverSearchResultState extends State<_SliverSearchResult>
    with AutomaticKeepAliveClientMixin {
  bool isLoading = true;

  static const _kComicHeight = 162.0;

  double get _comicWidth => _kComicHeight * 0.7;

  static const _kLeftPadding = 16.0;

  final _request = RequestScope();
  final _visibility = ComicBlockCache();
  List<Comic> _all = const [];
  List<Comic> _visible = const [];
  String? error;

  Future<void> _load() async {
    try {
      final data = widget.source.searchPageData;
      if (data == null || (data.loadPage == null && data.loadNext == null)) {
        error = 'Unknown error'.tl;
        isLoading = false;
        return;
      }
      final options = [
        for (final option in data.searchOptions ?? const <SearchOptions>[])
          option.defaultValue,
      ];
      final result = await _request.run(
        () => data.loadPage != null
            ? data.loadPage!(widget.keyword, 1, options)
            : data.loadNext!(widget.keyword, null, options),
      );
      if (!mounted || _request.isCancelled) return;
      setState(() {
        error = result.errorMessage;
        if (!result.error) {
          _all = result.data;
          _visible = _visibility.visible(_all, widget.filter);
        }
        isLoading = false;
      });
    } catch (failure) {
      if (!mounted || _request.isCancelled) return;
      setState(() {
        error = failure.toString();
        isLoading = false;
      });
    } finally {
      _request.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_SliverSearchResult oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.filter, oldWidget.filter)) {
      _visible = _visibility.visible(_all, widget.filter);
    }
  }

  @override
  void dispose() {
    // The keyword owns this sliver. Retire its source requests when the
    // query is replaced or closed, including offscreen keep-alive rows.
    if (isLoading) _request.cancel();
    super.dispose();
  }

  Widget buildPlaceHolder() {
    return Container(
      height: _kComicHeight,
      width: _comicWidth,
      margin: const EdgeInsets.only(left: _kLeftPadding),
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }

  Widget buildComic(Comic c) {
    return SimpleComicTile(
      comic: c,
      withTitle: true,
    ).paddingLeft(_kLeftPadding).paddingBottom(2);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final message = error?.startsWith("CloudflareException") == true
        ? "Cloudflare verification required".tl
        : error ?? "No search results found".tl;
    Widget destination() =>
        SearchResultPage(text: widget.keyword, sourceKey: widget.source.key);
    final mobile = MobileUi.enabledOf(context);
    final heading = mobile
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: MobileSearchAnchor(
              builder: (origin) => MobileSearchRow(
                title: widget.source.name,
                leading: const Icon(Icons.travel_explore, size: 20),
                trailing: const SettingDisclosure(),
                onTap: () => pushSearchFrom<void>(origin, destination),
              ),
            ),
          )
        : ListTile(
            mouseCursor: SystemMouseCursors.click,
            title: Text(widget.source.name),
          );
    return ClickInkWell(
      onTap: () => context.to<void>(destination),
      child: Column(
        children: [
          heading,
          if (_visible.length < _all.length)
            KeywordHiddenNotice(
              count: _all.length - _visible.length,
              comics: () => _all,
            ),
          if (isLoading)
            SizedBox(
              height: _kComicHeight,
              width: double.infinity,
              child: Shimmer(
                child: LayoutBuilder(
                  builder: (context, constrains) {
                    var itemWidth = _comicWidth + _kLeftPadding;
                    var items = (constrains.maxWidth / itemWidth).ceil();
                    return Stack(
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          child: Row(
                            children: List.generate(
                              items,
                              (index) => buildPlaceHolder(),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            )
          else if (_visible.isEmpty)
            if (mobile)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: MobileContentSurface(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(message),
                  ),
                ),
              )
            else
              SizedBox(
                height: _kComicHeight,
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.error_outline),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                  ],
                ).paddingHorizontal(16),
              )
          else
            SizedBox(
              height: _kComicHeight,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _visible.length,
                itemBuilder: (_, index) => buildComic(_visible[index]),
              ),
            ),
        ],
      ).paddingBottom(16),
    );
  }

  @override
  bool get wantKeepAlive => true;
}
