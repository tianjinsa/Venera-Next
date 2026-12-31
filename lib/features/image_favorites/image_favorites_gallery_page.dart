import 'package:venera_next/features/history/history_scope.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/mobile_collection_ui.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/gesture.dart';
import 'package:venera_next/components/image.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/features/history/history.dart';
import 'package:venera_next/features/image_favorites/image_favorites_photo_view.dart';
import 'package:venera_next/features/reader/reader.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/foundation/consts.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

import 'image_favorites_refresh.dart';

class ImageFavoritesGalleryPage extends StatefulWidget {
  const ImageFavoritesGalleryPage({
    this.manager,
    super.key,
    required this.comic,
  });

  final ImageFavoritesComic comic;

  final ImageFavoriteManager? manager;

  @override
  State<ImageFavoritesGalleryPage> createState() =>
      _ImageFavoritesGalleryPageState();
}

class _ImageFavoritesGalleryPageState extends State<ImageFavoritesGalleryPage> {
  late ImageFavoriteManager _manager =
      widget.manager ?? HistoryScope.readImages(context);

  late ImageFavoritesComic comic;

  late List<ImageFavorite> images;

  void _showComic(ImageFavoritesComic value) {
    comic = value;
    images = value.images.toList();
  }

  @override
  void initState() {
    super.initState();
    _showComic(widget.comic);
    _manager.addListener(_onDataChanged);
  }

  final _refresh = ImageFavoritesRefresh();
  bool _deleting = false;

