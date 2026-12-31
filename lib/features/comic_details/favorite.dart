import 'package:venera_next/components/mobile_large_sheet.dart';
import 'package:venera_next/features/favorites/favorite_folder_browser.dart';
import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/application_preferences.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:shimmer_animation/shimmer_animation.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/favorites/favorites.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';
import 'package:venera_next/network/cache.dart';

Future<void> showComicFavoriteSheet(
  BuildContext owner,
  ComicFavoritePanel panel,
) => showMobileLargeSheet<void>(
  context: owner,
  useMaterialSurface: true,
  builder: (context) =>
      MediaQuery.removePadding(context: context, removeTop: true, child: panel),
);

class ComicFavoritePanel extends StatelessWidget {
  const ComicFavoritePanel({
    super.key,
    required this.cid,
    required this.type,
    required this.isFavorite,
    required this.onFavorite,
    required this.favoriteItem,
    this.updateTime,
  });

  final String cid;

  final ComicType type;

  /// whether the comic is in the network favorite list
  ///
  /// if null, the comic source does not support favorite or support multiple favorite lists
  final bool? isFavorite;

  final void Function(bool?, bool?) onFavorite;

  final FavoriteItem favoriteItem;

  final String? updateTime;

  @override
  Widget build(BuildContext context) {
    final source = type.comicSource!;
    final network = source.favoriteData;
    final hasNetwork = network != null && source.isLogged;
    final localFavoritesFirst = GlobalPreferenceStore(
      appdata.settings,
    ).read(FavoritePreferences.localFavoritesFirst);

    final networkSection = hasNetwork
        ? NetworkFavoriteSection(
            cid: cid,
            favoriteData: network,
            isFavorite: isFavorite,
            onFavorite: (network) {
              onFavorite(null, network);
            },
          )
        : null;

    final divider = hasNetwork
        ? Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: context.colorScheme.outlineVariant.withValues(alpha: 0.3),
          )
        : null;

    return _LocalSection(
      key: ValueKey((cid, type)),
      cid: cid,
      type: type,
      favoriteItem: favoriteItem,
      updateTime: updateTime,
      headers: !localFavoritesFirst && hasNetwork
          ? [networkSection!, divider!]
          : const [],
      footers: localFavoritesFirst && hasNetwork
          ? [divider!, networkSection!]
          : const [],
      onFavorite: (local) => onFavorite(local, null),
    );
  }
}

class NetworkFavoriteSection extends StatefulWidget {
  const NetworkFavoriteSection({
    super.key,
    required this.cid,
    required this.favoriteData,
    required this.isFavorite,
    required this.onFavorite,
  });

  final String cid;
  final FavoriteData favoriteData;
  final bool? isFavorite;
  final void Function(bool) onFavorite;

  @override
  State<NetworkFavoriteSection> createState() => _NetworkSectionState();
}

class _NetworkSectionState extends State<NetworkFavoriteSection> {
  bool isLoading = false;
  Map<String, String>? folders;
  var addedFolders = <String>{};
  var isLoadingFolders = true;
  bool? localIsFavorite;
  final Map<String, bool> _itemLoading = {};
  late List<double> _skeletonWidths;

  @override
  void initState() {
    super.initState();
    localIsFavorite = widget.isFavorite;
    _skeletonWidths = List.generate(
      3,
      (_) => 0.3 + math.Random().nextDouble() * 0.5,
    );
    if (widget.favoriteData.loadFolders != null) {
      loadFolders();
    } else {
      isLoadingFolders = false;
    }
  }

  Future<void> loadFolders() async {
    Res<Map<String, String>> res;
    try {
      res = await widget.favoriteData.loadFolders!(widget.cid);
    } catch (error, stack) {
      res = Res.fromException(error, stack);
    }
    if (!mounted) return;
    if (res.error) {
      context.showMessage(message: res.errorMessage!);
    } else {
      folders = res.data;
      addedFolders = res.subData is List
          ? Set<String>.from(res.subData)
          : <String>{};
      localIsFavorite = addedFolders.isNotEmpty;
    }
    setState(() => isLoadingFolders = false);
  }

  Future<void> _toggle(
    String folder,
    bool wasAdded, {
    required bool multi,
  }) async {
    if (multi ? (_itemLoading[folder] ?? false) : isLoading) return;
    setState(() {
      if (multi) {
        _itemLoading[folder] = true;
      } else {
        isLoading = true;
      }
    });
    Res<bool> result;
    try {
      result = await widget.favoriteData.addOrDelFavorite!(
        widget.cid,
        folder,
        !wasAdded,
        null,
      );
    } catch (error, stack) {
      result = Res.fromException(error, stack);
    }
    // The accepted remote mutation outlives the panel; invalidate stale lists
    // even when the caller has already closed it.
    if (result.success) NetworkCacheManager().clear();
    if (!mounted) return;
    setState(() {
      _itemLoading.remove(folder);
      isLoading = false;
      if (result.success) {
        if (multi) {
          if (wasAdded) {
            addedFolders.remove(folder);
          } else {
            addedFolders.add(folder);
          }
          localIsFavorite = addedFolders.isNotEmpty;
        } else {
          localIsFavorite = !wasAdded;
        }
      }
    });
    if (result.error) {
      context.showMessage(message: result.errorMessage!);
      return;
    }
    widget.onFavorite(localIsFavorite!);
    if (!mounted) return;
    context.showMessage(
      message: multi ? "Success".tl : (wasAdded ? "Removed".tl : "Added".tl),
    );
    if (GlobalPreferenceStore(
      appdata.settings,
    ).read(FavoritePreferences.autoCloseFavoritePanel)) {
      context.pop();
    }
  }

