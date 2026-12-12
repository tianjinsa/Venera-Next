import 'package:venera_next/features/history/history_scope.dart';
import 'package:venera_next/features/history/history_paging.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/components/appbar.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/translations.dart';

class ReadingStatsPage extends StatefulWidget {
  const ReadingStatsPage({super.key, this.manager});

  final HistoryManager? manager;

  @override
  State<ReadingStatsPage> createState() => _ReadingStatsPageState();
}

class _ReadingStatsPageState extends State<ReadingStatsPage> {
  late final HistoryManager _manager =
      widget.manager ?? HistoryScope.read(context);

  @override
  void initState() {
    super.initState();
    _manager.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    _manager.removeListener(_refresh);
    super.dispose();
  }

  ReadingStats? _stats;
  bool _loading = false;
  bool _dirty = false;
  bool _failed = false;

  Future<void> _refresh() async {
    if (_loading) {
      _dirty = true;
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    // Collapse notifications during a read into one fresh snapshot. Never
    // publish the intermediate result or launch concurrent full rankings.
    do {
      _dirty = false;
      try {
        final result = await _manager.getReadingStats();
        if (!mounted) return;
        if (!_dirty) _stats = result;
      } catch (_) {
        if (!mounted) return;
        if (!_dirty) _failed = true;
      }
    } while (_dirty);
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    return Scaffold(
      body: SmoothCustomScrollView(
        slivers: [
          SliverAppbar(title: Text('Reading statistics'.tl)),
          if (_loading)
            const PinnedHeaderSliver(child: LinearProgressIndicator()),
          if (_failed)
            SliverToBoxAdapter(
              child: Column(
                children: [
                  Text('Failed to load history'.tl),
                  TextButton(onPressed: _refresh, child: Text('Retry'.tl)),
                ],
              ),
            ),
          if (stats != null) ..._ranking(stats),
        ],
      ),
    );
  }

  List<Widget> _ranking(ReadingStats stats) {
    final histories = stats.comics;
    return [
      SliverToBoxAdapter(
        child: ReadingStatsSummary(
          totalDuration: Duration(milliseconds: stats.totalMs),
          comicCount: histories.length,
          mostReadTitle: histories.firstOrNull?.title,
        ),
      ),
      SliverToBoxAdapter(
        child: ListTile(title: Text('Reading time by comic'.tl)),
      ),
      if (histories.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: Text('No reading time recorded'.tl)),
        )
      else
        SliverList.builder(
          itemCount: histories.length,
          itemBuilder: (context, index) {
            final history = histories[index];
            final duration = formatReadingDuration(
              Duration(milliseconds: history.readDurationMs),
            );
            return LayoutBuilder(
              builder: (context, constraints) {
                final compact =
                    constraints.maxWidth < 520 ||
                    MediaQuery.textScalerOf(context).scale(14) > 20;
                return ListTile(
                  leading: SizedBox(
                    width: 32,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${index + 1}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  title: Text(
                    history.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: compact
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (history.subtitle.isNotEmpty)
                              Text(
                                history.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            Text(duration),
                          ],
                        )
                      : history.subtitle.isEmpty
                      ? null
                      : Text(
                          history.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: compact
                      ? null
                      : Text(
                          duration,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                );
              },
            );
          },
        ),
      const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
    ];
  }
}

class ReadingStatsSummary extends StatelessWidget {
  const ReadingStatsSummary({
    super.key,
    required this.totalDuration,
    required this.comicCount,
    required this.mostReadTitle,
  });

  final Duration totalDuration;
  final int comicCount;
  final String? mostReadTitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: context.colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            formatReadingDuration(totalDuration),
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Total reading time'.tl,
            style: TextStyle(color: context.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 560;
              final trackedComics = _SummaryMetric(
                label: 'Comics tracked'.tl,
                value: comicCount.toString(),
                compact: compact,
              );
              final mostRead = _SummaryMetric(
                label: 'Most-read comic'.tl,
                value: mostReadTitle ?? 'No reading time recorded'.tl,
                compact: compact,
              );
              if (compact) {
                return Column(
                  children: [
                    trackedComics,
                    Divider(
                      height: 1,
                      color: context.colorScheme.outlineVariant,
                    ),
                    mostRead,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: trackedComics),
                  const SizedBox(width: 32),
                  Expanded(child: mostRead),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.compact,
  });

  final String label;
  final String value;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(color: context.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: context.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

String formatReadingDuration(Duration duration) {
  final minutes = duration.inMinutes;
  if (duration <= Duration.zero) return '0 min'.tl;
  if (minutes == 0) return 'Less than a minute'.tl;

  final hours = duration.inHours;
  if (hours == 0) {
    return '@minutes min'.tlParams({'minutes': minutes});
  }
  return '@hours h @minutes min'.tlParams({
    'hours': hours,
    'minutes': minutes.remainder(60),
  });
}
