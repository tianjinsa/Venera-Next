import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/scroll.dart';
import 'package:venera_next/components/mobile_dock_inset.dart';
import 'package:venera_next/features/history/image_favorites.dart';
import 'package:venera_next/features/history/image_favorites_models.dart';
import 'package:venera_next/features/image_favorites/image_favorites_summary.dart';

class _Images extends ChangeNotifier implements ImageFavoriteManager {
  final reply = Completer<ImageFavoritesComputed>();
  bool get observed => hasListeners;

  @override
  Future<ImageFavoritesComputed> compute() => reply.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'switching a visible chart does not jump over later home modules',
    (tester) async {
      final images = _Images();
      final scroll = ScrollController();
      addTearDown(images.dispose);
      addTearDown(scroll.dispose);
      final rows = List.generate(20, (i) => TextWithCount('Author $i', 20 - i));
      images.reply.complete(
        ImageFavoritesComputed(
          const [TextWithCount('First', 1)],
          rows,
          const [],
          20,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SmoothCustomScrollView(
              controller: scroll,
              slivers: [
                ImageFavoritesSummary(manager: images),
                const SliverToBoxAdapter(child: SizedBox(height: 2000)),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Authors'));
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(find.text('Author 0').hitTestable(), findsOneWidget);
      await tester.drag(find.text('Author 0'), const Offset(0, -480));
      await tester.pumpAndSettle();
      expect(find.text('Author 19').hitTestable(), findsOneWidget);
      expect(scroll.offset, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'switching near the bottom reveals the chart and preserves following content',
    (tester) async {
      final images = _Images();
      final scroll = ScrollController();
      addTearDown(images.dispose);
      addTearDown(scroll.dispose);
      final rows = List.generate(20, (i) => TextWithCount('Author $i', 20 - i));
      images.reply.complete(
        ImageFavoritesComputed(
          const [TextWithCount('First', 1)],
          rows,
          const [],
          20,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MobileDockInset(
              clearance: 80,
              child: SmoothCustomScrollView(
                controller: scroll,
                slivers: [
                  const SliverToBoxAdapter(child: SizedBox(height: 450)),
                  ImageFavoritesSummary(manager: images),
                  const SliverToBoxAdapter(child: SizedBox(height: 2000)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Authors'));
      await tester.pumpAndSettle();
      expect(scroll.offset, inExclusiveRange(0, 300));
      expect(find.text('Authors').hitTestable(), findsOneWidget);
      final chart = tester.getRect(find.byType(ListView));
      final last = tester.getRect(find.text('Author 5'));
      expect(last.bottom, lessThanOrEqualTo(chart.bottom));
      expect(chart.bottom, lessThanOrEqualTo(600 - 80));
      expect(find.text('Author 5').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a narrow summary keeps the count and categories usable with large text',
    (tester) async {
      final images = _Images();
      addTearDown(images.dispose);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(280, 780);
      addTearDown(tester.view.reset);
      images.reply.complete(
        const ImageFavoritesComputed(
          [TextWithCount('Long tag name', 123456)],
          [TextWithCount('Author', 123450)],
          [TextWithCount('Title', 123400)],
          123456,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [ImageFavoritesSummary(manager: images)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final type in ['Authors', 'Comics', 'Tags']) {
        await tester.tap(find.text(type));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(type).hitTestable(), findsOneWidget);
      }
      expect(find.text('123456'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'summary replacement detaches listeners and ignores old statistics',
    (tester) async {
      final old = _Images(), current = _Images();
      addTearDown(old.dispose);
      addTearDown(current.dispose);
      Widget view(ImageFavoriteManager manager) => MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [ImageFavoritesSummary(manager: manager)],
          ),
        ),
      );
      await tester.pumpWidget(view(old));
      expect(old.observed, isTrue);
      await tester.pumpWidget(view(current));
      expect(old.observed, isFalse);
      expect(current.observed, isTrue);
      current.reply.complete(
        const ImageFavoritesComputed(
          [TextWithCount('Current library', 2)],
          [],
          [],
          2,
        ),
      );
      await tester.pump();
      old.reply.complete(
        const ImageFavoritesComputed(
          [TextWithCount('Retired library', 1)],
          [],
          [],
          1,
        ),
      );
      await tester.pump();
      expect(find.text('Current library'), findsOneWidget);
      expect(find.text('Retired library'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(current.observed, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