  Future<void> _onDataChanged() => _refresh.run(
    read: () => _manager.find(comic.id, comic.sourceKey),
    publish: (updated) {
      if (updated == null && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        if (updated == null) {
          images = const [];
        } else {
          _showComic(updated);
        }
        selectedImages.clear();
        multiSelectMode = false;
      });
    },
    onError: (error, stack) {
      Log.error('Image Favorites', error, stack);
      context.showMessage(message: 'Error'.tl);
    },
  );

  bool multiSelectMode = false;
  Map<ImageFavorite, bool> selectedImages = {};
  var scrollController = ScrollController();

  void toggleSelect(ImageFavorite image) {
    setState(() {
      if (selectedImages[image] != null) {
        selectedImages.remove(image);
      } else {
        selectedImages[image] = true;
      }
      multiSelectMode = selectedImages.isNotEmpty;
    });
  }

  void selectAll() {
    setState(() {
      for (var img in images) {
        selectedImages[img] = true;
      }
      multiSelectMode = true;
    });
  }

  void deselectAll() {
    setState(() {
      selectedImages.clear();
      multiSelectMode = false;
    });
  }

  Future<void> deleteSelected() async {
    if (_deleting || selectedImages.isEmpty) return;
    final owner = _manager;
    bool current() => mounted && identical(owner, _manager);
    setState(() => _deleting = true);
    try {
      await owner.deleteImageFavorite(selectedImages.keys);
    } catch (error, stack) {
      Log.error('Image Favorites', error, stack);
      if (mounted && identical(owner, _manager)) {
        context.showMessage(message: 'Error'.tl);
      }
    } finally {
      if (current()) setState(() => _deleting = false);
    }
  }

  void goPhotoView(ImageFavorite image) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ImageFavoritesPhotoView(
          manager: _manager,
          comic: comic,
          imageFavorite: image,
        ),
      ),
    );
  }

  void goReaderPage(ImageFavorite image) {
    appNavigation.rootContext.to(
      () => ReaderWithLoading(
        id: image.id,
        sourceKey: image.sourceKey,
        initialEp: image.ep,
        initialPage: image.page,
      ),
      mobileTransition: false,
    );
  }

  @override
  void didUpdateWidget(ImageFavoritesGalleryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.manager ?? HistoryScope.readImages(context);
    if (identical(next, _manager)) {
      if (!identical(oldWidget.comic, widget.comic)) {
        _refresh.reset();
        _showComic(widget.comic);
        multiSelectMode = false;
        selectedImages.clear();
      }
      return;
    }
    _manager.removeListener(_onDataChanged);
    _refresh.reset();
    _manager = next;
    _deleting = false;
    multiSelectMode = false;
    selectedImages.clear();
    _showComic(widget.comic);
    _manager.addListener(_onDataChanged);
    _onDataChanged();
  }

  @override
  void dispose() {
    _refresh.reset();
    _manager.removeListener(_onDataChanged);
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final imgList = images;

    Widget buildSliverAppBar() {
      if (MobileUi.enabledOf(context)) {
        if (!multiSelectMode) {
          return SliverAppbar(
            title: Text(comic.title),
            mobileMore: MobileMenuButton(
              items: [
                collectionSelectionEntry(
                  imgList.isEmpty
                      ? null
                      : () => setState(() => multiSelectMode = true),
                ),
              ],
            ),
          );
        }
        return SliverAppbar(
          title: Text(selectedImages.length.toString()),
          leading: MobileToolbarButton(
            label: 'Cancel'.tl,
            icon: const Icon(Icons.close),
            onPressed: deselectAll,
          ),
          actions: [
            MobileToolbarButton(
              label: 'Select All'.tl,
              icon: const Icon(Icons.select_all),
              onPressed: selectAll,
            ),
            if (selectedImages.isNotEmpty)
              MobileToolbarButton(
                label: 'Delete'.tl,
                icon: const Icon(Icons.delete_outline),
                onPressed: _deleting ? null : deleteSelected,
              ),
          ],
        );
      }
      if (multiSelectMode) {
        return SliverAppbar(
          leading: Tooltip(
            message: "Cancel".tl,
            child: IconButton(
              icon: const Icon(Icons.close),
              onPressed: deselectAll,
            ),
          ),
          title: Text(selectedImages.length.toString()),
          actions: [
            IconButton(
              icon: const Icon(Icons.select_all),
              tooltip: "Select All".tl,
              onPressed: selectAll,
            ),
            IconButton(
              icon: const Icon(Icons.deselect),
              tooltip: "Deselect".tl,
              onPressed: deselectAll,
            ),
            IconButton(
              icon: _deleting
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_outline),
              tooltip: "Delete".tl,
              onPressed: _deleting ? null : deleteSelected,
            ),
          ],
        );
      }

      return SliverAppbar(
        title: Text(comic.title),
        actions: [
          Tooltip(
            message: "Multi-Select".tl,
            child: IconButton(
              icon: const Icon(Icons.checklist),
              onPressed: () {
                setState(() {
                  multiSelectMode = true;
                });
              },
            ),
          ),
        ],
      );
    }

    Widget buildGridItem(int index, int thumbnailWidth) {
      var image = imgList[index];
      bool isSelected = selectedImages[image] ?? false;
      int curPage = image.page;
      String pageText = curPage == firstPage
          ? '@a Cover'.tlParams({"a": image.epName})
          : '@a - @b'.tlParams({"a": image.epName, "b": curPage.toString()});

      return ClickInkWell(
        onTap: () {
          if (multiSelectMode) {
            toggleSelect(image);
          } else {
            goReaderPage(image);
          }
        },
        onLongPress: () {
          if (multiSelectMode) {
            toggleSelect(image);
          } else {
            goPhotoView(image);
          }
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: isSelected
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  )
                : null,
            color: isSelected
                ? Theme.of(context).colorScheme.primaryContainer
                : null,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: Theme.of(context).colorScheme.secondaryContainer,
                ),
                clipBehavior: Clip.antiAlias,
                child: Hero(
                  tag: "${image.id}_${image.ep}_${image.page}",
                  child: AnimatedImage(
                    image: ImageFavoritesProvider(
                      image,
                      thumbnailWidth: thumbnailWidth,
                    ),
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
              if (multiSelectMode)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.surface.toOpacity(0.7),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isSelected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: isSelected
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      size: 22,
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(8),
                      bottomRight: Radius.circular(8),
                    ),
                    color: Theme.of(context).colorScheme.surface.toOpacity(0.7),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    pageText,
                    style: const TextStyle(fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Grid geometry depends on the viewport width, not its scroll offset.
    // A sliver layout callback would replace the child delegate on each tick.
    final bar = buildSliverAppBar();
    final scrollWidget = LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 6.0;
        const itemWidth = 120.0;
        const padding = EdgeInsets.symmetric(horizontal: 8);
        final columns =
            (constraints.maxWidth + spacing) ~/ (itemWidth + spacing);
        final crossCount = columns < 1 ? 1 : columns;
        final cellWidth =
            (constraints.maxWidth -
                padding.horizontal -
                spacing * (crossCount - 1)) /
            crossCount;
        // Bucket to avoid new cache entries on every window resize.
        final pixels = cellWidth * MediaQuery.devicePixelRatioOf(context);
        final thumbnailWidth = pixels <= 0 ? 24 : (pixels / 24).ceil() * 24;
        return SmoothCustomScrollView(
          controller: scrollController,
          slivers: [
            bar,
            SliverPadding(
              padding: padding,
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => buildGridItem(index, thumbnailWidth),
                  childCount: imgList.length,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossCount,
                  childAspectRatio: 3 / 4,
                  crossAxisSpacing: spacing,
                  mainAxisSpacing: spacing,
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.only(top: context.padding.bottom),
            ),
          ],
        );
      },
    );

    return PopScope(
      canPop: !multiSelectMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (multiSelectMode) {
          deselectAll();
        }
      },
      child: Scrollbar(
        controller: scrollController,
        thickness: App.isDesktop ? 8 : 12,
        radius: const Radius.circular(8),
        interactive: true,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: scrollWidget,
        ),
      ),
    );
  }
}
