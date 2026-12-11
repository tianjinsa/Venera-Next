import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/global_preference_store.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:venera_next/components/app_dialog.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/message.dart';
import 'package:venera_next/components/mobile_choice.dart';
import 'package:venera_next/components/mobile_large_sheet.dart';
import 'package:venera_next/components/mobile_setting_row.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/select.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/foundation/app_locale.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/foundation/global_state.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/extensions.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

import 'mobile_search_widgets.dart';
import 'search_filter.dart';
import 'search_page.dart';

class SearchResultPage extends StatefulWidget {
  const SearchResultPage({
    super.key,
    required this.text,
    required this.sourceKey,
    this.options,
  });

  final String text;

  final String sourceKey;

  final List<String>? options;

  @override
  State<SearchResultPage> createState() => _SearchResultPageState();
}

class _SearchResultPageState extends State<SearchResultPage> {
  late SearchBarController controller;

  late String sourceKey;

  late List<String> options;

  late String text;

  OverlayEntry? get suggestionOverlay => suggestionsController.entry;

  late _SuggestionsController suggestionsController;

  void search([String? text]) {
    if (text != null) {
      if (suggestionsController.entry != null) {
        suggestionsController.remove();
      }
      text = _applyConfiguredLanguageFilter(text);
      setState(() {
        this.text = text!;
      });
      unawaited(_recordSearchHistory(text));
      controller.currentText = text;
    }
  }

  Future<void> _recordSearchHistory(String text) async {
    try {
      await appdata.addSearchHistory(text);
    } catch (error, stack) {
      Log.error('Search history', error, stack);
      if (mounted) context.showMessage(message: error.toString());
    }
  }

  void onChanged(String s) {
    if (!ComicSource.find(sourceKey)!.enableTagsSuggestions) {
      return;
    }
    suggestionsController.findSuggestions();
    if (suggestionOverlay != null) {
      if (suggestionsController.suggestions.isEmpty) {
        suggestionsController.remove();
      } else {
        suggestionsController.updateWidget();
      }
    } else if (suggestionsController.suggestions.isNotEmpty) {
      suggestionsController.entry = OverlayEntry(
        builder: (context) {
          final media = MediaQuery.of(context);
          final top = SliverSearchBar.extentOf(context);
          final mobile = MobileUi.enabledOf(context);
          final bottom =
              math.max(media.padding.bottom, media.viewInsets.bottom) +
              (mobile ? 8 : 0);
          if (top + bottom >= media.size.height) return const SizedBox.shrink();
          return Positioned(
            top: top,
            left: mobile ? media.padding.left + 8 : 0,
            right: mobile ? media.padding.right + 8 : 0,
            bottom: bottom,
            child: mobile
                ? MobileFloatingSurface(
                    menu: true,
                    child: _Suggestions(controller: suggestionsController),
                  )
                : Material(
                    child: _Suggestions(controller: suggestionsController),
                  ),
          );
        },
      );
      Overlay.of(context).insert(suggestionOverlay!);
      if (MobileUi.enabledOf(context)) {
        final route = ModalRoute.of(context);
        if (route != null) suggestionsController.bindBack(route);
      }
    }
  }

  @override
  void dispose() {
    Future.microtask(() {
      suggestionsController.remove();
    });
    super.dispose();
  }

  String _applyConfiguredLanguageFilter(String text) {
    return applySearchLanguageFilter(
      text,
      sourceKey: sourceKey,
      setting: GlobalPreferenceStore(
        appdata.settings,
      ).read(DiscoveryPreferences.autoAddLanguageFilter),
    );
  }

  @override
  void initState() {
    sourceKey = widget.sourceKey;
    text = _applyConfiguredLanguageFilter(widget.text);
    controller = SearchBarController(currentText: text, onSearch: search);
    options = widget.options ?? const [];
    validateOptions();
    unawaited(_recordSearchHistory(text));
    suggestionsController = _SuggestionsController(controller, sourceKey);
    super.initState();
  }

