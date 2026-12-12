import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/comic_cover.dart';
import 'package:venera_next/foundation/comic_cover.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';
import 'package:venera_next/network/request_scope.dart';

import '../support/cover_cache_fixture.dart';

Future<void> _disposeFixture(WidgetTester tester, CoverCacheFixture f) async {
  await tester.pumpWidget(const SizedBox());
  await f.manager.dispose();
  await f.cache.dispose();
  await tester.runAsync(() => f.root.delete(recursive: true));
}

void main() {
  group('validated covers', () {
    const id = ComicCoverIdentity('source', 'comic');
    late CoverCacheFixture f;
    setUp(() async {
      f = CoverCacheFixture(decode: false);
      await f.manager.refresh(id, f.url);
    });
    testWidgets('a missing version falls back before the visibility timer', (
      tester,
    ) async {
      const original = AssetImage('unused');
      late ImageProvider current;
      await tester.pumpWidget(
        MaterialApp(
          home: ComicCoverImage(
            sourceKey: id.sourceKey,
            id: id.id,
            url: f.url,
            image: original,
            manager: f.manager,
            waitForFrame: true,
            builder: (provider, _) {
              current = provider;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      final version = current as CachedImageProvider;
      expect(version.cacheKey, isNotNull);
      version.onVersionMissing!();
      await tester.pump();
      expect(current, same(original));
      expect(f.manager.snapshotFor(id)?.cacheKey, isNull);
      expect(f.imageCalls, 1);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets(
    'only covers inside the viewport refresh; scrolling cancels old requests',
    (tester) async {
      final entered = <String>[];
      final scopes = <String, RequestScope>{};
      final f = CoverCacheFixture(
        decode: false,
        autoDispose: false,
        metadata: (identity, scope) async {
          entered.add(identity.id);
          scopes[identity.id] = scope;
          await scope.whenCancelled;
          scope.check();
          return null;
        },
      );

      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: 200,
                child: ListView.builder(
                  controller: scroll,
                  itemExtent: 100,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(500),
                  itemCount: 10,
                  itemBuilder: (_, index) => ComicCoverImage(
                    manager: f.manager,
                    sourceKey: 'source',
                    id: '$index',
                    url: f.url,
                    image: const AssetImage('unused'),
                    builder: (_, _) => Text('cover $index'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(entered, isEmpty);
        await tester.pump(const Duration(milliseconds: 450));
        expect(entered, unorderedEquals(['0', '1']));
        scroll.jumpTo(300);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        scroll.jumpTo(600);
        await tester.pump();
        expect(scopes['0']!.isCancelled, true);
        expect(scopes['1']!.isCancelled, true);

        expect(entered, unorderedEquals(['0', '1']));
        await tester.pump(const Duration(milliseconds: 450));
        expect(entered, unorderedEquals(['0', '1', '6', '7']));
      } finally {
        await _disposeFixture(tester, f);
      }
    },
  );

  testWidgets(
    'a slow first frame delays validation and backgrounding releases it',
    (tester) async {
      RequestScope? active;
      final f = CoverCacheFixture(
        decode: false,
        autoDispose: false,
        metadata: (_, scope) async {
          active = scope;
          await scope.whenCancelled;
          scope.check();
          return null;
        },
      );
      late VoidCallback ready;
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: ComicCoverImage(
              sourceKey: 'source',
              id: 'comic',
              url: f.url,
              image: const AssetImage('unused'),
              manager: f.manager,
              waitForFrame: true,
              builder: (_, callback) {
                ready = callback;
                return const Text('waiting');
              },
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        expect(active, isNull);
        ready();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(active?.isCancelled, false);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        expect(active?.isCancelled, true);
        await tester.pump();
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await _disposeFixture(tester, f);
      }
    },
  );

  for (final mode in ['local', 'disabled', 'hidden']) {
    testWidgets('$mode covers do not start network metadata requests', (
      tester,
    ) async {
      final f = CoverCacheFixture(decode: false, autoDispose: false);
      await tester.pumpWidget(
        MaterialApp(
          home: TickerMode(
            enabled: mode != 'hidden',
            child: ComicCoverImage(
              manager: f.manager,
              sourceKey: mode == 'local' ? 'local' : 'source',
              id: 'comic',
              url: f.url,
              enabled: mode != 'disabled',
              image: const AssetImage('unused'),
              builder: (_, _) => const Text('cover'),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(f.metadataCalls, 0);
      await _disposeFixture(tester, f);
    });
  }
}
