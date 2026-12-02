import 'mobile_setting_row.dart';

import 'package:venera_next/foundation/keyword_settings_store.dart';
import 'package:venera_next/foundation/keyword_filter.dart';
import 'package:flutter/material.dart';
import 'package:prism_ui/color.dart' as prism show ColorSchemeExtension;
import 'package:prism_ui/common_button.dart' as prism;
import 'package:prism_ui/context.dart' as prism;
import 'package:prism_ui/form_sheet.dart' as prism;
import 'package:prism_ui/icons/icons.dart' as prism;
import 'package:prism_ui/text_field.dart' as prism;
import 'package:prism_ui/typography.dart' as prism;
import 'package:venera_next/components/keyword_match_preview.dart';
import 'package:venera_next/components/keyword_rule_labels.dart';
import 'package:venera_next/components/message.dart';
import 'package:venera_next/components/mobile_choice.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/pop_up_widget.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/components/window_selection_task.dart';
import 'package:venera_next/features/favorites/favorites_scope.dart';
import 'package:venera_next/features/comic_widgets/keyword_hidden_notice.dart';
import 'package:venera_next/foundation/selection_operation.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/global_preference_store.dart';
import 'package:venera_next/foundation/translations.dart';

final _keywordSettings = KeywordSettingsStore(
  readSettings: () => appdata.settings,
  updateSettings: (change) => appdata.updateSettings(change),
);

Future<void> showKeywordRuleEditor(
  BuildContext context, {
  required BlockedKeywordList target,
  KeywordRule? rule,
}) => _showRuleEditor(
  context,
  (mobile) =>
      KeywordRuleEditor(target: target, initialRule: rule, mobile: mobile),
);

Future<void> showAuthorRuleEditor(BuildContext context, String author) =>
    _showRuleEditor(
      context,
      (mobile) => KeywordRuleEditor._author(author: author, mobile: mobile),
    );

Future<void> _showRuleEditor(
  BuildContext context,
  KeywordRuleEditor Function(bool mobile) buildEditor,
) {
  final work = context.getInheritedWidgetOfExactType<SettingsSaveScope>()?.work;
  final mobile = MobileUi.enabledOf(context);
  Widget editor(BuildContext _) {
    final body = buildEditor(mobile);
    return work == null ? body : SettingsSaveScope(work: work, child: body);
  }

  if (mobile) {
    // Keep the root owner used by the diagnostic sheet and the old dialog:
    // closing the editor returns to the same reason list, not its source page.
    return Navigator.of(context, rootNavigator: true).push<void>(
      _KeywordFormSheetRoute(
        reducedMotion: MediaQuery.disableAnimationsOf(context),
        barrierColor: prism.BuildContextExtension(
          context,
        ).colorScheme.alertScrim,
        barrierLabel: 'Close'.tl,
        builder: editor,
      ),
    );
  }
  return showDialog<void>(
    context: context,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: editor,
  );
}

class _KeywordFormSheetRoute extends prism.FormSheetRoute<void> {
  _KeywordFormSheetRoute({
    required this.reducedMotion,
    required super.barrierColor,
    required super.barrierLabel,
    required super.builder,
  });

  final bool reducedMotion;

  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : super.transitionDuration;
}

class KeywordBlockingSettings extends StatefulWidget {
  const KeywordBlockingSettings({super.key, this.comments = false});
  final bool comments;

  @override
  State<KeywordBlockingSettings> createState() =>
      _KeywordBlockingSettingsState();
}