  void validateOptions() {
    var source = ComicSource.find(sourceKey);
    if (source == null) {
      return;
    }
    var searchOptions = source.searchPageData!.searchOptions;
    if (searchOptions == null) {
      return;
    }
    if (options.length != searchOptions.length) {
      options = searchOptions.map((e) => e.defaultValue).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    var source = ComicSource.find(sourceKey);
    return ComicList(
      key: Key(text + options.toString() + sourceKey),
      errorLeading: AppSearchBar(controller: controller, action: buildAction()),
      buildFavoriteSelectionLeading: (selectComics) => SliverSearchBar(
        controller: controller,
        onChanged: onChanged,
        action: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            buildAction(),
            IconButton(
              tooltip: 'Select comics'.tl,
              icon: const Icon(Icons.checklist),
              onPressed: selectComics == null
                  ? null
                  : () {
                      controller.currentText = controller.text;
                      suggestionsController.remove();
                      FocusManager.instance.primaryFocus?.unfocus();
                      selectComics();
                    },
            ),
          ],
        ),
      ),
      loadPage: source!.searchPageData!.loadPage == null
          ? null
          : (i) {
              return source.searchPageData!.loadPage!(text, i, options);
            },
      loadNext: source.searchPageData!.loadNext == null
          ? null
          : (i) {
              return source.searchPageData!.loadNext!(text, i, options);
            },
    );
  }

  Widget buildAction() {
    Future<void> openFilters() async {
      if (suggestionOverlay != null) {
        suggestionsController.remove();
      }

      var previousOptions = List<String>.from(options);
      var previousSourceKey = sourceKey;
      if (MobileUi.enabledOf(context)) {
        FocusManager.instance.primaryFocus?.unfocus();
        final result = await Navigator.of(context, rootNavigator: true).push(
          mobileLargeSheetRoute<_SearchFilters>(
            context: context,
            builder: (_) => _SearchSettingsDialog(state: this, mobile: true),
          ),
        );
        if (!mounted ||
            result == null ||
            ComicSource.find(result.source)?.searchPageData == null) {
          return;
        }
        sourceKey = result.source;
        options = result.options;
      } else {
        await showDialog<void>(
          context: context,
          useRootNavigator: true,
          builder: (_) => _SearchSettingsDialog(state: this),
        );
        if (!mounted) return;
      }
      if (!previousOptions.isEqualTo(options) ||
          previousSourceKey != sourceKey) {
        text = _applyConfiguredLanguageFilter(controller.text);
        controller.currentText = text;
        setState(() {});
      }
    }

    if (MobileUi.enabledOf(context)) {
      return MobileToolbarButton(
        label: 'Settings'.tl,
        icon: const Icon(Icons.tune, size: 20),
        onPressed: openFilters,
      );
    }
    return Tooltip(
      message: 'Settings'.tl,
      child: IconButton(icon: const Icon(Icons.tune), onPressed: openFilters),
    );
  }
}

class _SuggestionsController {
  _SuggestionsState? _state;

  final SearchBarController controller;

  final String sourceKey;

  OverlayEntry? entry;
  LocalHistoryEntry? _back;

  void bindBack(ModalRoute<dynamic> route) {
    final back = _back = LocalHistoryEntry(
      impliesAppBarDismissal: false,
      onRemove: () {
        _back = null;
        remove();
      },
    );
    route.addLocalHistoryEntry(back);
  }

  void updateWidget() {
    _state?.update();
  }

  void remove() {
    final current = entry;
    entry = null;
    current?.remove();
    current?.dispose();
    final back = _back;
    _back = null;
    back?.remove();
  }

  var suggestions = <Pair<String, TranslationType>>[];

  void findSuggestions() {
    suggestions.clear();

    appendTagSuggestions(controller.text, suggestions, limit: 201);
  }

  _SuggestionsController(this.controller, this.sourceKey);
}

class _Suggestions extends StatefulWidget {
  const _Suggestions({required this.controller});

  final _SuggestionsController controller;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  void update() {
    setState(() {});
  }