  Widget _buildLoadingSkeleton() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            "Network Favorites".tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
        Shimmer(
          child: Column(
            children: List.generate(3, (index) {
              return ListTile(
                title: Container(
                  height: 20,
                  width: double.infinity,
                  margin: const EdgeInsets.only(right: 16),
                  child: FractionallySizedBox(
                    widthFactor: _skeletonWidths[index],
                    alignment: Alignment.centerLeft,
                    child: Container(
                      decoration: BoxDecoration(
                        color: context.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
                trailing: Container(
                  height: 28,
                  width: 60 + (index * 2),
                  decoration: BoxDecoration(
                    color: context.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoadingFolders) {
      return _buildLoadingSkeleton();
    }

    if (widget.favoriteData.loadFolders != null && folders == null) {
      return TextButton(
        onPressed: () {
          setState(() => isLoadingFolders = true);
          loadFolders();
        },
        child: Text("Retry".tl),
      );
    }
    bool isMultiFolder = widget.favoriteData.loadFolders != null;

    if (isMultiFolder) {
      return _buildMultiFolder();
    } else {
      return _buildSingleFolder();
    }
  }

  Widget _folderTitle(String name, bool added) {
    final title = Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
    if (!added) return title;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        title,
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: context.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text("Added".tl, style: ts.s12),
        ),
      ],
    );
  }

  Widget _buildSingleFolder() {
    var isFavorite = localIsFavorite ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            "Network Favorites".tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
        ListTile(
          title: _folderTitle("Network Favorites".tl, isFavorite),
          trailing: isLoading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : _HoverButton(
                  isFavorite: isFavorite,
                  onTap: () => _toggle('', isFavorite, multi: false),
                ),
        ),
      ],
    );
  }

  Widget _buildMultiFolder() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            "Network Favorites".tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
        ...folders!.entries.map((entry) {
          var name = entry.value;
          var id = entry.key;
          var isAdded = addedFolders.contains(id);
          // When `singleFolderForSingleComic` is `false`, all add and remove buttons are clickable.
          // When `singleFolderForSingleComic` is `true`, the remove button is always clickable,
          // while the add button is only clickable if the comic has not been added to any list.
          var enabled =
              !(widget.favoriteData.singleFolderForSingleComic &&
                  addedFolders.isNotEmpty &&
                  !isAdded);

          return ListTile(
            title: _folderTitle(name, isAdded),
            trailing: (_itemLoading[id] ?? false)
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _HoverButton(
                    isFavorite: isAdded,
                    enabled: enabled,
                    onTap: () => _toggle(id, isAdded, multi: true),
                  ),
          );
        }),
      ],
    );
  }
}

class _LocalSection extends StatefulWidget {
  const _LocalSection({
    super.key,
    required this.cid,
    required this.type,
    required this.favoriteItem,
    this.updateTime,
    required this.onFavorite,
    this.headers = const [],
    this.footers = const [],
  });

  final String cid;
  final ComicType type;
  final FavoriteItem favoriteItem;
  final String? updateTime;
  final void Function(bool) onFavorite;
  final List<Widget> headers, footers;

  @override
  State<_LocalSection> createState() => _LocalSectionState();
}

class _LocalSectionState extends State<_LocalSection> {
  late Set<String> localAdded;
  late final FavoriteStoreBinding _store;
  late final LocalFavoritesManager _manager;
  late final int _generation;
  late FavoriteFolderTree _tree;
  bool saving = false;

  bool get _current =>
      _store.isCurrent && _manager.connectionGeneration == _generation;

  void _readFolders() {
    final folders = _manager.foldersForComic(widget.cid, widget.type);
    _tree = folders.tree;
    localAdded = folders.added;
  }