class _KeywordBlockingSettingsState
    extends SettingsSaveState<KeywordBlockingSettings> {
  bool _scanning = false;

  Future<void> _scanFavorites() async {
    if (_scanning || !acceptsSettingsChanges) return;
    final store = FavoritesScope.capture(context);
    final manager = store.manager;
    final generation = manager.connectionGeneration;
    final owner = WindowSelectionTask(context);
    setState(() => _scanning = true);
    try {
      final comics = await owner.run((operation) async {
        operation.checkActive();
        return manager.getAllComicsAsync();
      });
      if (!mounted ||
          !owner.canPresent ||
          !store.isCurrent ||
          generation != manager.connectionGeneration) {
        return;
      }
      setState(() => _scanning = false);
      await showKeywordFilterReview(
        context,
        comics: () => comics,
        description:
            'Favorites are always visible. Review matches here to improve your rules.'
                .tl,
      );
    } on SelectionCancelled {
      // The settings page or its library was retired.
    } catch (error) {
      if (mounted && owner.canPresent) {
        context.showMessage(message: error.toString());
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  BlockedKeywordList get _target =>
      widget.comments ? BlockedKeywordList.comments : BlockedKeywordList.comics;

  @override
  void initState() {
    super.initState();
    appdata.settings.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _add() {
    if (!acceptsSettingsChanges) return;
    showKeywordRuleEditor(context, target: _target);
  }

  void _delete(BlockedKeywordList target, KeywordRule rule) {
    var removed = false;
    saveSetting(
      (target, rule.keyword),
      () async {
        removed = await _keywordSettings.removeRule(target, rule);
      },
      onSaved: () {
        if (!removed && mounted) {
          context.showMessage(
            message: 'The rule changed. Close and reopen the editor.'.tl,
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    final rules = _keywordSettings.rules(target);
    return protectSettings(
      PopUpWidgetScaffold(
        title:
            (widget.comments ? 'Comment keyword blocking' : 'Keyword blocking')
                .tl,
        onBack: leaveSettings,
        tailing: [
          ?settingsSaveError,
          TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: Text('Add'.tl),
          ),
        ],
        body: ListView.builder(
          itemCount: rules.length + (widget.comments ? 0 : 1),
          itemBuilder: (context, index) {
            if (!widget.comments && index == 0) {
              return SettingRow(
                leading: const Icon(Icons.manage_search),
                title: Text('Scan local favorites'.tl),
                subtitle: Text(
                  'Review keyword and author matches without hiding favorites.'
                      .tl,
                ),
                trailing: _scanning
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.chevron_right),
                onTap: _scanning ? null : _scanFavorites,
              );
            }
            if (!widget.comments) index--;
            final rule = rules[index];
            return SettingRow(
              title: Text(
                rule.keyword.isEmpty ? 'Empty keyword'.tl : rule.keyword,
              ),
              subtitle: Text(keywordRuleSummary(rule)),
              onTap: acceptsSettingsChanges
                  ? () => showKeywordRuleEditor(
                      context,
                      target: target,
                      rule: rule,
                    )
                  : null,
              trailing: IconButton(
                tooltip: 'Delete'.tl,
                icon: const Icon(Icons.close),
                onPressed: () => _delete(target, rule),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    appdata.settings.removeListener(_refresh);
    super.dispose();
  }
}

class KeywordRuleEditor extends StatefulWidget {
  const KeywordRuleEditor({
    super.key,
    required BlockedKeywordList this.target,
    this.initialRule,
    this.mobile = false,
  }) : initialAuthor = null;
  const KeywordRuleEditor._author({
    required String author,
    required this.mobile,
  }) : initialAuthor = author,
       target = null,
       initialRule = null;

  final BlockedKeywordList? target;
  final KeywordRule? initialRule;
  final String? initialAuthor;
  final bool mobile;

  @override
  State<KeywordRuleEditor> createState() => _KeywordRuleEditorState();
}

class _KeywordRuleEditorState extends SettingsSaveState<KeywordRuleEditor> {
  final _form = GlobalKey<FormState>();
  late final _controller = TextEditingController(
    text: widget.initialAuthor?.trim() ?? widget.initialRule?.keyword,
  );
  final _sample = TextEditingController();
  late KeywordMatchMode _mode =
      widget.initialRule?.mode ?? KeywordMatchMode.contains;
  late bool _caseSensitive = widget.initialRule?.caseSensitive ?? false;
  bool _modeChosen = false;
  bool _showPreview = false;
  bool _stale = false;
  bool _deleteAccepted = false;
  bool _deletePublished = false;
  bool _deleteAuthorityLost = false;
  String? _error;

  bool get _author => widget.initialAuthor != null;
  bool get _comments => widget.target == BlockedKeywordList.comments;
  String? get _originalWord =>
      widget.initialAuthor ?? widget.initialRule?.keyword;
  String get _fieldLabel => (_author ? 'Author' : 'Keyword').tl;
  String get _duplicate =>
      (_author ? 'Author already exists' : 'Keyword already exists').tl;
  bool get _editable =>
      !savingSettings && !hasSettingsSaveError && !_stale && !_deleteAccepted;
  bool get _shortAbbreviation =>
      KeywordRule.isShortAbbreviation(_controller.text);

  KeywordRule get _candidate {
    final original = widget.initialRule;
    final raw = _controller.text;
    final word = raw == original?.keyword ? raw : raw.trim();
    if (original?.isLegacy == true &&
        _mode == original!.mode &&
        _caseSensitive == original.caseSensitive) {
      return KeywordRule.legacy(word, caseSensitive: _caseSensitive);
    }
    return KeywordRule(word, mode: _mode, caseSensitive: _caseSensitive);
  }

  void _wordChanged(String value) {
    setState(() {
      _error = null;
      if (_originalWord == null && !_modeChosen) {
        _mode = _shortAbbreviation
            ? KeywordMatchMode.wholeWord
            : KeywordMatchMode.contains;
      }
    });
  }

  Future<void> _save() async {
    if (!acceptsSettingsChanges || savingSettings || hasSettingsSaveError) {
      return;
    }
    if (_stale || !_form.currentState!.validate()) return;
    final target = widget.target;
    final author = widget.initialAuthor;
    final name = _controller.text.trim();
    final candidate = author == null ? _candidate : null;
    final original = widget.initialRule;
    var result = KeywordRuleSaveResult.changed;
    var authorPublished = false;
    await saveSetting(
      (target, _originalWord ?? candidate!.keyword),
      () async {
        result = author == null
            ? await _keywordSettings.saveRule(
                target!,
                candidate!,
                replacing: original,
              )
            : await _editAuthor(
                author,
                name,
                alreadyPublished: authorPublished,
                onPublished: () => authorPublished = true,
              );
      },
      onSaved: () {
        if (!mounted) return;
        if (result == KeywordRuleSaveResult.saved) {
          // Route ownership is released only after the durable save finishes.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) leaveSettings();
          });
        } else {
          setState(() {
            _stale = result == KeywordRuleSaveResult.changed;
            _error = _stale
                ? 'The rule changed. Close and reopen the editor.'.tl
                : _duplicate;
          });
        }
      },
    );
  }

  Future<void> _delete() async {
    final word = _originalWord;
    final target = widget.target;
    final original = widget.initialRule;
    if (word == null || !_editable || !acceptsSettingsChanges) return;
    final title = 'Delete rule'.tl;
    final description = Text(
      (_author
              ? 'Delete the author rule "@a"?'
              : 'Delete the keyword rule "@a"?')
          .tlParams({'a': word}),
    );
    const confirmKey = ValueKey('keyword-rule-delete-confirm');
    final confirmed = widget.mobile
        ? await showMobileConfirmDialog<bool>(
            context: context,
            title: title,
            content: description,
            destructive: true,
            cancelLabel: 'Cancel'.tl,
            confirmLabel: 'Delete'.tl,
            confirmKey: confirmKey,
            confirm: () => true,
          )
        : await showDialog<bool>(
            context: context,
            animationStyle: MediaQuery.disableAnimationsOf(context)
                ? AnimationStyle.noAnimation
                : null,
            builder: (context) => AlertDialog(
              title: Text(title),
              content: description,
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text('Cancel'.tl),
                ),
                FilledButton(
                  key: confirmKey,
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text('Delete'.tl),
                ),
              ],
            ),
          );
    if (confirmed != true ||
        !mounted ||
        !_editable ||
        !acceptsSettingsChanges) {
      return;
    }
    setState(() => _deleteAccepted = true);
    var removed = false;
    await saveSetting(
      (target, word, 'delete'),
      () async {
        removed = original == null
            ? await _editAuthor(
                    word,
                    null,
                    alreadyPublished: _deletePublished,
                    onPublished: () => _deletePublished = true,
                  ) ==
                  KeywordRuleSaveResult.saved
            : await _keywordSettings.removeRule(
                target!,
                original,
                isOriginal: () => !_deleteAuthorityLost,
                alreadyPublished: _deletePublished,
                onRemoved: () => _deletePublished = true,
              );
      },
      onSaved: () {
        if (!removed) {
          setState(() {
            _deleteAccepted = false;
            _stale = true;
            _error = 'The rule changed. Close and reopen the editor.'.tl;
          });
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) leaveSettings();
          });
        }
      },
    );
  }

  Future<KeywordRuleSaveResult> _editAuthor(
    String original,
    String? name, {
    required bool alreadyPublished,
    required VoidCallback onPublished,
  }) => appdata.updateSettings((draft) {
    final preferences = GlobalPreferenceStore(draft);
    final authors = preferences.read(KeywordPreferences.authors);
    final index = authors.indexOf(original);
    // Appdata publishes its draft even if writing to disk fails. Retry only
    // the captured assignment and leave a subsequently restored rule alone.
    if (alreadyPublished) {
      return (index < 0 && (name == null || authors.contains(name)))
          ? KeywordRuleSaveResult.saved
          : KeywordRuleSaveResult.changed;
    }
    if (_deleteAuthorityLost || index < 0) return KeywordRuleSaveResult.changed;
    if (name == original) return KeywordRuleSaveResult.saved;
    if (name != null && authors.contains(name)) {
      return KeywordRuleSaveResult.duplicate;
    }
    final edited = authors.toList()..removeAt(index);
    if (name != null) edited.insert(index, name);
    preferences.write(KeywordPreferences.authors, edited);
    onPublished();
    return KeywordRuleSaveResult.saved;
  });

  bool _containsAuthor(String author) => GlobalPreferenceStore(
    appdata.settings,
  ).read(KeywordPreferences.authors).contains(author);

  void _observeRuleForDeletion() {
    final original = _originalWord;
    if (original == null || _deletePublished) return;
    final exists = _author
        ? _containsAuthor(original)
        : _keywordSettings.ruleFor(widget.target!, original) ==
              widget.initialRule;
    if (!exists) {
      _deleteAuthorityLost = true;
    }
  }

  @override
  void initState() {
    super.initState();
    _observeRuleForDeletion();
    appdata.settings.addListener(_observeRuleForDeletion);
  }

  Widget _preview() {
    final candidate = _candidate;
    final filter = KeywordFilter.rules([candidate]);
    final sample = _sample.text;
    final match = candidate.keyword.trim().isEmpty || sample.isEmpty
        ? null
        : _comments
        ? filter.commentMatch(sample)
        : filter.comicMatch(
            title: _mode == KeywordMatchMode.exactTag ? '' : sample,
            description: '',
            tags: _mode == KeywordMatchMode.exactTag ? [sample] : const [],
          );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.mobile)
          _mobileField(
            context,
            label: _sampleLabel,
            horizontalInset: 0,
            child: prism.TextField(
              key: const ValueKey('keyword-rule-sample'),
              controller: _sample,
              enabled: _editable,
              minLines: 1,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
            ),
          )
        else
          TextField(
            key: const ValueKey('keyword-rule-sample'),
            controller: _sample,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: _sampleLabel,
            ),
            onChanged: (_) => setState(() {}),
          ),
        const SizedBox(height: 8),
        if (sample.isNotEmpty && candidate.keyword.trim().isNotEmpty) ...[
          Text(
            match == null ? 'Will stay visible'.tl : 'Will be hidden'.tl,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          if (match != null) KeywordMatchPreview(match: match),
        ] else
          Text('Enter sample text to check this rule.'.tl),
      ],
    );
    return widget.mobile
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: content,
          )
        : content;
  }

  void _chooseMode(KeywordMatchMode mode) => setState(() {
    _modeChosen = true;
    _mode = mode;
  });

  String get _title => _author
      ? 'Author blocking'.tl
      : widget.initialRule == null
      ? 'Add keyword'.tl
      : 'Edit keyword'.tl;

  String get _saveLabel => _originalWord == null ? 'Add'.tl : 'Save'.tl;

  String get _sampleLabel => _comments
      ? 'Sample comment'.tl
      : _mode == KeywordMatchMode.exactTag
      ? 'Sample tag'.tl
      : 'Sample title'.tl;

  String get _modeHelp => _comments && _mode == KeywordMatchMode.contains
      ? 'Matches text anywhere in a comment.'.tl
      : _mode.help;

  String? get _abbreviationHint =>
      !_shortAbbreviation || _mode == KeywordMatchMode.exactTag
      ? null
      : _mode == KeywordMatchMode.wholeWord
      ? 'Whole word is recommended for short English abbreviations.'.tl
      : 'Short abbreviations may match longer words. Try Whole word.'.tl;

  Iterable<KeywordMatchMode> get _modes => KeywordMatchMode.values.where(
    (mode) => !_comments || mode != KeywordMatchMode.exactTag,
  );

  String? _validateWord(String? _) {
    if (_author) {
      final name = _controller.text.trim();
      if (name.isEmpty) return 'Author cannot be blank'.tl;
      return name != widget.initialAuthor && _containsAuthor(name)
          ? _duplicate
          : null;
    }
    final word = _candidate.keyword;
    if (word.trim().isEmpty) return 'Keyword cannot be blank'.tl;
    if (word != widget.initialRule?.keyword &&
        _keywordSettings.contains(widget.target!, word)) {
      return _duplicate;
    }
    return null;
  }

  void _togglePreview() => setState(() => _showPreview = !_showPreview);

  Widget _ignoreCase({EdgeInsetsGeometry? contentPadding}) => SettingSwitchRow(
    contentPadding: contentPadding,
    title: Text('Ignore case'.tl),
    value: !_caseSensitive,
    onChanged: _editable
        ? (value) => setState(() => _caseSensitive = !value)
        : null,
  );

  Widget _mobileField(
    BuildContext context, {
    required String label,
    required Widget child,
    double horizontalInset = 16,
  }) => Padding(
    padding: EdgeInsets.symmetric(horizontal: horizontalInset),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        ExcludeSemantics(
          child: Text(label, style: prism.AppTextStyle.headline.of(context)),
        ),
        Semantics(label: label, child: child),
      ],
    ),
  );

  Widget _mobileEditor(BuildContext context) {
    final colors = prism.BuildContextExtension(context).colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: Form(
        key: _form,
        // The Prism route already accounts for keyboard insets. One scroll
        // region keeps the fields and actions reachable even in a short view.
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.only(top: 4, bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, end: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        namesRoute: true,
                        child: Text(
                          _title,
                          style: prism.AppTextStyle.headline.of(context),
                        ),
                      ),
                    ),
                    MobileToolbarButton(
                      key: const ValueKey('keyword-editor-close'),
                      label: 'Close'.tl,
                      icon: const prism.GlyphIcon(prism.Glyphs.close),
                      onPressed: acceptsSettingsChanges && !savingSettings
                          ? leaveSettings
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _mobileField(
                context,
                label: _fieldLabel,
                child: prism.TextFormField(
                  key: const ValueKey('keyword-rule-word'),
                  controller: _controller,
                  enabled: _editable,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: prism.InputDecoration(
                    errorText: _error,
                    errorMaxLines: 4,
                  ),
                  validator: _validateWord,
                  onChanged: _wordChanged,
                ),
              ),
              if (!_author) ...[
                const SizedBox(height: 16),
                ...settingGroup(context, [
                  SettingChoiceRow(
                    title: Text('Matching method'.tl),
                    enabled: _editable,
                    choice: MobileChoice<KeywordMatchMode>(
                      label: 'Matching method'.tl,
                      value: _mode,
                      setting: true,
                      options: [
                        for (final mode in _modes)
                          MobileChoiceOption(mode, mode.label),
                      ],
                      onChanged: _editable ? _chooseMode : null,
                    ),
                  ),
                  _ignoreCase(),
                ]),
                SettingFootnote(_modeHelp),
                if (_abbreviationHint case final hint?) SettingFootnote(hint),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: prism.TextButton.icon(
                      onPressed: _togglePreview,
                      icon: RotatedBox(
                        quarterTurns: _showPreview ? 2 : 0,
                        child: const prism.GlyphIcon(prism.Glyphs.chevronDown),
                      ),
                      label: Text(
                        _showPreview ? 'Hide test'.tl : 'Test match'.tl,
                      ),
                    ),
                  ),
                ),
                if (_showPreview) _preview(),
              ],
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (savingSettings || hasSettingsSaveError)
                      settingsSaveStatus,
                    if (_originalWord != null)
                      prism.TextButton(
                        key: ValueKey(('keyword-rule-delete', _editable)),
                        style: prism.ButtonStyle.from(
                          foregroundColor: colors.error,
                        ),
                        onPressed: _editable ? _delete : null,
                        child: Text('Delete'.tl),
                      ),
                    prism.FilledButton(
                      key: ValueKey(('keyword-rule-save', _editable)),
                      onPressed: _editable ? _save : null,
                      child: Text(_saveLabel),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => protectSettings(
    widget.mobile ? _mobileEditor(context) : _desktopEditor(context),
  );

  Widget _desktopEditor(BuildContext context) => ContentDialog(
    title: _title,
    content: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const ValueKey('keyword-rule-word'),
              controller: _controller,
              enabled: _editable,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: _fieldLabel,
                errorText: _error,
                errorMaxLines: 4,
              ),
              validator: _validateWord,
              onChanged: _wordChanged,
            ),
            if (!_author) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<KeywordMatchMode>(
                key: ValueKey(_mode),
                initialValue: _mode,
                isExpanded: true,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: 'Matching method'.tl,
                ),
                items: [
                  for (final mode in _modes)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
                onChanged: _editable ? (mode) => _chooseMode(mode!) : null,
              ),
              const SizedBox(height: 8),
              Text(_modeHelp),
              if (_abbreviationHint case final hint?) ...[
                const SizedBox(height: 8),
                Text(hint),
              ],
              _ignoreCase(contentPadding: EdgeInsets.zero),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _togglePreview,
                  icon: Icon(
                    _showPreview ? Icons.expand_less : Icons.expand_more,
                  ),
                  label: Text(_showPreview ? 'Hide test'.tl : 'Test match'.tl),
                ),
              ),
              if (_showPreview) _preview(),
            ],
          ],
        ),
      ),
    ),
    actions: [
      settingsSaveStatus,
      if (_originalWord != null)
        TextButton(
          onPressed: _editable ? _delete : null,
          child: Text(
            'Delete'.tl,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      FilledButton(
        onPressed: _editable ? _save : null,
        child: Text(_saveLabel),
      ),
    ],
  );

  @override
  void dispose() {
    appdata.settings.removeListener(_observeRuleForDeletion);
    _controller.dispose();
    _sample.dispose();
    super.dispose();
  }
}