  @override
  void initState() {
    widget.controller._state = this;
    super.initState();
  }

  @override
  void didUpdateWidget(covariant _Suggestions oldWidget) {
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._state = null;
      widget.controller._state = this;
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  void dispose() {
    if (identical(widget.controller._state, this)) {
      widget.controller._state = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return buildSuggestions(context);
  }

  Widget buildSuggestions(BuildContext context) {
    final mobile = MobileUi.enabledOf(context);
    final showMethod = MediaQuery.sizeOf(context).width < 600;
    final showTranslation = appLocale.languageCode == 'zh';
    void clear() {
      widget.controller.suggestions.clear();
      widget.controller.remove();
    }

    Widget buildItem(Pair<String, TranslationType> value) {
      var subTitle = TagsTranslation.translationTagWithNamespace(
        value.left,
        value.right.name,
      );
      if (mobile) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: MobileSearchTagSuggestion(
            tag: value.left,
            namespace: value.right.name,
            translation: showTranslation ? subTitle : null,
            onSelected: () => onSelected(value.left, value.right),
          ),
        );
      }
      return ListTile(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(child: Text(value.left, maxLines: 2)),
            if (!showMethod) const SizedBox(width: 12),
            if (!showMethod && showTranslation)
              Text(
                subTitle,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
          ],
        ),
        subtitle: (showMethod && showTranslation) ? Text(subTitle) : null,
        trailing: Text(value.right.name, style: const TextStyle(fontSize: 13)),
        onTap: () => onSelected(value.left, value.right),
      );
    }

    if (mobile) {
      return CustomScrollView(
        primary: false,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: MobileSearchSectionHeader(
                'Suggestions'.tl,
                leading: const Icon(Icons.hub_outlined, size: 20),
                action: MobileToolbarButton(
                  label: 'Clear'.tl,
                  icon: const prism.GlyphIcon(prism.Glyphs.clearField),
                  onPressed: clear,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: widget.controller.suggestions.length,
              itemBuilder: (_, index) =>
                  buildItem(widget.controller.suggestions[index]),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.hub_outlined),
          title: Text("Suggestions".tl),
          trailing: Tooltip(
            message: "Clear".tl,
            child: IconButton(
              icon: const Icon(Icons.clear_all),
              onPressed: clear,
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: widget.controller.suggestions.length,
            itemBuilder: (context, index) =>
                buildItem(widget.controller.suggestions[index]),
          ),
        ),
      ],
    );
  }

  bool check(String text, String key, String value) {
    if (text.removeAllBlank == "") {
      return false;
    }
    if (key.length >= text.length && key.substring(0, text.length) == text ||
        (key.contains(" ") &&
            key.split(" ").last.length >= text.length &&
            key.split(" ").last.substring(0, text.length) == text)) {
      return true;
    } else if (value.length >= text.length && value.contains(text)) {
      return true;
    }
    return false;
  }

  void onSelected(String text, TranslationType? type) {
    var controller = widget.controller.controller;
    var words = controller.text.split(" ");
    if (words.length >= 2 &&
        check(
          "${words[words.length - 2]} ${words[words.length - 1]}",
          text,
          text.translateTagsToCN,
        )) {
      controller.text = controller.text.replaceLast(
        "${words[words.length - 2]} ${words[words.length - 1]}",
        "",
      );
    } else {
      controller.text = controller.text.replaceLast(
        words[words.length - 1],
        "",
      );
    }
    final source = ComicSource.find(widget.controller.sourceKey);
    String insert;
    if (source?.onTagSuggestionSelected != null) {
      insert = source!.onTagSuggestionSelected!(type?.name ?? '', text);
    } else {
      var t = text;
      if (t.contains(' ')) t = "'$t'";
      insert = type != null ? "${type.name}:$t" : t;
    }
    controller.text += "$insert ";
    widget.controller.suggestions.clear();
    widget.controller.remove();
  }
}

typedef _SearchFilters = ({String source, List<String> options});

