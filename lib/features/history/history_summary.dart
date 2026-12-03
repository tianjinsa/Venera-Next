import 'package:venera_next/features/history/history_api.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/components/mobile_content_surface.dart';
import 'package:venera_next/components/gesture.dart';
import 'package:venera_next/components/summary_header.dart';
import 'package:venera_next/features/comic_details/comic_details.dart';
import 'package:venera_next/features/comic_widgets/comic_widgets.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';
import 'package:venera_next/routing/local_reading.dart';

import 'history_manager.dart';
import 'history_page.dart';

class HistorySummary extends StatefulWidget {
  const HistorySummary({
    super.key,
    required this.manager,
    required this.favoriteChanges,
  });

  final HistoryManager? manager;
  final Listenable? favoriteChanges;

  @override
  State<HistorySummary> createState() => _HistorySummaryState();
}

class _HistorySummaryState extends State<HistorySummary> {
  List<History> _history = const [];
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  void _bind() {
    widget.manager?.addListener(_historyChanged);
    widget.favoriteChanges?.addListener(_favoritesChanged);
    _refresh();
  }

  void _unbind(HistorySummary owner) {
    owner.manager?.removeListener(_historyChanged);
    owner.favoriteChanges?.removeListener(_favoritesChanged);
  }

  // Preserve notification-driven queries; theme/layout builds reuse the data.
  void _refresh() {
    final owner = widget.manager;
    if (owner == null || !owner.isInitialized) {
      _history = const [];
      _count = 0;
      return;
    }
    final recent = owner.getRecent();
    final count = owner.count();
    _history = recent;
    _count = count;
  }

  void _historyChanged() {
    if (mounted) setState(_refresh);
  }

  void _favoritesChanged() {
    // The tiles still read their latest favorite/update status on rebuild.
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant HistorySummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.manager, widget.manager) &&
        identical(oldWidget.favoriteChanges, widget.favoriteChanges)) {
      return;
    }
    _unbind(oldWidget);
    _bind();
  }

  @override
  void dispose() {
    _unbind(widget);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.manager?.isInitialized == true;
    return _buildSummary(
      context,
      ready ? _history : const [],
      ready ? _count : 0,
    );
  }

  Widget _buildSummary(BuildContext context, List<History> history, int count) {
    return SliverToBoxAdapter(
      child: MobileContentSurface.summary(
        child: ClickInkWell(
          customBorder: MobileContentSurface.inkShapeOf(
            context,
            MobileContentStyle.summary,
          ),
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            context.to(() => HistoryPage(manager: widget.manager));
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SummaryHeader(title: 'History'.tl, count: count),
              if (history.isNotEmpty)
                SizedBox(
                  height: 136,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: history.length,
                    itemBuilder: (context, index) {
                      final comic = history[index];
                      final imported = comic.type == ComicType.local;
                      final heroID = imported ? null : comic.id.hashCode;
                      return SimpleComicTile(
                        comic: comic,
                        heroID: heroID,
                        gaplessPlayback: true,
                        onTap: () {
                          if (imported && tryOpenImportedComic(comic.id)) {
                            return;
                          }
                          context.to(
                            () => ComicPage(
                              id: comic.id,
                              sourceKey: comic.type.sourceKey,
                              cover: comic.cover,
                              title: comic.title,
                              heroID: heroID,
                            ),
                          );
                        },
                      ).paddingHorizontal(8).paddingVertical(2);
                    },
                  ),
                ).paddingHorizontal(8).paddingBottom(16),
            ],
          ),
        ),
      ),
    );
  }
}
