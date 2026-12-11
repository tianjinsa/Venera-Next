import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera_next/network/cookie_jar.dart';

void main() {
  test('request cookie header with path-scoped cookies on a shared domain', () {
    final uri = Uri.parse('https://library.example.test/books/page');
    for (final count in [16, 180, 600]) {
      final db = sqlite3.openInMemory();
      final jar = CookieJarSql(':memory:', openDatabase: (_) => db);
      try {
        final insert = db.prepare(
          'INSERT INTO cookies VALUES (?, ?, ?, ?, ?, 1, 1)',
        );
        try {
          for (var i = 0; i < count; i++) {
            insert.execute([
              'c$i',
              'v',
              '.example.test',
              i % 10 == 0 ? '/books' : '/other/$i',
              i.isEven ? DateTime.utc(2100).millisecondsSinceEpoch : null,
            ]);
          }
        } finally {
          insert.dispose();
        }
        final expected = [
          for (var i = 0; i < count; i += 10) 'c$i=v',
        ].join('; ');
        final times = <int>[];
        for (var i = 0; i < 13; i++) {
          final clock = Stopwatch()..start();
          final header = jar.loadForRequestCookieHeader(uri);
          final us = clock.elapsedMicroseconds;
          expect(header.trim(), expected);
          if (i >= 4) times.add(us);
        }
        times.sort();
        print(
          'cookies=$count emitted=${(count + 9) ~/ 10} header_us=${times[4]}',
        );
      } finally {
        jar.dispose();
      }
    }
  });
}