class _SearchSettingsDialog extends StatefulWidget {
  const _SearchSettingsDialog({required this.state, this.mobile = false});

  final bool mobile;

  final _SearchResultPageState state;

  @override
  State<_SearchSettingsDialog> createState() => _SearchSettingsDialogState();
}

class _SearchSettingsDialogState extends State<_SearchSettingsDialog> {
  late String searchTarget;

  late List<String> options;

  @override
  void initState() {
    searchTarget = widget.state.sourceKey;
    options = List.of(widget.state.options);
    super.initState();
  }

  void onChanged() {
    // The phone sheet is dismissible by dragging: apply only its confirmed
    // result. Preserve the existing desktop dialog's live selection.
    if (widget.mobile) return;
    widget.state.sourceKey = searchTarget;
    widget.state.options = options;
  }

  @override
  Widget build(BuildContext context) {
    var sources = ComicSource.all();
    var enabled =
        GlobalPreferenceStore(
          appdata.settings,
        ).read(DiscoveryPreferences.searchSources) ??
        const <String>[];
    sources = sources
        .where((e) => enabled.contains(e.key) && e.searchPageData != null)
        .toList(growable: false);
    void pickSource(String key) {
      final page = ComicSource.find(key)?.searchPageData;
      if (page == null) return;
      setState(() {
        searchTarget = key;
        final searchOptions = page.searchOptions ?? <SearchOptions>[];
        options = searchOptions.map((e) => e.defaultValue).toList();
        onChanged();
      });
    }

    void confirm() {
      if (widget.mobile) {
        if (ModalRoute.of(context)?.isCurrent != true) return;
        Navigator.pop<_SearchFilters>(context, (
          source: searchTarget,
          options: List.of(options),
        ));
      } else {
        context.pop();
      }
    }

    final body = Column(
      children: [
        if (widget.mobile)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: SettingChoiceRow(
              title: Text('Search in'.tl),
              choice: MobileChoice<String>(
                label: 'Search in'.tl,
                value: searchTarget,
                options: [
                  for (final source in sources)
                    MobileChoiceOption(source.key, source.name.tl),
                ],
                setting: true,
                onChanged: pickSource,
              ),
            ),
          )
        else ...[
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text('Search in'.tl),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final source in sources)
                OptionChip(
                  text: source.name.tl,
                  isSelected: searchTarget == source.key,
                  onTap: () => pickSource(source.key),
                ),
            ],
          ).fixWidth(double.infinity).paddingHorizontal(16),
        ],
        buildSearchOptions(),
        const SizedBox(height: 24),
        if (widget.mobile)
          prism.FilledButton(onPressed: confirm, child: Text('Confirm'.tl))
        else
          FilledButton(onPressed: confirm, child: Text('Confirm'.tl)),
      ],
    ).fixWidth(double.infinity);
    if (!widget.mobile) {
      return ContentDialog(title: 'Settings'.tl, content: body);
    }
    return MobileChoiceSheetFrame(
      title: 'Settings'.tl,
      onClose: () => Navigator.pop(context),
      child: SingleChildScrollView(
        primary: true,
        padding: const EdgeInsets.only(bottom: 16),
        child: body,
      ),
    );
  }

  Widget buildSearchOptions() {
    var children = <Widget>[];

    final searchOptions =
        ComicSource.find(searchTarget)?.searchPageData?.searchOptions ??
        <SearchOptions>[];
    if (searchOptions.length != options.length) {
      options = searchOptions.map((e) => e.defaultValue).toList();
    }
    if (searchOptions.isEmpty) {
      return const SizedBox();
    }
    for (int i = 0; i < searchOptions.length; i++) {
      final option = searchOptions[i];
      children.add(
        SearchOptionWidget(
          key: ValueKey((searchTarget, i)),
          option: option,
          value: options[i],
          onChanged: (value) {
            setState(() {
              options[i] = value;
              onChanged();
            });
          },
          sourceKey: searchTarget,
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: settingGroup(context, children),
      ),
    );
  }
}
