import 'dart:io';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/features/history/image_favorites_models.dart';
import 'package:venera_next/features/history/image_favorites_repository.dart';
import 'package:venera_next/features/history/image_favorites_statistics.dart';

/// AOT benchmark. The same source can run against the earlier repository.
/// Run the measurement in a fresh process so fixture creation stays out of RSS.
Future<void> main(List<String> arguments) async {
  if (arguments.isNotEmpty) {
    await _measure(arguments.single);
    return;
  }
  final directory = Directory.systemTemp.createTempSync('venera-stats-');
  try {
    final path = '${directory.path}/history.db';
    final database = sqlite3.open(path);
    try {
      database.execute('PRAGMA journal_mode=WAL');
      final repository = ImageFavoritesRepository(database)..initialize();
      repository.saveAll(Iterable.generate(1200, _comic));
    } finally {
      database.dispose();
    }
    final result = await Process.run(Platform.resolvedExecutable, [
      if (Platform.script.path.endsWith('.dart')) Platform.script.toFilePath(),
      path,
    ]);
    stdout.write(result.stdout);
    stderr.write(result.stderr);
    exitCode = result.exitCode;
  } finally {
    directory.deleteSync(recursive: true);
  }
}

ImageFavoritesComic _comic(int index) {
  final id = 'book-$index';
  final random = Random(index + 8000);
  final chapters = <ImageFavoritesEp>[];
  for (var ep = 1; ep <= 6; ep++) {
    final count = 1 + random.nextInt(24);
    final images = [
      for (var page = 1; page <= count; page++)
        ImageFavorite(
          page,
          'https://example.invalid/$id/$ep/$page/image_large.webp',
          page == 1 ? true : null,
          'ep-$ep',
          id,
          ep,
          'source',
          'Ep $ep',
        ),
    ];
    chapters.add(
      ImageFavoritesEp('ep-$ep', ep, images, 'Ep $ep', 24 + random.nextInt(20)),
    );
  }
  return ImageFavoritesComic(
    id,
    chapters,
    'Title $index',
    'source',
    ['site:tag${index % 17}', 'category:cats'],
    ['cats'],
    DateTime.utc(2026, 1, index + 1),
    'Author ${index % 31}',
    {'key': index},
    'vol',
    200,
  );
}

Future<void> _measure(String path) async {
  final times = <int>[];
  int? checksum;
  for (var run = -2; run < 7; run++) {
    final stopwatch = Stopwatch()..start();
    final summary = await readImageFavoritesStatistics(path);
    stopwatch.stop();
    final current = [
      summary.count,
      for (final entry in [
        ...summary.tags,
        ...summary.authors,
        ...summary.comics,
      ])
        '${entry.text}|${entry.count}',
    ].join().hashCode;
    checksum ??= current;
    if (current != checksum || summary.count != 89953) {
      throw StateError('Unexpected ranking or image count');
    }
    if (run >= 0) times.add(stopwatch.elapsedMicroseconds);
  }
  times.sort();
  stdout.writeln(
    'median=${times[times.length ~/ 2] / 1000} ms '
    'maxRSS=${ProcessInfo.maxRss} bytes check=$checksum us=$times',
  );
}
