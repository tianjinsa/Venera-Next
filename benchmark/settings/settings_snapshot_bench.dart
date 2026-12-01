import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';

void main() {
  test('settings snapshot and persistence timings', () async {
    final root = Directory.systemTemp.createTempSync('settings-bench-');
    App.dataPath = root.path;
    addTearDown(() => root.deleteSync(recursive: true));

    for (final (count, write) in [(25, false), (3000, false), (3000, true)]) {
      appdata.settings['blockedWords'] = [
        for (var i = 0; i < count; i++) 'keyword-$i',
      ];
      appdata.settings['blockedWordRules'] = {
        for (var i = 0; i < count; i++) 'keyword-$i': 'wholeWord:insensitive',
      };
      appdata.settings['comicSpecificSettings'] = {
        for (var i = 0; i < count; i++)
          'book-$i@fixture': {'readerModeOverride': 'galleryLeftToRight'},
      };
      appdata.searchHistory = List.generate(50, (i) => 'search-$i');
      appdata.settings['disableSyncFields'] = write ? 'proxy' : '';

      final prepare = <int>[];
      final total = <int>[];
      for (var batch = -1; batch < 7; batch++) {
        var preparing = 0;
        var elapsed = 0;
        for (var step = 0; step < 40; step++) {
          final clock = Stopwatch()..start();
          await appdata.updateSettings(
            (draft) {
              if (write) draft['cacheSize'] = 500 + step % 2;
            },
            sync: false,
            persistIfUnchanged: write,
            beforePersist: (contents) {
              preparing += clock.elapsedMicroseconds;
              assert(contents.containsKey('syncdata.json') == write);
              return null;
            },
          );
          elapsed += clock.elapsedMicroseconds;
        }
        if (batch >= 0) {
          prepare.add(preparing ~/ 40);
          total.add(elapsed ~/ 40);
        }
      }
      print(
        'settings count=$count write=$write prepare_us=$prepare total_us=$total',
      );
      expect(File('${root.path}/appdata.json').existsSync(), write);
      expect(File('${root.path}/syncdata.json').existsSync(), write);
    }
  });
}
