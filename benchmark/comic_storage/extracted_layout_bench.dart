import 'dart:async';
import 'dart:io';

import 'package:venera_next/features/comic_storage/comic_storage.dart';

Future<void> main() async {
  final root = Directory.systemTemp.createTempSync('cbz-measure-');
  try {
    final wrapped = Directory('${root.path}/book')..createSync();
    for (var i = 0; i < 20; i++) {
      final chapter = Directory('${wrapped.path}/chapter-$i')..createSync();
      for (var j = 199; j >= 0; j--) {
        File('${chapter.path}/第${j}页.jpg').createSync();
      }
    }
    for (final worker in [false, true]) {
      final gaps = <int>[], totals = <int>[];
      for (var i = 0; i < 11; i++) {
        final clock = Stopwatch()..start();
        var last = 0, maxGap = 0;
        void tick() {
          final now = clock.elapsedMicroseconds;
          if (now - last > maxGap) maxGap = now - last;
          last = now;
        }

        final timer = Timer.periodic(
          const Duration(milliseconds: 1),
          (_) => tick(),
        );
        final path = root.path;
        late ComicFileSystemLayout layout;
        try {
          layout = worker
              ? await ComicFileSystemLayout.inspectExtractedArchive(path)
              : ComicFileSystemLayout.inspect(
                  root,
                  unwrapSingleDirectory: true,
                );
          tick();
        } finally {
          timer.cancel();
        }
        if (layout.chapters.length != 20 ||
            layout.chapters.any(
              (c) =>
                  c.pages.length != 200 ||
                  !c.pages.first.path.endsWith('/第0页.jpg') ||
                  !c.pages.last.path.endsWith('/第199页.jpg'),
            )) {
          throw StateError('Layout changed');
        }
        if (i >= 2) {
          gaps.add(maxGap);
          totals.add(last);
        }
      }
      gaps.sort();
      totals.sort();
      print('worker=$worker max_gap_us=${gaps[4]} total_us=${totals[4]}');
    }
  } finally {
    await root.delete(recursive: true);
  }
}
