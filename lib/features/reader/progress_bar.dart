import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter/services.dart';
import 'package:venera_next/components/effects.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

import 'chrome_action.dart';
import 'information_text.dart';

/// Presentation for progress and actions. The content owner supplies commands.
class ReaderBottomBar extends StatefulWidget {
  const ReaderBottomBar({
    super.key,
    required this.label,
    required this.actions,
    required this.page,
    required this.maxPage,
    required this.reversed,
    required this.isOpen,
    required this.onPageChanged,
    required this.onPrevious,
    required this.onNext,
    this.progressIdentity,
    this.followPage = false,
    this.livePage,
    this.usePrism = false,
    this.previousTooltip,
    this.nextTooltip,
  });
  static const height = 105.0;
  final String? label;
  final List<Widget> actions;
  final int page;
  final int maxPage;
  final bool reversed;
  final bool isOpen;
  final bool usePrism;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final Object? progressIdentity;
  final bool followPage;
  final ValueListenable<int>? livePage;
  final String? previousTooltip, nextTooltip;

  @override
  State<ReaderBottomBar> createState() => _ReaderBottomBarState();
}

class _ReaderBottomBarState extends State<ReaderBottomBar> {
  Object? _edgeInputs;
  (Widget, Widget)? _mobileEdges;

  (Widget, Widget) _pageEdges(BuildContext context) {
    final previous =
        widget.previousTooltip ??
        MaterialLocalizations.of(context).previousPageTooltip;
    final next =
        widget.nextTooltip ?? MaterialLocalizations.of(context).nextPageTooltip;
    ReaderChromeAction action(
      String title,
      IconData icon,
      VoidCallback press,
    ) => ReaderChromeAction(
      overArtwork: widget.usePrism,
      label: title,
      icon: Icon(icon),
      onPressed: press,
    );
    if (!widget.usePrism) {
      _edgeInputs = null;
      _mobileEdges = null;
      return (
        action(previous, Icons.first_page, widget.onPrevious),
        action(next, Icons.last_page, widget.onNext),
      );
    }

    final identity = widget.progressIdentity;
    final inputs = (
      identity ?? (widget.onPrevious, widget.onNext),
      previous,
      next,
    );
    if (_edgeInputs == inputs) return _mobileEdges!;
    _edgeInputs = inputs;

    VoidCallback press({required bool forward}) {
      final original = forward ? widget.onNext : widget.onPrevious;
      if (identity == null) return original;
      return () {
        if (!mounted ||
            !widget.usePrism ||
            widget.progressIdentity != identity) {
          return;
        }
        (forward ? widget.onNext : widget.onPrevious)();
      };
    }

    // Slider updates leave the stationary buttons' paint records intact.
    Widget edge(Widget button) => RepaintBoundary(child: button);
    return _mobileEdges = (
      edge(action(previous, Icons.first_page, press(forward: false))),
      edge(action(next, Icons.last_page, press(forward: true))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bar = widget;
    final edges = bar.maxPage > 0 ? _pageEdges(context) : null;
    final child = SizedBox(
      height: ReaderBottomBar.height,
      child: Column(
        children: [
          const SizedBox(height: 8),
          if (edges case (final previous, final next))
            Row(
              children: [
                const SizedBox(width: 8),
                previous,
                Expanded(
                  // Keep press, focus and slider animations local to the track.
                  child: RepaintBoundary(
                    child: ReaderProgressSlider(
                      key: ValueKey((bar.progressIdentity, bar.isOpen)),
                      page: bar.page,
                      livePage: bar.livePage,
                      maxPage: bar.maxPage,
                      reversed: bar.reversed,
                      enabled: bar.isOpen,
                      followPage: bar.followPage,
                      onChanged: bar.onPageChanged,
                    ),
                  ),
                ),
                next,
                const SizedBox(width: 8),
              ],
            ),
          if (bar.usePrism)
            Flexible(
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: bar.actions,
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constrains) {
                final label = bar.label;
                final labelSize = TextPainter(
                  text: TextSpan(
                    text: label,
                    style: DefaultTextStyle.of(context).style,
                  ),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  maxLines: 1,
                )..layout();
                // Keep the existing 24px badge and 48px actions. When scaled
                // text cannot fit, use the same actions-only layout as phones.
                final small =
                    label == null ||
                    labelSize.height > 20 ||
                    constrains.maxWidth <
                        bar.actions.length * 56 + labelSize.width + 32;
                labelSize.dispose();
                return Row(
                  children: [
                    if (!small) ...[
                      Container(
                        height: 24,
                        padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(child: Text(label)),
                      ).paddingLeft(16),
                      const Spacer(),
                      for (final button in bar.actions)
                        button.paddingHorizontal(4),
                      const SizedBox(width: 4),
                    ] else
                      for (final button in bar.actions)
                        Expanded(child: Center(child: button)),
                  ],
                );
              },
            ),
        ],
      ),
    );

    final padding = context.padding;
    final inset = EdgeInsets.fromLTRB(
      padding.left,
      0,
      padding.right,
      padding.bottom,
    );
    // Padding/Row do not paint or hit-test the gaps between the controls.
    if (bar.usePrism) return Padding(padding: inset, child: child);
    return BlurEffect(
      child: Container(
        decoration: BoxDecoration(
          color: context.colorScheme.surface.toOpacity(0.92),
          border: bar.isOpen
              ? Border(
                  top: BorderSide(
                    color: Colors.grey.toOpacity(0.5),
                    width: 0.5,
                  ),
                )
              : null,
        ),
        padding: inset,
        child: child,
      ),
    );
  }
}

class ReaderProgressSlider extends StatefulWidget {
  const ReaderProgressSlider({
    super.key,
    required this.page,
    required this.maxPage,
    required this.reversed,
    required this.onChanged,
    this.enabled = true,
    this.followPage = false,
    this.livePage,
  });
  final int page;
  final int maxPage;
  final bool reversed;
  final ValueChanged<int> onChanged;
  final bool enabled;
  final bool followPage;
  final ValueListenable<int>? livePage;

