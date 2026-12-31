import 'package:venera_next/components/comic_cover.dart';
import 'package:venera_next/foundation/comic_cover.dart';
import 'package:venera_next/features/history/history_scope.dart';
import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/components/file_save_task.dart';
import 'package:venera_next/network/request_scope.dart';

import 'dart:async';

import 'package:venera_next/foundation/app.dart';
import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:flutter/services.dart';
import 'package:shimmer_animation/shimmer_animation.dart';
import 'package:venera_next/routing/local_reading.dart';
import 'package:venera_next/routing/page_replacement.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/gesture.dart';
import 'package:venera_next/components/image_save_binding.dart';
import 'package:venera_next/components/image.dart';
import 'package:venera_next/components/layout.dart';
import 'package:venera_next/components/loading.dart';
import 'package:venera_next/components/menu.dart';
import 'package:venera_next/components/mobile_search_route.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/features/comic_details/action_button.dart';
import 'package:venera_next/features/comic_details/actions.dart';
import 'package:venera_next/features/comic_details/chapters.dart';
import 'package:venera_next/features/comic_details/comments_preview.dart';
import 'package:venera_next/features/comic_details/cover_viewer.dart';
import 'package:venera_next/features/comic_details/thumbnails.dart';
import 'package:venera_next/foundation/app_locale.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/consts.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';
import 'package:venera_next/features/local_comics/local_comics.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/features/reader/reader.dart';
import 'package:venera_next/foundation/image_provider/read_image.dart';
import 'package:venera_next/foundation/image_save_work.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';
import 'package:venera_next/network/image_stream.dart';
import 'package:venera_next/network/images.dart';

bool isReadOnlyComicInfoNamespace(String namespace) {
  final key = namespace.trim().toLowerCase();
  const readOnlyNamespaces = {
    'views',
    'view',
    'view count',
    'view_count',
    'viewcount',
    '浏览量',
    '浏览次数',
    '观看数',
    '觀看數',
    '阅读量',
    '閱讀量',
    '更新',
    '最後更新',
    '最后更新',
    'update',
    'last update',
  };
  return readOnlyNamespaces.contains(key);
}

class ComicPage extends StatefulWidget {
  const ComicPage({
    super.key,
    required this.id,
    required this.sourceKey,
    this.cover,
    this.title,
    this.heroID,
  });

  final String id;

  final String sourceKey;

  final String? cover;

  final String? title;

  final int? heroID;

  @override
  State<ComicPage> createState() => _ComicPageState();
}

