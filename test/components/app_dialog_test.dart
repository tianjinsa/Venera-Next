import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/liquid_glass.dart' as prism;
import 'package:venera_next/components/app_date_picker.dart';
import 'package:venera_next/components/app_dialog.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/side_bar.dart';

void main() {
  for (final glass in ['off', 'standard']) {
    testWidgets(
      'phone forms stay usable above the keyboard with glass $glass',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(340, 410)
          ..padding = const FakeViewPadding(top: 24, left: 10, right: 10)
          ..viewInsets = const FakeViewPadding(bottom: 132);
        addTearDown(tester.view.reset);
        final navigator = GlobalKey<NavigatorState>();
        String? result;
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            localizationsDelegates: const [MobileUiLocalizations.delegate],
            builder: (_, child) => MobileUiTheme(glass: glass, child: child!),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await showAppDialog<String>(
                      context: context,
                      builder: (context) => AppAlertDialog(
                        title: const Text('Edit item'),
                        content: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(autofocus: true),
                            SizedBox(height: 320),
                          ],
                        ),
                        actions: [
                          AppDialogAction(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancel'),
                          ),
                          AppDialogAction(
                            primary: true,
                            onPressed: () => Navigator.pop(context, 'saved'),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                  },
                  child: const Text('Open form'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open form'));
        await tester.pumpAndSettle();
        final surface = find.byType(MobileFloatingSurface);
        expect(surface, findsOneWidget);
        expect(
          find.descendant(
            of: surface,
            matching: find.byType(prism.LiquidGlass),
          ),
          glass == 'off' ? findsNothing : findsOneWidget,
        );
        expect(tester.getRect(surface).top, greaterThanOrEqualTo(24));
        expect(tester.getRect(surface).bottom, lessThanOrEqualTo(410 - 132));
        final field = find.byType(EditableText);
        expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
        await tester.enterText(field, 'Draft');
        final save = find.text('Save');
        final scrollable = find.ancestor(
          of: save,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(save, 100, scrollable: scrollable);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(result, 'saved');

        await tester.tap(find.text('Open form'));
        await tester.pumpAndSettle();
        await navigator.currentState!.maybePop();
        await tester.pumpAndSettle();
        expect(result, isNull);
        expect(surface, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('glass preserves the asymmetric corners of a side panel', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 750);
    addTearDown(tester.view.reset);
    const radius = BorderRadiusDirectional.horizontal(
      start: Radius.circular(24),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => MobileUiTheme(glass: 'standard', child: child!),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: MobileFloatingSurface(
            shape: RoundedSuperellipseBorder(borderRadius: radius),
            child: SizedBox.square(dimension: 120),
          ),
        ),
      ),
    );
    final glass = tester.widget<prism.LiquidGlass>(
      find.byType(prism.LiquidGlass),
    );
    expect(glass.borderRadius, radius.resolve(TextDirection.rtl));
    expect(glass.steadyFrost, isTrue);
  });

  testWidgets('reduced-motion owned dialog can retire underneath a new page', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 620);
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    late ResourceDialogRoute<void> dialog;
    var disposed = 0;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: MobileUiTheme(glass: 'off', child: child!),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                dialog = ResourceDialogRoute<void>(
                  context: context,
                  onDispose: () => disposed++,
                  builder: (_) => const AppAlertDialog(title: Text('Owned')),
                );
                navigator.currentState!.push(dialog);
              },
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(dialog.transitionDuration, Duration.zero);
    expect(dialog.animation!.isCompleted, isTrue);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('Cover')),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.removeRoute(dialog);
    await tester.pumpAndSettle();
    expect(disposed, 1);
    expect(find.text('Cover'), findsOneWidget);
  });

  testWidgets('phone side panel avoids insets and returns its own result', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 490)
      ..padding = const FakeViewPadding(top: 26, right: 14)
      ..viewInsets = const FakeViewPadding(bottom: 170);
    addTearDown(tester.view.reset);
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                selected = await showSideBar<String>(
                  context,
                  Builder(
                    builder: (panel) => Scaffold(
                      body: Column(
                        children: [
                          const TextField(),
                          const Spacer(),
                          AppDialogAction(
                            onPressed: () => Navigator.pop(panel, 'chosen'),
                            child: const Text('Apply'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  width: 340,
                );
              },
              child: const Text('Open panel'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open panel'));
    await tester.pumpAndSettle();
    expect(find.byType(MobileFloatingSurface), findsOneWidget);
    expect(
      tester.getRect(find.byType(TextField)).top,
      greaterThanOrEqualTo(26),
    );
    final action = tester.getRect(find.byType(AppDialogAction));
    expect(action.right, lessThanOrEqualTo(390 - 14));
    expect(action.bottom, closeTo(490 - 170, .01));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(selected, 'chosen');
    expect(find.byType(MobileFloatingSurface), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'phone date entry rejects out-of-range values and returns the date',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 460);
      addTearDown(tester.view.reset);
      DateTime? selected;
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  selected = await showAppDatePicker(
                    context: context,
                    initialDate: DateTime(2026, 12, 10),
                    firstDate: DateTime(2026, 12, 1),
                    lastDate: DateTime(2026, 12, 20),
                  );
                },
                child: const Text('Date'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Date'));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      final labels = MaterialLocalizations.of(
        tester.element(find.byType(CalendarDatePicker)),
      );
      await tester.tap(find.byTooltip(labels.inputDateModeButtonLabel));
      await tester.pumpAndSettle();
      final field = find.byType(EditableText);
      final ok = find.text(labels.okButtonLabel);
      await tester.enterText(field, '12/21/2026');
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(field, findsOneWidget);
      await tester.enterText(field, '12/14/2026');
      await tester.tap(ok);
      await tester.pumpAndSettle();
      expect(selected, DateTime(2026, 12, 14));
      expect(tester.takeException(), isNull);
    },
  );
}
