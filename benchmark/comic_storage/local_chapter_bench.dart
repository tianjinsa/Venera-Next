import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:venera_next/features/local_comics/local_comics.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/comic_type.dart';

// flutter test --no-pub --concurrency=1 -r expanded benchmark/comic_storage/local_chapter_bench.dart
void main() {
  test('list local chapter pages in reading order', () async {
    final root = Directory.systemTemp.createTempSync('venera-local-chapter-');
    App.dataPath = root.path;
    App.cachePath = root.path;
    final manager = LocalManager(initializeSources: () async {});
    try {
      await manager.init();
      for (final count in [20, 100, 500, 2000]) {
        await _measure(manager, 'numbered', [
          for (var i = 0; i < count; i++) '$i.jpg',
        ]);
        await _measure(manager, 'mixed', [
          for (var i = 0; i < count; i++) '第${i ~/ 100}卷-page${i % 100}.JPEG',
        ]);
      }
    } finally {
      manager.dispose();
      root.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}

Future<void> _measure(
  LocalManager manager,
  String kind,
  List<String> pages,
) async {
  final id = '$kind-${pages.length}';
  final folder = Directory(p.join(manager.path, id))..createSync();
  final names = [
    ...pages,
    'Cover.PNG',
    'cover.webp',
    '.hidden.jpg',
    'metadata.json',
  ]..shuffle(Random(412));
  for (final name in names) {
    File(p.join(folder.path, name)).createSync();
  }
  Directory(p.join(folder.path, 'sub.jpg')).createSync();
  await manager.add(
    LocalComic(
      id: id,
      title: id,
      subtitle: '',
      tags: const [],
      directory: id,
      chapters: null,
      cover: 'Cover.PNG',
      comicType: ComicType.local,
      downloadedChapters: const [],
      createdAt: DateTime(2026),
    ),
  );
  final expected = [
    for (final page in pages) 'file://${p.join(folder.path, page)}',
  ];
  final times = <int>[];
  final gaps = <int>[];
  for (var run = 0; run < 13; run++) {
    final clock = Stopwatch();
    var last = 0, gap = 0;
    void tick() {
      final now = clock.elapsedMicroseconds;
      gap = max(gap, now - last);
      last = now;
    }

    // Include the terminal interval. This is an event-loop proxy, not frame timing.
    final timer = Timer.periodic(
      const Duration(milliseconds: 1),
      (_) => tick(),
    );
    clock.start();
    late final List<String> actual;
    try {
      actual = await manager.getImages(id, ComicType.local, 1);
    } finally {
      clock.stop();
      timer.cancel();
      tick();
    }
    expect(actual, expected);
    if (run >= 2) {
      times.add(clock.elapsedMicroseconds);
      gaps.add(gap);
    }
  }
  times.sort();
  gaps.sort();
  print(
    '$id median_us=${times[5]} median_max_gap_us=${gaps[5]} '
    'times_us=$times gaps_us=$gaps',
  );
}