class _ComicPageState extends LoadingState<ComicPage, ComicDetails>
    with ComicPageActions, ContextMenuOwner {
  RequestScope? _coverRefresh;
  int _coverRevision = 0;

  @override
  Object? get contextMenuIdentity => data;
  late final _saves = ImageSaveWork(
    deliver: (bytes, filename, checkStop) => saveFileForWindow(
      context,
      data: bytes,
      filename: filename,
      checkStop: checkStop,
    ),
    onError: (error, stack) {
      Log.error('Image save', error, stack);
      if (mounted) context.showMessage(message: 'Error'.tl);
    },
  );

  @override
  Widget build(BuildContext context) {
    contextMenus.revalidate();
    return ImageSaveBinding(work: _saves, child: super.build(context));
  }

  @override
  History? history;

  final scrollController = ScrollController();
  final _showAppbarTitle = ValueNotifier(false);
  final _showFAB = ValueNotifier(false);

  @override
  void onReadEnd() {
    history ??= HistoryScope.read(
      context,
    ).find(widget.id, ComicType(widget.sourceKey.hashCode));
    update();
  }

  @override
  Widget buildLoading() {
    return _ComicPageLoadingPlaceHolder(
      cover: widget.cover,
      title: widget.title,
      sourceKey: widget.sourceKey,
      cid: widget.id,
      heroID: widget.heroID,
    );
  }

  @override
  Widget buildError() {
    final isDownloaded =
        LocalManager().find(widget.id, ComicType.fromKey(widget.sourceKey)) !=
        null;
    Widget? action;
    if (isDownloaded) {
      action = FilledButton.tonal(
        child: Text("Read".tl),
        onPressed: () {
          final localComic = LocalManager().find(
            widget.id,
            ComicType.fromKey(widget.sourceKey),
          );
          if (localComic == null) {
            context.showMessage(message: "Local comic not found".tl);
            return;
          }
          openLocalComic(localComic);
        },
      );
    }
    return NetworkError(message: error!, retry: retry, action: action);
  }

  @override
  void initState() {
    scrollController.addListener(onScroll);
    super.initState();
  }

  @override
  void didUpdateWidget(ComicPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.sourceKey != widget.sourceKey ||
        oldWidget.cover != widget.cover) {
      _coverRefresh?.cancel();
      _coverRefresh = null;
      _coverRevision = 0;
    }
    if (oldWidget.id != widget.id || oldWidget.sourceKey != widget.sourceKey) {
      isFirst = true;
      retry();
    }
  }

  @override
  void dispose() {
    _coverRefresh?.cancel();
    scrollController.removeListener(onScroll);
    scrollController.dispose();
    _showFAB.dispose();
    _showAppbarTitle.dispose();
    super.dispose();
  }

  @override
  bool isComicActive(ComicDetails value) => mounted && identical(data, value);

  @override
  void update() {
    if (mounted) setState(() {});
  }

  @override
  ComicDetails get comic => data!;

  void onScroll() {
    final position = scrollController.position;
    final offset = position.pixels - position.minScrollExtent;
    _showFAB.value = offset > 0;
    _showAppbarTitle.value = offset > 100;
  }

  var isFirst = true;

  @override
  Widget buildContent(BuildContext context, ComicDetails data) {
    return ValueListenableBuilder<bool>(
      valueListenable: _showFAB,
      builder: (context, visible, body) => Scaffold(
        floatingActionButton: visible
            ? FloatingActionButton(
                onPressed: () {
                  scrollController.animateTo(
                    0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.ease,
                  );
                },
                child: const Icon(Icons.arrow_upward),
              )
            : null,
        body: body,
      ),
      child: SmoothCustomScrollView(
        controller: scrollController,
        slivers: [
          ...buildTitle(),
          buildActions(),
          buildDescription(),
          buildInfo(),
          buildChapters(),
          buildComments(),
          buildThumbnails(),
          buildRecommend(),
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: context.padding.bottom + 80,
            ), // Add additional padding for FAB
          ),
        ],
      ),
    );
  }

  @override
  Future<Res<ComicDetails>> loadData(RequestScope scope) async {
    if (widget.sourceKey == 'local') {
      var localComic = LocalManager().find(widget.id, ComicType.local);
      if (localComic == null) {
        return const Res.error('Local comic not found');
      }
      var history = HistoryScope.read(context).find(widget.id, ComicType.local);
      if (isFirst) {
        final pageContext = context;
        Future.microtask(() {
          if (!pageContext.mounted || scope.isCancelled) return;
          final onClosed = ReaderSessionScope.onClosedOf(pageContext);
          replaceWithRootPage(pageContext, (_) {
            return Reader(
              onClosed: onClosed,
              type: ComicType.local,
              cid: localComic.id,
              name: localComic.title,
              chapters: localComic.chapters,
              initialPage: history?.page,
              initialChapter: history?.ep,
              initialChapterGroup: history?.group,
              history:
                  history ??
                  History.fromModel(model: localComic, ep: 0, page: 0),
              author: localComic.subTitle ?? '',
              tags: localComic.tags,
            );
          });
        });
        isFirst = false;
      }
      await scope.wait(const Duration(milliseconds: 200));
      return const Res.error('Local comic');
    }
    var comicSource = ComicSource.find(widget.sourceKey);
    if (comicSource == null) {
      return const Res.error('Comic source not found');
    }
    isAddToLocalFav = FavoritesScope.read(
      context,
    ).isExist(widget.id, ComicType(widget.sourceKey.hashCode));
    history = HistoryScope.read(
      context,
    ).find(widget.id, ComicType(widget.sourceKey.hashCode));
    return comicSource.loadComicInfo!(widget.id);
  }

  @override
  Future<void> onDataLoaded(RequestScope scope) async {
    isLiked = comic.isLiked ?? false;
    isFavorite = comic.isFavorite ?? false;
    // For sources with multi-folder favorites, prefer querying folders to get accurate favorite status
    // Some sources may not set isFavorite reliably when multi-folder is enabled
    if (comicSource.favoriteData?.loadFolders != null && comicSource.isLogged) {
      var res = await comicSource.favoriteData!.loadFolders!(comic.id);
      scope.check();
      if (!res.error) {
        if (res.subData is List) {
          var list = List<String>.from(res.subData);
          isFavorite = list.isNotEmpty;
          update();
        }
      }
    }
  }

  Iterable<Widget> buildTitle() sync* {
    final mobile = MobileUi.enabledOf(context);
    yield SliverAppbar(
      title: ValueListenableBuilder<bool>(
        valueListenable: _showAppbarTitle,
        builder: (context, visible, title) => AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 200),
          child: title,
        ),
        child: Text(comic.title),
      ),
      actions: [
        if (!mobile)
          IconButton(
            onPressed: () => showMoreActions(refreshCover: _coverRefreshAction),
            icon: const Icon(Icons.more_horiz),
          ),
      ],
      mobileMore: mobile
          ? buildMobileMoreActions(refreshCover: _coverRefreshAction)
          : null,
    );

    yield const SliverPadding(padding: EdgeInsets.only(top: 8));

    yield SliverLazyToBoxAdapter(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 16),
          GestureDetector(
            onTap: () => _viewCover(context),
            onLongPress: () => _saveCover(context),
            child: Hero(
              tag: "cover${widget.heroID}",
              child: Container(
                decoration: BoxDecoration(
                  color: context.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: context.colorScheme.outlineVariant,
                      blurRadius: 1,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                height: 144,
                width: 144 * 0.72,
                clipBehavior: Clip.antiAlias,
                child: _cover == null
                    ? const SizedBox()
                    : ComicCoverImage(
                        key: ValueKey(_coverRevision),
                        sourceKey: widget.sourceKey,
                        id: widget.id,
                        url: _cover!,
                        image: _coverProvider!,
                        waitForFrame: true,
                        builder: (image, ready) => AnimatedImage(
                          image: image,
                          gaplessPlayback: true,
                          onFirstFrame: ready,
                          onError: (_, _) => ready(),
                          width: double.infinity,
                          height: double.infinity,
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(comic.title, style: ts.s18),
                if (comic.subTitle != null)
                  SelectableText(
                    comic.subTitle!,
                    style: ts.s14,
                  ).paddingVertical(4),
                Text(
                  (ComicSource.find(comic.sourceKey)?.name) ?? '',
                  style: ts.s12,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildActions() {
    bool hasHistory = history != null && (history!.ep > 1 || history!.page > 1);
    bool hasUpdate = FavoritesScope.read(
      context,
    ).hasNewUpdate(comic.id, comic.comicType);

    Widget buildMainButtonChild(IconData icon, String text) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      );
    }

    Widget mainButton({
      required IconData icon,
      required String title,
      required VoidCallback onPressed,
      bool secondary = false,
    }) {
      final child = buildMainButtonChild(icon, title);
      if (MobileUi.enabledOf(context)) {
        // Keep page actions opaque: covers and thumbnails already own
        // their image layers, and only floating chrome needs glass.
        if (secondary) {
          return prism.OutlinedButton(
            style: const prism.ButtonStyle(minimumSize: Size(64, 44)),
            onPressed: onPressed,
            child: child,
          );
        }
        return prism.FilledButton(
          style: const prism.ButtonStyle(minimumSize: Size(64, 44)),
          onPressed: onPressed,
          child: child,
        );
      }
      return secondary
          ? FilledButton.tonal(onPressed: onPressed, child: child)
          : FilledButton(onPressed: onPressed, child: child);
    }

    return SliverLazyToBoxAdapter(
      child: Column(
        children: [
          ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              if (data!.isLiked != null)
                ComicDetailActionButton(
                  icon: const Icon(Icons.favorite_border),
                  activeIcon: const Icon(Icons.favorite),
                  isActive: isLiked,
                  text:
                      ((data!.likesCount != null)
                              ? (data!.likesCount! + (isLiked ? 1 : 0))
                              : (isLiked ? 'Liked'.tl : 'Like'.tl))
                          .toString(),
                  isLoading: isLiking,
                  onPressed: likeOrUnlike,
                  iconColor: context.useTextColor(Colors.red),
                ),
              ComicDetailActionButton(
                icon: const Icon(Icons.bookmark_outline_outlined),
                activeIcon: const Icon(Icons.bookmark),
                isActive: isFavorite || isAddToLocalFav,
                text: 'Favorite'.tl,
                onPressed: openFavPanel,
                onLongPressed: quickFavorite,
                iconColor: context.useTextColor(Colors.purple),
              ),
              buildReadLaterAction(),
              if (comicSource.commentsLoader != null)
                ComicDetailActionButton(
                  icon: const Icon(Icons.comment),
                  text: (comic.commentCount ?? 'Comments'.tl).toString(),
                  onPressed: showComments,
                  iconColor: context.useTextColor(Colors.green),
                ),
              ComicDetailActionButton(
                icon: Icon(App.isHarmonyOS ? Icons.copy : Icons.share),
                text: App.isHarmonyOS ? 'Copy'.tl : 'Share'.tl,
                onPressed: share,
                iconColor: context.useTextColor(Colors.blue),
              ),
            ],
          ).fixHeight(48),
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Row(
                children: [
                  Expanded(
                    child: mainButton(
                      icon: Icons.download,
                      title: "Download".tl,
                      onPressed: download,
                      secondary: true,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: hasHistory
                        ? mainButton(
                            icon: Icons.menu_book,
                            title: "Continue".tl,
                            onPressed: continueRead,
                          )
                        : mainButton(
                            icon: Icons.play_circle_outline,
                            title: "Read".tl,
                            onPressed: read,
                          ),
                  ),
                ],
              ),
            ),
          ).paddingHorizontal(16).paddingVertical(8),
          if (hasUpdate)
            _StatusPill(
              icon: Icons.update,
              iconColor: context.useTextColor(Colors.deepOrange),
              text: "Updated since last reading".tl,
            ).toAlign(Alignment.centerLeft),
          if (history != null)
            _StatusPill(
              icon: Icons.history,
              iconColor: context.useTextColor(Colors.teal),
              text: _buildLastReadingText(),
            ).toAlign(Alignment.centerLeft),
          const Divider(),
        ],
      ).paddingTop(16),
    );
  }

  String _buildLastReadingText() {
    final currentHistory = history!;
    final page = currentHistory.page <= 0 ? 1 : currentHistory.page;
    final chapters = comic.chapters;
    if (chapters == null || chapters.length == 0) {
      return "${"Last Reading".tl}: P$page";
    }

    String chapterTitle = "E${currentHistory.ep}";
    String chapterProgress;
    String? groupName;

    try {
      if (chapters.isGrouped) {
        final groupIndex = (currentHistory.group ?? 1)
            .clamp(1, chapters.groupCount)
            .toInt();
        final group = chapters.getGroupByIndex(groupIndex - 1);
        final groupChapterIndex = currentHistory.ep
            .clamp(1, group.length)
            .toInt();
        var globalChapterIndex = groupChapterIndex;
        for (int i = 0; i < groupIndex - 1; i++) {
          globalChapterIndex += chapters.getGroupByIndex(i).length;
        }
        chapterTitle = group.values.elementAt(groupChapterIndex - 1);
        chapterProgress = "Chapter @ep".tlParams({
          "ep": "$globalChapterIndex/${chapters.length}",
        });
        groupName = chapters.groups.elementAt(groupIndex - 1);
      } else {
        final chapterIndex = currentHistory.ep
            .clamp(1, chapters.length)
            .toInt();
        chapterTitle = chapters.titles.elementAt(chapterIndex - 1);
        chapterProgress = "Chapter @ep".tlParams({
          "ep": "$chapterIndex/${chapters.length}",
        });
      }
    } catch (_) {
      chapterProgress = "Chapter @ep".tlParams({"ep": currentHistory.ep});
    }

    final parts = [chapterProgress, ?groupName, chapterTitle, "P$page"];
    return "${"Last Reading".tl}: ${parts.join(" - ")}";
  }

  Widget buildDescription() {
    if (comic.description == null || comic.description!.trim().isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return SliverLazyToBoxAdapter(
      child: Column(
        children: [
          ListTile(title: Text("Description".tl)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SelectableText(comic.description!).fixWidth(double.infinity),
          ),
          const SizedBox(height: 16),
          const Divider(),
        ],
      ),
    );
  }

  Widget buildInfo() {
    if (comic.tags.isEmpty &&
        comic.uploader == null &&
        comic.uploadTime == null &&
        comic.uploadTime == null &&
        comic.maxPage == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }

    int i = 0;

    Widget buildTag({
      required String text,
      ValueChanged<BuildContext>? onTap,
      void Function(BuildContext context)? onLongPress,
      bool isTitle = false,
    }) {
      Color color;
      if (isTitle) {
        const colors = [
          Colors.blue,
          Colors.cyan,
          Colors.red,
          Colors.pink,
          Colors.purple,
          Colors.indigo,
          Colors.teal,
          Colors.green,
          Colors.lime,
          Colors.yellow,
        ];
        color = context.useBackgroundColor(colors[(i++) % (colors.length)]);
      } else {
        color = context.colorScheme.surfaceContainerLow;
      }

      const cornerRadius = 12.0;
      const borderRadius = BorderRadius.all(Radius.circular(cornerRadius));

      const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 6);

      if (onTap != null) {
        return MobileSearchAnchor(
          cornerRadius: cornerRadius,
          sourceColor: color,
          builder: (tagContext) {
            return Material(
              color: color,
              borderRadius: borderRadius,
              child: ClickInkWell(
                borderRadius: borderRadius,
                onTap: () => onTap(tagContext),
                onLongPress: () {
                  if (onLongPress != null) {
                    onLongPress(tagContext);
                  } else {
                    Clipboard.setData(ClipboardData(text: text));
                    context.showMessage(message: "Copied".tl);
                  }
                },
                onSecondaryTapDown: (details) {
                  contextMenus.show(tagContext, details.globalPosition, [
                    MenuEntry(
                      icon: Icons.remove_red_eye,
                      text: "View".tl,
                      onClick: () => onTap(tagContext),
                    ),
                    MenuEntry(
                      icon: Icons.copy,
                      text: "Copy".tl,
                      onClick: () {
                        Clipboard.setData(ClipboardData(text: text));
                        context.showMessage(message: "Copied".tl);
                      },
                    ),
                  ]);
                },
                child: Text(text).padding(padding),
              ),
            );
          },
        );
      } else {
        return Container(
          decoration: BoxDecoration(color: color, borderRadius: borderRadius),
          child: Text(text).padding(padding),
        );
      }
    }

    String formatTime(String time) {
      if (int.tryParse(time) != null) {
        var t = int.tryParse(time);
        if (t! > 1000000000000) {
          return DateTime.fromMillisecondsSinceEpoch(
            t,
          ).toString().substring(0, 19);
        } else {
          return DateTime.fromMillisecondsSinceEpoch(
            t * 1000,
          ).toString().substring(0, 19);
        }
      }
      if (time.contains('T') || time.contains('Z')) {
        var t = DateTime.parse(time);
        return t.toString().substring(0, 19);
      }
      return time;
    }

    Widget buildWrap({required List<Widget> children}) {
      return Wrap(
        runSpacing: 8,
        spacing: 8,
        children: children,
      ).paddingHorizontal(16).paddingBottom(8);
    }

    bool enableTranslation =
        appLocale.languageCode == 'zh' && comicSource.enableTagsTranslate;

    Widget buildTagGroup(String namespace, List<String> tags) {
      final readOnly = isReadOnlyComicInfoNamespace(namespace);
      final translationKey = enableTranslation ? namespace.toLowerCase() : null;
      return buildWrap(
        children: [
          buildTag(text: namespace.ts(comicSource.key), isTitle: true),
          for (final tag in tags)
            buildTag(
              text: translationKey == null
                  ? tag
                  : TagsTranslation.translationTagWithNamespace(
                      tag,
                      translationKey,
                    ),
              onTap: readOnly
                  ? null
                  : (origin) => onTapTag(tag, namespace, origin),
              onLongPress: readOnly
                  ? null
                  : (tagContext) => onLongPressTag(tag, namespace, tagContext),
            ),
        ],
      );
    }

    return SliverLazyToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(title: Text("Information".tl)),
          if (comic.stars != null)
            Row(
              children: [
                StarRating(value: comic.stars!, size: 24, onTap: starRating),
                const SizedBox(width: 8),
                Text(comic.stars!.toStringAsFixed(2)),
              ],
            ).paddingLeft(16).paddingVertical(8),
          for (final entry in comic.tags.entries)
            if (entry.value.isNotEmpty) buildTagGroup(entry.key, entry.value),
          if (comic.uploader != null)
            buildWrap(
              children: [
                buildTag(text: 'Uploader'.tl, isTitle: true),
                buildTag(text: comic.uploader!),
              ],
            ),
          if (comic.uploadTime != null)
            buildWrap(
              children: [
                buildTag(text: 'Upload Time'.tl, isTitle: true),
                buildTag(text: formatTime(comic.uploadTime!)),
              ],
            ),
          if (comic.updateTime != null)
            buildWrap(
              children: [
                buildTag(text: 'Update Time'.tl, isTitle: true),
                buildTag(text: formatTime(comic.updateTime!)),
              ],
            ),
          if (comic.maxPage != null)
            buildWrap(
              children: [
                buildTag(text: 'Pages'.tl, isTitle: true),
                buildTag(text: comic.maxPage.toString()),
              ],
            ),
          const SizedBox(height: 12),
          const Divider(),
        ],
      ),
    );
  }

  Widget buildChapters() {
    if (comic.chapters == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return ComicChaptersView(
      chapters: comic.chapters!,
      history: history,
      readChapter: (chapter) => read(chapter),
    );
  }

  Widget buildThumbnails() {
    if (comic.thumbnails == null && comicSource.loadComicThumbnail == null) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return ComicThumbnails(
      comicId: comic.id,
      sourceKey: widget.sourceKey,
      initialThumbnails: comic.thumbnails ?? const [],
      loadComicThumbnail: comicSource.loadComicThumbnail,
      readPage: (page) => read(null, page),
    );
  }

  Widget buildRecommend() {
    if (comic.recommend == null || comic.recommend!.isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: ListTile(title: Text("Related".tl))),
        SliverGridComics(comics: comic.recommend!),
      ],
    );
  }

  Widget buildComments() {
    if (comic.comments == null || comic.comments!.isEmpty) {
      return const SliverPadding(padding: EdgeInsets.zero);
    }
    return ComicCommentsPreview(
      sourceKey: widget.sourceKey,
      comments: comic.comments!,
      showMore: showComments,
    );
  }

  void _viewCover(BuildContext context) {
    final provider = _displayedCover;
    if (provider == null) {
      return;
    }
    context.to(
      () => ComicCoverViewer(
        imageProvider: provider,
        identity: _identity,
        title: comic.title,
        heroTag: "cover${widget.heroID}",
      ),
    );
  }

  void _saveCover(BuildContext context) {
    final provider = _displayedCover;
    if (provider == null) return;
    unawaited(
      _saves.save(
        read: (scope) => readImageProvider(provider, scope: scope),
        name: 'cover',
      ),
    );
  }

  ComicCoverIdentity get _identity =>
      ComicCoverIdentity(widget.sourceKey, widget.id);

  CachedImageProvider? get _displayedCover {
    final manager = ComicCoverManager.instance;
    return validatedComicCoverProvider(
          manager,
          _identity,
          manager?.snapshotFor(_identity),
        ) ??
        _coverProvider;
  }

  CachedImageProvider? get _coverProvider => switch (_cover) {
    final cover? => CachedImageProvider(
      cover,
      sourceKey: widget.sourceKey,
      cid: widget.id,
    ),
    null => null,
  };

  VoidCallback? get _coverRefreshAction {
    final provider = _coverProvider;
    if (widget.sourceKey == 'local' ||
        provider == null ||
        provider.url.startsWith('file://')) {
      return null;
    }
    return () => unawaited(_refreshCover(provider));
  }

  Future<void> _refreshCover(CachedImageProvider provider) async {
    if (!mounted || _coverRefresh != null || provider != _coverProvider) return;
    final scope = _coverRefresh = RequestScope();
    final actionContext = context;
    bool isCurrent() => identical(_coverRefresh, scope);
    try {
      final manager = ComicCoverManager.instance;
      if (manager != null) {
        await manager.refresh(_identity, provider.url, parent: scope);
        if (actionContext.mounted && isCurrent()) {
          actionContext.showMessage(message: 'Refresh Success'.tl);
        }
        return;
      }
      final bytes = await readImageStream(
        ImageDownloader.refreshThumbnail(
          provider.url,
          widget.sourceKey,
          widget.id,
        ),
        cancelSignal: scope.whenCancelled,
        checkStop: scope.check,
      );
      if (!actionContext.mounted || !isCurrent()) return;
      if (bytes == null) throw StateError('No cover received');
      await provider.evict();
      if (!actionContext.mounted || !isCurrent()) return;
      setState(() => _coverRevision++);
      actionContext.showMessage(message: 'Refresh Success'.tl);
    } catch (error, stack) {
      if (isRequestCancellation(error)) return;
      if (shouldReportRequestFailure(error)) {
        Log.error('Cover refresh', error, stack);
      }
      if (actionContext.mounted && isCurrent()) {
        actionContext.showMessage(message: 'Refresh Failed'.tl);
      }
    } finally {
      if (identical(_coverRefresh, scope)) _coverRefresh = null;
      scope.dispose();
    }
  }

  String? get _cover {
    final cover = widget.cover?.trim().isNotEmpty == true
        ? widget.cover
        : history?.cover.contains('/') == true
        ? history?.cover
        : comic.cover;
    if (cover == null || cover.trim().isEmpty) {
      return null;
    }
    return cover;
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.icon,
    required this.iconColor,
    required this.text,
  });

  final IconData icon;

  final Color iconColor;

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _ComicPageLoadingPlaceHolder extends StatelessWidget {
  const _ComicPageLoadingPlaceHolder({
    this.cover,
    this.title,
    required this.sourceKey,
    required this.cid,
    this.heroID,
  });

  final String? cover;

  final String? title;

  final String sourceKey;

  final String cid;

  final int? heroID;

  @override
  Widget build(BuildContext context) {
    Widget buildContainer(
      double? width,
      double? height, {
      Color? color,
      double? radius,
    }) {
      return Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: color ?? context.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(radius ?? 4),
        ),
      );
    }

    return Shimmer(
      color: context.isDarkMode ? Colors.grey.shade700 : Colors.white,
      child: Column(
        children: [
          Appbar(title: Text(""), backgroundColor: context.colorScheme.surface),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(width: 16),
              buildImage(context),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Text(title ?? "", style: ts.s18)
                    else
                      buildContainer(200, 25),
                    const SizedBox(height: 8),
                    buildContainer(80, 20),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (context.width < changePoint)
            Row(
              children: [
                Expanded(child: buildContainer(null, 36, radius: 18)),
                const SizedBox(width: 16),
                Expanded(child: buildContainer(null, 36, radius: 18)),
              ],
            ).paddingHorizontal(16),
          const Divider(),
          const SizedBox(height: 8),
          Center(
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
            ).fixHeight(24).fixWidth(24),
          ),
        ],
      ),
    );
  }

  Widget buildImage(BuildContext context) {
    Widget child;
    if (cover?.trim().isNotEmpty == true) {
      child = AnimatedImage(
        image: CachedImageProvider(cover!, sourceKey: sourceKey, cid: cid),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
      );
    } else {
      child = const SizedBox();
    }

    return Hero(
      tag: "cover$heroID",
      child: Container(
        decoration: BoxDecoration(
          color: context.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: context.colorScheme.outlineVariant,
              blurRadius: 1,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        height: 144,
        width: 144 * 0.72,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
