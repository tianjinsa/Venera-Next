import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/components/discovery_options.dart';
import 'package:venera_next/routing/discovery_toolbar.dart';
import 'dart:math';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/mobile_side_sheet.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/components/tv_navigation.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/navigation_admission.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';
import 'package:venera_next/features/favorites/favorite_folder_path.dart';
import 'package:venera_next/features/favorites/favorites_constants.dart';
import 'package:venera_next/features/favorites/local_favorites_page.dart';
import 'package:venera_next/features/favorites/network_favorites_page.dart';
import 'package:venera_next/features/favorites/side_bar.dart';

const _kLeftBarWidth = 256.0;

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends SettingsSaveState<FavoritesPage> {
  Route<void>? _folderSelector;
  String? folder;

  bool isNetwork = false;

  FolderList? folderList;

  void setFolder(bool isNetwork, String? folder) {
    if (!acceptsSettingsChanges) return;
    setState(() {
      this.isNetwork = isNetwork;
      this.folder = folder;
    });
    folderList?.update();
    saveSetting(
      'favoriteFolder',
      () => appdata.updateImplicit((draft) {
        draft['favoriteFolder'] = {'name': folder, 'isNetwork': isNetwork};
      }),
    );
  }

  @override
  Future<void> leaveSettings([ModalRoute<dynamic>? destination]) async {
    final route = ModalRoute.of(context);
    if (destination != null &&
        identical(destination, route) &&
        route?.isCurrent == true &&
        !isNetwork &&
        folder != null &&
        folder != localAllFolderLabel) {
      try {
        if (FavoritesScope.read(context).folderTree.named(folder!)?.parentId !=
            null) {
          // LocalFavoritesPage consumes this page-internal back. Replaying it
          // after saving would consume a second mode/level; entering the base
          // leaving phase would reject its new parent-folder assignment.
          await waitForSettingsSave();
          return;
        }
      } catch (error) {
        if (mounted) context.showMessage(message: error.toString());
        return;
      }
    }
    await super.leaveSettings(destination);
  }

  @override
  void initState() {
    var data = appdata.implicitData['favoriteFolder'];
    if (data != null) {
      folder = data['name'];
      isNetwork = data['isNetwork'] ?? false;
    }
    if (folder != null &&
        !isNetwork &&
        folder != localAllFolderLabel &&
        !FavoritesScope.read(context).existsFolder(folder!)) {
      folder = null;
    }
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MobileUi.enabledOf(context);
    final body = buildBody();
    final hideFolders = context.width <= favoritesTwoPanelChangeWidth;
    return protectSettings(
      Column(
        children: [
          const DiscoveryToolbar(section: DiscoverySection.favorites),
          if (hasSettingsSaveError) settingsSaveStatus,
          Expanded(
            child: IconTheme(
              data: IconThemeData(
                color: Theme.of(context).colorScheme.secondary,
              ),
              // DiscoveryToolbar already consumes the top system inset.
              // Leave horizontal, keyboard and floating dock insets intact.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: Stack(
                  children: [
                    if (!mobile)
                      AnimatedPositioned(
                        left: hideFolders ? -_kLeftBarWidth : 0,
                        top: 0,
                        bottom: 0,
                        duration: const Duration(milliseconds: 200),
                        child: ExcludeFocus(
                          excluding:
                              hideFolders && TvNavigation.enabledOf(context),
                          child: FavoritesFolderSidebar(
                            selectedFolder: folder,
                            isNetworkSelected: isNetwork,
                            onFolderSelected: setFolder,
                            onFolderListReady: (list) {
                              folderList = list;
                            },
                          ).fixWidth(_kLeftBarWidth),
                        ),
                      ),
                    Positioned(
                      top: 0,
                      left: hideFolders ? 0 : _kLeftBarWidth,
                      right: 0,
                      bottom: 0,
                      child: mobile
                          ? MobileSideSheetSwipe(
                              enabled: _canOpenFolderSelector,
                              onOpen: showFolderSelector,
                              child: body,
                            )
                          : body,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _canOpenFolderSelector() =>
      mounted &&
      acceptsSettingsChanges &&
      _folderSelector == null &&
      NavigationAdmission.allows(context) &&
      ModalRoute.isCurrentOf(context) != false &&
      Navigator.maybeOf(context)?.userGestureInProgress != true;

  void showFolderSelector() {
    if (!_canOpenFolderSelector()) return;
    final origin = ModalRoute.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final store = FavoritesScope.capture(context);
    final mobile = MobileUi.enabledOf(context);
    final selected = folder;
    final networkSelected = isNetwork;
    Widget sidebar(BuildContext sheetContext) => FavoritesFolderSidebar(
      store: store,
      withAppbar: true,
      inMobileSheet: mobile,
      selectedFolder: selected,
      isNetworkSelected: networkSelected,
      onFolderSelected: (network, name) {
        if (mounted &&
            store.isCurrent &&
            identical(ModalRoute.of(context), origin) &&
            ModalRoute.isCurrentOf(sheetContext) == true) {
          setFolder(network, name);
        }
      },
      onSelected: () {
        if (sheetContext.mounted &&
            ModalRoute.isCurrentOf(sheetContext) == true) {
          Navigator.of(sheetContext).maybePop();
        }
      },
    );

    final TransitionRoute<void> route = mobile
        ? MobileSideSheetRoute<void>(context: context, builder: sidebar)
        : PageRouteBuilder<void>(
            barrierDismissible: true,
            fullscreenDialog: true,
            opaque: false,
            barrierColor: Colors.black.toOpacity(0.36),
            pageBuilder: (context, animation, secondary) => Align(
              alignment: Alignment.centerLeft,
              child: Material(
                child: SizedBox(
                  width: min(300, context.width - 16),
                  child: sidebar(context),
                ),
              ),
            ),
            transitionsBuilder: (context, animation, secondary, child) =>
                SlideTransition(
                  position: animation.drive(
                    Tween(
                      begin: const Offset(-1, 0),
                      end: Offset.zero,
                    ).chain(CurveTween(curve: Curves.fastOutSlowIn)),
                  ),
                  child: child,
                ),
          );
    _folderSelector = route;
    unawaited(navigator.push(route));
    unawaited(
      route.completed.whenComplete(() {
        if (identical(_folderSelector, route)) _folderSelector = null;
      }),
    );
  }

  @override
  void dispose() {
    final route = _folderSelector;
    _folderSelector = null;
    scheduleMicrotask(() {
      final navigator = route?.navigator;
      if (navigator?.mounted == true && route!.isActive) {
        navigator!.removeRoute(route);
      }
    });
    super.dispose();
  }

  Widget buildBody() {
    if (folder == null) {
      final mobile = MobileUi.enabledOf(context);
      final canOpen = context.width <= favoritesTwoPanelChangeWidth;
      return CustomScrollView(
        slivers: [
          SliverAppbar(
            mobileShowBack: false,
            leading: !mobile && canOpen
                ? Tooltip(
                    message: 'Folders'.tl,
                    child: IconButton(
                      icon: const Icon(Icons.menu),
                      color: context.colorScheme.primary,
                      onPressed: showFolderSelector,
                    ),
                  )
                : null,
            title: mobile
                ? FavoriteFolderPath(
                    currentName: 'Unselected'.tl,
                    onCurrentSelected: showFolderSelector,
                    showFolderChevron: true,
                  )
                : GestureDetector(
                    onTap: context.width < favoritesTwoPanelChangeWidth
                        ? showFolderSelector
                        : null,
                    child: Text('Unselected'.tl),
                  ),
          ),
        ],
      );
    }
    if (!isNetwork) {
      return LocalFavoritesPage(
        folder: folder!,
        key: PageStorageKey("local_$folder"),
        showFolders: showFolderSelector,
        onFolderSelected: setFolder,
        updateFolderList: () {
          folderList?.updateFolders();
        },
      );
    } else {
      var favoriteData = getFavoriteDataOrNull(folder!);
      if (favoriteData == null) {
        folder = null;
        return buildBody();
      } else {
        return NetworkFavoritePage(
          favoriteData,
          key: PageStorageKey("network_$folder"),
          showFolders: showFolderSelector,
        );
      }
    }
  }
}
