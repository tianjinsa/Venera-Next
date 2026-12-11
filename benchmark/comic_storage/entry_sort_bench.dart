import 'dart:io';
import 'dart:math';

import 'package:venera_next/features/comic_storage/comic_storage.dart';

Future<void> main() async {
  final names = [
    for (var i = 0; i < 2000; i++) '第${i ~/ 100}卷-page${i % 100}.JPEG',
    'Cover.PNG',
    'cover.webp',
    '.hidden.jpg',
    'metadata.json',
  ]..shuffle(Random(412));
  final root = await Directory.systemTemp.createTemp('venera-sort-');
  try {
    for (final name in names) {
      File('${root.path}/$name').createSync();
    }
    final sort = <int>[], inspect = <int>[];
    var reads = 0;
    for (var i = 0; i < 9; i++) {
      reads = 0;
      final clock = Stopwatch()..start();
      final pages = sortedComicImageEntries(
        names,
        nameOf: (name) {
          reads++;
          return name;
        },
        includeCover: false,
      );
      final sortUs = clock.elapsedMicroseconds;
      clock.reset();
      final layout = await ComicFileSystemLayout.inspectAsync(root);
      final inspectUs = clock.elapsedMicroseconds;
      final files = layout.rootPages.map(
        (entry) => entry.uri.pathSegments.last,
      );
      if (pages.length != 2000 ||
          pages.first != '第0卷-page0.JPEG' ||
          files.join('|') != pages.join('|') ||
          layout.cover?.uri.pathSegments.last != 'Cover.PNG') {
        throw StateError('Unexpected pages or cover');
      }
      if (i >= 2) {
        sort.add(sortUs);
        inspect.add(inspectUs);
      }
    }
    sort.sort();
    inspect.sort();
    print(
      'entries=${names.length} nameOf=$reads sort_us=${sort[3]} inspect_us=${inspect[3]}',
    );
  } finally {
    await root.delete(recursive: true);
  }
}
