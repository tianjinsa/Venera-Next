import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:venera_next/features/history/history_scope.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/components/mobile_content_surface.dart';
import 'package:venera_next/components/gesture.dart';
import 'package:venera_next/components/mobile_dock_inset.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/history/image_favorites.dart';
import 'package:venera_next/features/history/history_api.dart';
import 'package:venera_next/foundation/app_locale.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

import 'image_favorites_page.dart';

class ImageFavoritesSummary extends StatefulWidget {
  const ImageFavoritesSummary({this.manager, super.key});

  final ImageFavoriteManager? manager;

  @override
  State<ImageFavoritesSummary> createState() => _ImageFavoritesSummaryState();
}

class _ImageFavoritesSummaryState extends State<ImageFavoritesSummary>
    with SingleTickerProviderStateMixin {
  final _chartKey = GlobalKey();
  late final AnimationController _growth;

  late ImageFavoriteManager _manager =
      widget.manager ?? HistoryScope.readImages(context);

  ImageFavoritesComputed? imageFavoritesCompute;

  int displayType = 0;
  int _refreshGeneration = 0;
  int _scrollGeneration = 0;

  void refreshImageFavorites() async {
    final generation = ++_refreshGeneration;
    try {
      final result = await _manager.compute();
      if (!mounted || generation != _refreshGeneration) return;
      final first = imageFavoritesCompute?.isEmpty ?? true;
      setState(() => imageFavoritesCompute = result);
      if (first && !result.isEmpty) _growth.forward(from: 0);
    } catch (e, stackTrace) {
      Log.error("Unhandled Exception", e.toString(), stackTrace);
    }
  }

  @override
  void initState() {
    super.initState();
    _growth = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    refreshImageFavorites();
    _manager.addListener(refreshImageFavorites);
  }

  @override
  void didUpdateWidget(ImageFavoritesSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.manager ?? HistoryScope.readImages(context);
    if (identical(next, _manager)) return;
    _manager.removeListener(refreshImageFavorites);
    _manager = next;
    imageFavoritesCompute = null;
    _scrollGeneration++;
    _manager.addListener(refreshImageFavorites);
    refreshImageFavorites();
  }

  @override
  void dispose() {
    _manager.removeListener(refreshImageFavorites);
    _growth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    bool hasData =
        imageFavoritesCompute != null && !imageFavoritesCompute!.isEmpty;
    return SliverToBoxAdapter(
      child: MobileContentSurface.summary(
        child: ClickInkWell(
          customBorder: MobileContentSurface.inkShapeOf(
            context,
            MobileContentStyle.summary,
          ),
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            context.to(() => ImageFavoritesPage(manager: _manager));
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('Image Favorites'.tl, style: ts.s18),
                          if (hasData)
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                imageFavoritesCompute!.count.toString(),
                                style: ts.s12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_right),
                  ],
                ).paddingVertical(6),
              ).paddingHorizontal(16),
              if (hasData)
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceEvenly,
                    runSpacing: 6,
                    children: [
                      buildTypeButton(0, "Tags".tl),
                      buildTypeButton(1, "Authors".tl),
                      buildTypeButton(2, "Comics".tl),
                    ],
                  ),
                ),
              if (hasData) const SizedBox(height: 8),
              if (hasData)
                Padding(
                  key: _chartKey,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: buildChart(switch (displayType) {
                    0 => imageFavoritesCompute!.tags,
                    1 => imageFavoritesCompute!.authors,
                    2 => imageFavoritesCompute!.comics,
                    _ => [],
                  }),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectChart(int type) {
    final generation = ++_scrollGeneration;
    if (displayType != type) {
      setState(() => displayType = type);
      _growth.forward(from: 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _scrollGeneration) return;
      final chart = _chartKey.currentContext?.findRenderObject();
      final scroll = Scrollable.maybeOf(context)?.position;
      if (chart == null ||
          !chart.attached ||
          scroll == null ||
          !scroll.hasContentDimensions) {
        return;
      }
      final viewport = RenderAbstractViewport.maybeOf(chart);
      if (viewport == null) return;
      // This card can be followed by other home modules. Only reveal its
      // bottom edge, leaving room for the floating navigation bar.
      final dock = MobileDockInset.of(context);
      final clearance = dock > 0 ? dock : MediaQuery.paddingOf(context).bottom;
      final bottom =
          viewport.getOffsetToReveal(chart, 1).offset + clearance + 8;
      final target = math.min(bottom, scroll.maxScrollExtent);
      if (target <= scroll.pixels) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(target);
      } else {
        scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.ease,
        );
      }
    });
  }

  Widget buildTypeButton(int type, String text) {
    final radius = BorderRadius.circular(24);
    return Semantics(
      selected: displayType == type,
      button: true,
      child: ClickInkWell(
        borderRadius: radius,
        onTap: () => _selectChart(type),
        child: AnimatedContainer(
          constraints: const BoxConstraints(minWidth: 96),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          decoration: BoxDecoration(
            color: displayType == type
                ? context.colorScheme.primaryContainer
                : null,
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: 0.6,
            ),
            borderRadius: radius,
          ),
          duration: const Duration(milliseconds: 200),
          child: Text(text, textAlign: TextAlign.center, style: ts.s16),
        ),
      ),
    );
  }

  void _openResults(String keyword) {
    context.to(
      () => ImageFavoritesPage(manager: _manager, initialKeyword: keyword),
    );
  }

  Widget buildChart(List<TextWithCount> data) {
    if (data.isEmpty) return const SizedBox();
    final maxCount = data.fold(
      1,
      (highest, row) => math.max(highest, row.count),
    );
    final wide = context.width > 600;
    final scaler = MediaQuery.textScalerOf(context);
    final labelWidth = (wide ? 120.0 : 80.0) * scaler.scale(14) / 14;
    final countWidth = math.max(
      wide ? 60.0 : 30.0,
      scaler.scale(12) * maxCount.toString().length,
    );
    final lineHeight = math.max(28.0, scaler.scale(14) * 1.5 + 4);
    final gradient = LinearGradient(
      colors: context.isDarkMode
          ? [Colors.blue.shade800, Colors.blue.shade500]
          : [Colors.blue.shade300, Colors.blue.shade600],
    );
    final translate = displayType != 2;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < labelWidth + countWidth + 64;
        final height = lineHeight + (stacked ? 22 : 0);
        // Keep the original six-row footprint at normal scale. At larger
        // type sizes reveal whole rows instead of clipping the next label.
        final rows = (168 / height).round().clamp(1, data.length);
        return SizedBox(
          height: height * rows,
          child: ListView.builder(
            key: ValueKey(displayType),
            primary: false,
            padding: EdgeInsets.zero,
            itemExtent: height,
            itemCount: data.length,
            itemBuilder: (context, index) {
              final item = data[index];
              var text = item.text;
              if (translate) {
                if (appLocale.countryCode == 'CN') {
                  text = text.translateTagsToCN;
                }
                if (text.contains(':')) text = text.split(':').last;
              }
              final label = ClickInkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => _openResults(item.text),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ).paddingHorizontal(4),
                ),
              );
              final bar = CustomPaint(
                size: const Size.fromHeight(18),
                painter: _ChartBar(_growth, item.count / maxCount, gradient),
              );
              final count = Text(
                item.count.toString(),
                maxLines: 1,
                style: ts.s12,
              );
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(child: label),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FittedBox(
                              alignment: AlignmentDirectional.centerEnd,
                              fit: BoxFit.scaleDown,
                              child: count,
                            ),
                          ),
                        ],
                      ),
                    ),
                    bar,
                    const SizedBox(height: 4),
                  ],
                );
              }
              return Row(
                children: [
                  SizedBox(
                    width: labelWidth,
                    height: double.infinity,
                    child: label,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: bar),
                  const SizedBox(width: 8),
                  SizedBox(width: countWidth, child: count),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _ChartBar extends CustomPainter {
  _ChartBar(this.motion, this.fraction, this.gradient) : super(repaint: motion);
  final Animation<double> motion;
  final double fraction;
  final LinearGradient gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * fraction * motion.value;
    if (width <= 0) return;
    final bounds = Rect.fromLTWH(0, 0, width, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(2)),
      Paint()..shader = gradient.createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(_ChartBar oldDelegate) =>
      motion != oldDelegate.motion ||
      fraction != oldDelegate.fraction ||
      gradient != oldDelegate.gradient;
}
