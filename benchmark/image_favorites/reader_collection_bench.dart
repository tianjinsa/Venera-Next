import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/history/history_manager.dart';
import 'package:venera_next/features/history/image_favorite_actions.dart';
import 'package:venera_next/features/history/image_favorites.dart';
import 'package:venera_next/features/history/image_favorites_models.dart';
import 'package:venera_next/features/history/image_favorites_repository.dart';
import 'package:venera_next/features/reader/image_favorite_controller.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/image_work.dart';

const _id = 'benchmark-comic';
const _source = 'benchmark-source';
const _edition = 'benchmark-chapter';
const _chapter = 'Chapter';
const _samples = 15;

String _imageKey(int page) => 'https://image-benchmark.invalid/$page.webp';

ImageFavoritesComic _comic(int pages) => ImageFavoritesComic(
  _id,
  [
    ImageFavoritesEp(
      _edition,
      1,
      [
        for (var page = 1; page <= pages; page++)
          ImageFavorite(
            page,
            _imageKey(page),
            page == 1 ? true : null,
            _edition,
            _id,
            1,
            _source,
            _chapter,
          ),
      ],
      _chapter,
      pages + 1,
    ),
  ],
  'Benchmark comic',
  _source,
  ['comedy', 'short'],
  ['喜剧', '短篇'],
  DateTime.utc(2026, 10, 1),
  'Author',
  {'fixture': true},
  'Volume',
  pages + 1,
);

ImageFavoriteInput _selection(int pages) => ImageFavoriteInput(
  id: _id,
  sourceKey: _source,
  eid: _edition,
  ep: 1,
  epName: _chapter,
  title: 'Benchmark comic',
  subtitle: 'Volume',
  author: 'Author',
  tags: const ['comedy', 'short'],
  translatedTags: const ['喜剧', '短篇'],
  maxPage: pages + 1,
  page: pages + 1,
  imageKey: _imageKey(pages + 1),
  coverKey: _imageKey(1),
);

class _Sample {
  final sinceTap = Stopwatch();
  ImageFavoriteResult? result;
  int responseUs = 0;
  int synchronousUs = 0;
  int reads = 0;
  int readUs = 0;
  int writes = 0;
  int writeUs = 0;
}

/// Time the real SQLite calls and the synchronous prefix of the admitted
/// mutation. The callback still uses the production queue and connection.
class _MeasuredHistory extends HistoryManager {
  _MeasuredHistory() : super.create(operations: AppDataOperations());

  _Sample? sample;

  @override
  Future<T> accessImageFavorites<T>(
    FutureOr<T> Function(ImageFavoritesRepository repository, String path)
    action,
  ) {
    final measuring = sample;
    if (measuring == null) return super.accessImageFavorites(action);
    return super.accessImageFavorites((repository, path) {
      final timer = Stopwatch()..start();
      try {
        return action(_MeasuredRepository(repository, measuring), path);
      } finally {
        measuring.synchronousUs += timer.elapsedMicroseconds;
      }
    });
  }
}

class _MeasuredRepository extends ImageFavoritesRepository {
  _MeasuredRepository(ImageFavoritesRepository repository, this.sample)
    : super(repository.db);

  final _Sample sample;

  @override
  ImageFavoritesComic? find(String id, String sourceKey) {
    sample.reads++;
    final timer = Stopwatch()..start();
    try {
      return super.find(id, sourceKey);
    } finally {
      sample.readUs += timer.elapsedMicroseconds;
    }
  }

  @override
  void save(ImageFavoritesComic favorite) {
    sample.writes++;
    final timer = Stopwatch()..start();
    try {
      super.save(favorite);
    } finally {
      sample.writeUs += timer.elapsedMicroseconds;
    }
  }
}

String _medianMs(Iterable<int> values) {
  final sorted = values.toList()..sort();
  return (sorted[sorted.length ~/ 2] / 1000).toStringAsFixed(3);
}

void main() {
  for (final pages in [100, 1000, 5000]) {
    test('reader image collection with $pages existing pages', () async {
      final root = Directory.systemTemp.createTempSync('image-favorite-bench-');
      App.dataPath = root.path;
      App.cachePath = root.path;
      final history = _MeasuredHistory();
      final manager = ImageFavoriteManager.create(history: history);
      final work = ImageWork();
      await history.init();

      late final ReaderImageFavoriteController controller;
      Completer<void>? ready;
      (Object, StackTrace)? failure;
      controller = ReaderImageFavoriteController(
        work: work,
        onChanged: () {
          if (controller.status == ReaderImageFavoriteStatus.uncollected &&
              ready?.isCompleted == false) {
            ready!.complete();
          }
        },
        onResult: (result) {
          final sample = history.sample!;
          sample.responseUs = sample.sinceTap.elapsedMicroseconds;
          sample.result = result;
          history.sample = null;
        },
        onUnsupported: () => fail('single-image collection must be supported'),
        onError: (error, stack) => failure = (error, stack),
        cancelSelection: () {},
      );
      manager.addListener(controller.invalidate);
      addTearDown(() async {
        manager.removeListener(controller.invalidate);
        await controller.dispose();
        await work.dispose();
        await history.waitForAsyncWrites();
        manager.dispose();
        history.close();
        history.dispose();
        await root.delete(recursive: true);
      });

      final comic = _comic(pages);
      final input = _selection(pages);
      final access = manager.capture();
      final request = ReaderImageFavoriteRequest(
        supported: true,
        isCurrent: () => access.isCurrent,
        toggle: (_, check) => access.toggle(input, checkActive: check),
      );
      final samples = <_Sample>[];
      for (var i = -3; i < _samples; i++) {
        await history.accessImageFavorites(
          (repository, _) => repository.save(comic),
        );
        ready = Completer<void>();
        controller.bind(
          ReaderImageFavoriteQuery(
            key: i,
            read: () => access.isCollected(_id, _source, _edition, input.page),
            isCurrent: () => access.isCurrent,
          ),
        );
        await ready.future.timeout(const Duration(seconds: 5));
        final sample = _Sample();
        history.sample = sample;
        sample.sinceTap.start();
        await controller.collect(request, () async => 0);
        history.sample = null;
        if (failure case (final error, final stack)) {
          Error.throwWithStackTrace(error, stack);
        }
        expect(sample.result, ImageFavoriteResult.collected);
        expect(
          await access.isCollected(_id, _source, _edition, input.page),
          isTrue,
        );
        if (i >= 0) samples.add(sample);
      }
      print(
        'image favorite pages=$pages '
        'find_calls=${samples.map((s) => s.reads).toSet().join("/")} '
        'save_calls=${samples.map((s) => s.writes).toSet().join("/")} '
        'read_p50_ms=${_medianMs(samples.map((s) => s.readUs))} '
        'save_p50_ms=${_medianMs(samples.map((s) => s.writeUs))} '
        'sync_p50_ms=${_medianMs(samples.map((s) => s.synchronousUs))} '
        'feedback_p50_ms=${_medianMs(samples.map((s) => s.responseUs))}',
      );
    });
  }
}
