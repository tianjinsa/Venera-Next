// flutter test --no-pub -r expanded benchmark/network/download_bench.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/comic_source/comic_source_manager.dart';
import 'package:venera_next/features/local_comics/download_task.dart';
import 'package:venera_next/features/local_comics/download_task_storage.dart';
import 'package:venera_next/features/local_comics/download_task_store.dart';
import 'package:venera_next/features/local_comics/images_download_task.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/network/file_downloader.dart';
import 'package:venera_next/network/image_download_progress.dart';

import '../../test/support/comic_source_fixture.dart';

const _pages = 300;
const _key = 'download_benchmark';
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6uwAAAABJRU5ErkJggg==',
);

// Use the production snapshot writer, without database registration or a
// network dependency. The final record stays on disk for cursor verification.
class _Queue extends Fake implements DownloadTaskStorage {
  _Queue(this.snapshot);

  final File snapshot;
  final store = DownloadTaskStore(onError: (error, stack) => fail('$error'));
  late ImagesDownloadTask task;
  int writes = 0;
  int bytes = 0;
  final completed = Completer<DownloadTask>();

  @override
  Future<void> saveCurrentDownloadingTasks() async {
    await store.save(snapshot.path, [task.toJson()]);
    writes++;
    bytes += snapshot.lengthSync();
  }

  @override
  void completeTask(DownloadTask task) {
    completed.complete(task);
  }
}

Future<void> _chapter(int round, bool stallFirst) async {
  final root = Directory.systemTemp.createTempSync('download-chapter-');
  final queue = _Queue(File('${root.path}/queue.json'));
  final release = Completer<void>();
  var started = 0;
  final task = queue.task = ImagesDownloadTask.fromJson(
    queue,
    {
      'type': 'ImagesDownloadTask',
      'source': _key,
      'comicId': 'run',
      'comic': {
        'sourceKey': _key,
        'comicId': 'run',
        'title': 'Benchmark',
        'cover': 'cover.png',
        'tags': <String, List<String>>{},
      },
      'path': root.path,
      'cover': 'file://cover.png',
      'images': {
        '': List.generate(
          _pages,
          (i) =>
              'https://example.invalid/book/0000/$i.png?filename=download-sample-long-name-abcdefg-0123456789-abcdefg-0123456789',
        ),
      },
      'downloadedCount': 0,
      'totalCount': _pages,
      'index': 0,
      'chapter': 0,
    },
    loadImage: (image, _, _, _) async* {
      started++;
      if (started == _pages) release.complete();
      if (stallFirst && started == 1) await release.future;
      yield ImageDownloadProgress(
        currentBytes: _png.length,
        totalBytes: _png.length,
        imageBytes: _png,
      );
    },
  )!;
  try {
    task.addListener(() {
      if (task.isError && !queue.completed.isCompleted) {
        queue.completed.completeError(StateError(task.message));
      }
    });
    final timer = Stopwatch()..start();
    task.resume();
    final completed = await queue.completed.future;
    timer.stop();
    expect(completed, same(task));
    expect(started, _pages);
    expect(
      jsonDecode(queue.snapshot.readAsStringSync()).single['index'],
      _pages,
    );
    for (var i = 0; i < _pages; i++) {
      expect(
        listEquals(File('${root.path}/$i.png').readAsBytesSync(), _png),
        isTrue,
      );
    }
    print(
      'chapter round=$round stalled=$stallFirst us=${timer.elapsedMicroseconds} '
      'writes=${queue.writes} bytes=${queue.bytes}',
    );
  } finally {
    task.dispose();
    await task.pendingCleanup;
    await queue.store.pendingWrites;
    root.deleteSync(recursive: true);
  }
}

void main() {
  test('five image slots with real file writes and queue snapshots', () async {
    final threads = appdata.settings['downloadThreads'];
    appdata.settings['downloadThreads'] = 5;
    ComicSourceManager().add(ComicSourceFixture(key: _key));
    addTearDown(() {
      ComicSourceManager().remove(_key);
      appdata.settings['downloadThreads'] = threads;
    });
    for (var round = -1; round < 5; round++) {
      await _chapter(round, round.isOdd);
      await _chapter(round, round.isEven);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('four concurrent HTTP ranges with a final short tail', () async {
    final proxy = appdata.settings['proxy'];
    appdata.settings['proxy'] = 'direct';
    final data = Uint8List(8 * 1024 * 1024 + 317);
    for (var i = 0; i < data.length; i++) {
      data[i] = i % 251;
    }
    final root = Directory.systemTemp.createTempSync('download-range-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      root.deleteSync(recursive: true);
      appdata.settings['proxy'] = proxy;
    });
    server.listen((request) async {
      final response = request.response;
      if (request.method == 'HEAD') {
        response.contentLength = data.length;
      } else {
        final range = request.headers.value(HttpHeaders.rangeHeader)!;
        final pair = range.substring('bytes='.length).split('-');
        final start = int.parse(pair.first);
        final end = int.parse(pair.last);
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${data.length}',
        );
        response.contentLength = end + 1 - start;
        response.add(Uint8List.sublistView(data, start, end + 1));
      }
      await response.close();
    });
    for (var round = -1; round < 5; round++) {
      final file = File('${root.path}/book.zip');
      final downloader = FileDownloader(
        'http://127.0.0.1:${server.port}/book.zip',
        file.path,
        chunkSize: 2 * 1024 * 1024,
      );
      final timer = Stopwatch()..start();
      final last = await downloader.start().last;
      timer.stop();
      expect(last.isFinished, isTrue);
      expect(listEquals(await file.readAsBytes(), data), isTrue);
      print('archive round=$round us=${timer.elapsedMicroseconds}');
      await file.delete();
    }
  });
}
