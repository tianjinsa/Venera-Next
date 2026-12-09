import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/reader/image_downloads.dart';
import 'package:venera_next/foundation/cache_manager.dart';
import 'package:venera_next/foundation/image_work.dart';

class _ObservedCache implements CacheManager {
  _ObservedCache(this.real);
  final CacheManager real;
  int lookups = 0, reads = 0, bytes = 0;
  @override
  Future<File?> findCache(String key) async {
    lookups++;
    final file = await real.findCache(key);
    return file == null ? null : _ObservedFile(file, this);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ObservedFile implements File {
  _ObservedFile(this.real, this.stats);
  final File real;
  final _ObservedCache stats;
  @override
  Future<Uint8List> readAsBytes() async {
    final body = await real.readAsBytes();
    stats.reads++;
    stats.bytes += body.length;
    return body;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    '32 warm page turns do not reread encoded payloads at handoff',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'encoded-window-',
      );
      final cache = CacheManager.open(
        dataPath: directory.path,
        cacheRoot: directory.path,
      );
      final wrapped = _ObservedCache(cache);
      final previous = CacheManager.instance;
      final work = ImageWork();
      final admissions = <Future<void>>[];
      final detach = work.retainTasks((task) {
        admissions.add(task.done);
        return () {};
      });
      final downloads = ReaderImageDownloads(work: work);
      try {
        final data = Uint8List(256 * 1024);
        for (var i = 2; i <= 35; i++) {
          await cache.writeCache('$i@s@c@ch', data);
        }
        CacheManager.instance = wrapped;
        for (var page = 0; page < 32; page++) {
          for (var handoff = 0; handoff < 2; handoff++) {
            admissions.clear();
            final keys = [
              for (var d = 2; d <= 4; d++) ('${page + d}', 's', 'c', 'ch'),
            ];
            downloads.replaceWindow(keys);
            await Future.wait(
              admissions,
            ); // All work, including stream cleanup.
          }
        }
        expect((wrapped.lookups, wrapped.reads, wrapped.bytes), (34, 0, 0));
      } finally {
        await downloads.dispose();
        detach();
        await work.dispose();
        CacheManager.instance = previous;
        await cache.dispose();
        await directory.delete(recursive: true);
      }
    },
  );
}