  Future<void> changeFavorite(String folder, bool remove) async {
    if (saving || !_current) return;
    final target = widget;
    bool sameTarget() => widget.cid == target.cid && widget.type == target.type;
    final owner = context;
    final route = ModalRoute.of(owner);
    final manager = _manager;
    final generation = _generation;
    setState(() => saving = true);
    try {
      await AppDataOperations.instance.access(() async {
        if (!mounted || !sameTarget()) return;
        if (!_store.isCurrent || manager.connectionGeneration != generation) {
          throw StateError('Favorites database changed. Try again.');
        }
        if (remove) {
          await manager.deleteComicWithId(folder, target.cid, target.type);
        } else {
          await manager.addComic(
            folder,
            target.favoriteItem,
            null,
            target.updateTime,
          );
        }
      });
      if (!mounted || !sameTarget() || !_current) return;
      setState(_readFolders);
      target.onFavorite(localAdded.isNotEmpty);
      if (owner.mounted &&
          route?.isCurrent != false &&
          (GlobalPreferenceStore(
            appdata.settings,
          ).read(FavoritePreferences.autoCloseFavoritePanel))) {
        owner.pop();
      }
    } catch (error, stack) {
      Log.error('Local favorite', error, stack);
      if (owner.mounted && sameTarget()) {
        owner.showMessage(message: error.toString());
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _store = FavoritesScope.capture(context);
    _manager = _store.manager;
    _generation = _manager.connectionGeneration;
    _readFolders();
  }

  @override
  Widget build(BuildContext context) {
    const createKey = ValueKey('comic-favorite-new-folder');
    const createIcon = Icon(Icons.create_new_folder_outlined);
    final VoidCallback? createFolder = saving || !_current
        ? null
        : () {
            final target = widget;
            newFolder(
              context,
              onChanged: (folders) {
                if (!mounted ||
                    widget.cid != target.cid ||
                    widget.type != target.type) {
                  return;
                }
                if (_current) setState(_readFolders);
              },
            );
          };
    final mobile = MobileUi.enabledOf(context);
    final browser = FavoriteFolderBrowser(
      primary: mobile,
      searchTrailing: mobile
          ? MobileToolbarButton(
              key: createKey,
              label: 'New Folder'.tl,
              icon: createIcon,
              onPressed: createFolder,
            )
          : null,
      tree: _tree,
      selected: localAdded,
      enabled: !saving && _current,
      onSelected: (folder) =>
          changeFavorite(folder, localAdded.contains(folder)),
      trailingBuilder: (folder) => _HoverButton(
        isFavorite: localAdded.contains(folder),
        enabled: !saving && _current,
        onTap: () => changeFavorite(folder, localAdded.contains(folder)),
      ),
      headers: [
        ...widget.headers,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            'Local Favorites'.tl,
            style: ts.s14.copyWith(
              fontWeight: FontWeight.w600,
              color: context.colorScheme.primary,
            ),
          ),
        ),
      ],
      footers: widget.footers,
    );
    // The phone sheet owns the handle, safe area and keyboard lift.
    if (mobile) return browser;
    final surface = context.colorScheme.surface;
    return Scaffold(
      backgroundColor: surface,
      appBar: Appbar(
        backgroundColor: surface,
        title: Text('Favorite'.tl),
        actions: [
          IconButton(
            key: createKey,
            tooltip: 'New Folder'.tl,
            icon: createIcon,
            onPressed: createFolder,
          ),
        ],
      ),
      body: browser,
    );
  }
}

class _HoverButton extends StatefulWidget {
  const _HoverButton({
    required this.isFavorite,
    required this.onTap,
    this.enabled = true,
  });

  final bool isFavorite;
  final VoidCallback onTap;
  final bool enabled;

  @override
  State<_HoverButton> createState() => _HoverButtonState();
}

class _HoverButtonState extends State<_HoverButton> {
  bool isHovered = false;

  @override
  Widget build(BuildContext context) {
    final removeColor = context.colorScheme.error;
    final removeHoverColor = Color.lerp(removeColor, Colors.black, 0.2)!;
    final addColor = context.colorScheme.primary;
    final addHoverColor = Color.lerp(addColor, Colors.black, 0.2)!;

    if (MobileUi.enabledOf(context)) {
      final label = Text(widget.isFavorite ? 'Remove'.tl : 'Add'.tl);
      final onPressed = widget.enabled ? widget.onTap : null;
      return widget.isFavorite
          ? prism.OutlinedButton(
              key: ValueKey(widget.enabled),
              style: prism.ButtonStyle.from(foregroundColor: removeColor),
              onPressed: onPressed,
              child: label,
            )
          : prism.FilledButton(
              key: ValueKey(widget.enabled),
              onPressed: onPressed,
              child: label,
            );
    }

    return MouseRegion(
      onEnter: widget.enabled ? (_) => setState(() => isHovered = true) : null,
      onExit: widget.enabled ? (_) => setState(() => isHovered = false) : null,
      child: GestureDetector(
        onTap: widget.enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: widget.enabled
                ? (widget.isFavorite
                      ? (isHovered ? removeHoverColor : removeColor)
                      : (isHovered ? addHoverColor : addColor))
                : context.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            widget.isFavorite ? "Remove".tl : "Add".tl,
            style: ts.s12.copyWith(
              color: widget.enabled
                  ? context.colorScheme.onPrimary
                  : context.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
