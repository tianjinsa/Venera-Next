import 'dart:async';

import 'reader_session_scope.dart';
import 'reader_entry_loader.dart';
import 'preparation_frame.dart';
import 'top_bar.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/network/request_scope.dart';
import 'package:flutter/material.dart';
import 'package:venera_next/components/loading.dart';
import 'package:venera_next/features/comic_source/comic_source_api.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/features/local_comics/local.dart';
import 'package:venera_next/features/reader/reader_page.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/foundation/navigation_admission.dart';

class ReaderWithLoading extends StatefulWidget {
  const ReaderWithLoading({
    super.key,
    required this.id,
    required this.sourceKey,
    this.initialEp,
    this.initialPage,
  });

  final String id;

  final String sourceKey;

  final int? initialEp;

  final int? initialPage;

  @override
  State<ReaderWithLoading> createState() => _ReaderWithLoadingState();
}

class _ReaderWithLoadingState
    extends LoadingState<ReaderWithLoading, ReaderProps> {
  RequestScope? _entryScope;

  final _entryLoader = ReaderEntryLoader(
    resolveComicLoader: (key) {
      final source = ComicSource.find(key);
      // Keep an installed source with a missing capability distinct from a
      // missing source; its original failure must not trigger local fallback.
      return source == null ? null : (id) => source.loadComicInfo!(id);
    },
    findHistory: (id, type) => HistoryManager().find(id, type),
    findLocalComic: (id, type) => LocalManager().find(id, type),
  );

  @override
  void didUpdateWidget(ReaderWithLoading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.sourceKey != widget.sourceKey) {
      retry();
    }
  }

  @override
  Widget buildFrame(BuildContext context, Widget child) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      // Retire metadata immediately, before the outgoing route's animation
      // finishes, so a late response cannot create a reader on that route.
      if (didPop) _entryScope?.cancel();
    },
    child: Material(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox.expand(child: child),
    ),
  );

  void _requestBack() {
    if (!NavigationAdmission.allows(context) ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    unawaited(Navigator.of(context).maybePop());
  }

  // Deep links may need metadata before a Reader can be created. Use the
  // same in-reader controls without pushing an intermediate route.
  Widget _entryStatus([Widget? error]) => Stack(
    fit: StackFit.expand,
    children: [
      ReaderLoadStatus(onBack: _requestBack, child: error),
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: 56 + MediaQuery.paddingOf(context).top,
        child: ReaderTopBar(
          backKey: const ValueKey('reader-preparation-back'),
          title: '',
          usePrism: MobileUi.enabledOf(context),
          actions: const [],
          onBack: _requestBack,
        ),
      ),
    ],
  );

  @override
  Widget buildLoading() => _entryStatus();

  @override
  Widget buildError() => _entryStatus(
    NetworkError(message: error!, retry: retry, withAppbar: false),
  );

  @override
  Widget buildContent(BuildContext context, ReaderProps data) {
    return Reader(
      onClosed: ReaderSessionScope.onClosedOf(context),
      type: data.type,
      cid: data.cid,
      name: data.name,
      chapters: data.chapters,
      history: data.history,
      initialChapter: widget.initialEp ?? data.history.ep,
      initialPage: widget.initialPage ?? data.history.page,
      initialChapterGroup: data.history.group,
      author: data.author,
      tags: data.tags,
    );
  }

  @override
  Future<Res<ReaderProps>> loadData(RequestScope scope) async {
    _entryScope = scope;
    try {
      return await _entryLoader.load(
        id: widget.id,
        sourceKey: widget.sourceKey,
        scope: scope,
      );
    } finally {
      if (identical(_entryScope, scope)) _entryScope = null;
    }
  }
}