  @override
  State<ReaderProgressSlider> createState() => _ReaderProgressSliderState();
}

class _ReaderProgressSliderState extends State<ReaderProgressSlider> {
  final _focus = FocusNode();
  bool _scrubbing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_inputChanged);
    WidgetsBinding.instance.addSemanticsEnabledListener(_inputChanged);
  }

  void _inputChanged() {
    if (widget.followPage) setState(() {});
  }

  void _setScrubbing(bool active) {
    if (_scrubbing != active) setState(() => _scrubbing = active);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeSemanticsEnabledListener(_inputChanged);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.maxPage < 1 ? 1 : widget.maxPage;
    final interactive = widget.enabled && count > 1;
    final onChanged = widget.onChanged;
    // A discrete Material thumb animates for another 75 ms on every page.
    // Only use it while the user is actually controlling the track.
    final steps = !widget.followPage || _scrubbing || _focus.hasFocus;
    final readPage = !steps && WidgetsBinding.instance.semanticsEnabled;
    String describe(int page) =>
        'Page @page'.tlParams({'page': '$page / $count'});
    // Keep shortcut bindings, focus and theme mounted across page changes.
    Widget track(int page) {
      final current = page.clamp(1, count);
      final slider = Slider(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        value: current.toDouble(),
        min: 1,
        max: count.toDouble(),
        divisions: steps && count > 1 ? count - 1 : null,
        focusNode: _focus,
        onChangeStart: widget.followPage ? (_) => _setScrubbing(true) : null,
        onChangeEnd: widget.followPage ? (_) => _setScrubbing(false) : null,
        onChanged: interactive ? (value) => onChanged(value.round()) : null,
        semanticFormatterCallback: (value) => describe(value.round()),
      );
      if (!widget.followPage) return slider;
      // Continuous sliders normally step by a percentage. Expose exactly one
      // page to assistive technology without starting a second animation.
      // Keep the slider mounted across pointer and keyboard focus changes.
      final next = (current + 1).clamp(1, count);
      final previous = (current - 1).clamp(1, count);
      void adjust(int target) {
        if (current != target) onChanged(target);
      }

      return Semantics.fromProperties(
        excludeSemantics: readPage,
        properties: readPage
            ? SemanticsProperties(
                slider: true,
                enabled: interactive,
                focused: interactive ? false : null,
                value: describe(current),
                increasedValue: describe(next),
                decreasedValue: describe(previous),
                onIncrease: interactive ? () => adjust(next) : null,
                onDecrease: interactive ? () => adjust(previous) : null,
                onFocus: interactive ? _focus.requestFocus : null,
                onDidGainAccessibilityFocus:
                    interactive &&
                        Theme.of(context).platform == TargetPlatform.windows
                    ? _focus.requestFocus
                    : null,
              )
            : const SemanticsProperties(),
        child: slider,
      );
    }

    return MergeSemantics(
      child: Semantics(
        label: 'Page'.tl,
        child: Directionality(
          // Reading direction is independent of the interface language.
          textDirection: widget.reversed
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: CallbackShortcuts(
            bindings: interactive
                ? {
                    const SingleActivator(LogicalKeyboardKey.home): () =>
                        onChanged(1),
                    const SingleActivator(LogicalKeyboardKey.end): () =>
                        onChanged(count),
                  }
                : const {},
            child: SizedBox(
              height: 48,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  // There is no bubble label. Otherwise Flutter also animates
                  // an empty overlay follower outside the bar's paint boundary.
                  showValueIndicator: ShowValueIndicator.never,
                  trackHeight: 6,
                  trackShape: const RoundedRectSliderTrackShape(),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 11,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 22,
                  ),
                ),
                child: widget.livePage == null
                    ? track(widget.page)
                    : ValueListenableBuilder<int>(
                        valueListenable: widget.livePage!,
                        builder: (_, page, _) => track(page),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ReaderPageInfo extends StatelessWidget {
  const ReaderPageInfo({
    super.key,
    required this.page,
    required this.maxPage,
    this.chapterTitle,
  });
  final int page, maxPage;
  final String? chapterTitle;
  @override
  Widget build(BuildContext context) {
    final chapter = chapterTitle;
    final pages = '$page/$maxPage';
    final shortTitle = chapter != null && chapter.characters.length > 8
        ? '${chapter.characters.take(8)}...'
        : chapter;
    return Semantics(
      label: chapter == null ? pages : '$chapter : $pages',
      excludeSemantics: true,
      child: Wrap(
        spacing: 4,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (shortTitle != null) ReaderInformationText(text: '$shortTitle :'),
          // A chapter title must never ellipsize the actual page numbers.
          ReaderInformationText(text: pages, maxLines: null),
        ],
      ),
    );
  }
}
