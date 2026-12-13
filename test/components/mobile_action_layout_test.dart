import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/app_dialog.dart';
import 'package:venera_next/components/async_confirm_dialog.dart';
import 'package:venera_next/components/button.dart';
import 'package:venera_next/components/message.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_details/rating_dialog.dart';
import 'package:venera_next/features/comic_widgets/rating.dart';

void main() {
  Future<void> phone(
    WidgetTester tester,
    Widget home, {
    double width = 390,
    double scale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, 720);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: MobileUiTheme(glass: 'off', child: child!),
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('delete folder labels and busy indicator share one center', (
    tester,
  ) async {
    final done = Completer<void>();
    var confirmations = 0;
    await phone(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAsyncConfirmDialog(
              context: context,
              title: '删除',
              content: "删除文件夹 '稍后阅读' ?",
              barrierDismissible: true,
              onConfirm: () {
                confirmations++;
                return done.future;
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(ContentDialog), findsNothing);
    expect(confirmations, 0);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final cancel = find.text('Cancel');
    final confirm = find.text('Confirm');
    expect(
      tester.getCenter(cancel).dy,
      closeTo(tester.getCenter(confirm).dy, .5),
    );
    await tester.tap(confirm);
    await tester.pump();
    expect(
      tester.getCenter(cancel).dy,
      closeTo(tester.getCenter(find.byType(CircularProgressIndicator)).dy, .5),
    );
    await tester.tapAt(const Offset(4, 4));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ContentDialog), findsOneWidget);
    expect(confirmations, 1);
    done.complete();
    await tester.pumpAndSettle();
  });

  for (final alert in [false, true]) {
    testWidgets(
      'mobile actions align at the end and wrap with large labels ($alert)',
      (tester) async {
        final actions = [
          TextButton(onPressed: () {}, child: const Text('Back')),
          Button.filled(onPressed: () {}, child: const Text('Save')),
        ];
        final dialog = alert
            ? AppAlertDialog(actions: actions)
            : ContentDialog(content: const Text('Form'), actions: actions);
        await phone(tester, dialog);
        expect(
          tester.getCenter(find.text('Back')).dy,
          closeTo(tester.getCenter(find.text('Save')).dy, .5),
        );
        final panel = tester.getRect(find.byType(MobileFloatingSurface));
        expect(
          tester.getRect(find.byType(Button)).right,
          closeTo(panel.right - (alert ? 20 : 12), .5),
        );
        await phone(tester, dialog, width: 280, scale: 2);
        expect(
          tester.getRect(find.byType(TextButton)).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(Button)).top),
        );
        expect(find.text('Save').hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets('rating fits a narrow dialog with enlarged text', (tester) async {
    await phone(
      tester,
      ComicRatingDialog(submit: (_) => throw UnimplementedError()),
      width: 260,
      scale: 2.5,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Submit').hitTestable(), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(RatingWidget)).dy,
      lessThan(tester.getTopLeft(find.byType(Button)).dy),
    );
  });
}
