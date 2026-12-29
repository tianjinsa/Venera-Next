import 'dart:collection';
import 'dart:convert';
import 'package:venera_next/components/select.dart';
import 'package:venera_next/features/search/mobile_search_widgets.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/popup.dart' as prism;
import 'package:venera_next/components/mobile_choice.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/features/search/search_page.dart';

void main() {
  test('multi-select defaults and legacy keys can always be edited', () {
    final option = SearchOptions(
      LinkedHashMap.of({'a': 'First', 'b': 'Second'}),
      'Group',
      'multi-select',
      null,
    );
    expect(jsonDecode(option.defaultValue), ['a']);
    expect(option.selectedKeys('a'), {'a'});
    expect(option.selectedKeys('"b"'), {'b'});
    expect(option.selectedKeys('['), isEmpty);
    expect(option.selectedKeys('{"a":true}'), isEmpty);
    expect(option.selectedKeys('["a", "b", "a", 1]'), {'a', 'b'});
    expect(
      SearchOptions(
        LinkedHashMap(),
        'Group',
        'multi-select',
        null,
      ).defaultValue,
      '[]',
    );
    expect(
      SearchOptions(option.options, 'Group', 'select', null).defaultValue,
      'a',
    );
    expect(
      SearchOptions(option.options, 'Group', 'multi-select', '[]').defaultValue,
      '[]',
    );
  });

  for (final mobile in [true, false]) {
    testWidgets(
      'multi-select preserves opaque keys and follows parent changes mobile=$mobile',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = Size(mobile ? 390 : 1200, 844);
        addTearDown(tester.view.reset);
        final writes = <String>[];
        final option = SearchOptions(
          LinkedHashMap.of({'a': 'First', 'b': 'Second'}),
          'Filter',
          'multi-select',
          null,
        );
        Future<void> show(String value) => tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [MobileUiLocalizations.delegate],
            builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
            home: Scaffold(
              body: SearchOptionWidget(
                option: option,
                sourceKey: 'fixture',
                value: value,
                onChanged: writes.add,
              ),
            ),
          ),
        );
        bool firstSelected() => mobile
            ? tester
                  .widget<MobileSearchChoiceChip>(
                    find.byType(MobileSearchChoiceChip).first,
                  )
                  .selected
            : tester
                  .widget<OptionChip>(find.byType(OptionChip).first)
                  .isSelected;
        await show('["other","a"]');
        expect(firstSelected(), isTrue);
        await tester.tap(find.text('Second'));
        await tester.pumpAndSettle();
        expect(jsonDecode(writes.last), ['other', 'a', 'b']);
        await show(writes.last);
        await tester.tap(find.text('First'));
        await tester.pumpAndSettle();
        expect(jsonDecode(writes.last), ['other', 'b']);
        await show(writes.last);
        expect(firstSelected(), isFalse);
        await show('[');
        await tester.tap(find.text('Second'));
        await tester.pumpAndSettle();
        expect(jsonDecode(writes.last), ['b']);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('source filter returns the option key, not its display label', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final writes = <String>[];
    final options = SearchOptions(
      LinkedHashMap.of({
        for (var i = 0; i < 8; i++) 'source-id-$i': i > 5 ? 'Alias' : 'Row $i',
      }),
      'Sort comics',
      'dropdown',
      null,
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
        home: Scaffold(
          body: Center(
            child: SearchOptionWidget(
              option: options,
              sourceKey: 'fixture',
              value: 'source-id-0',
              onChanged: writes.add,
            ),
          ),
        ),
      ),
    );
    final trigger = find.byType(MobileChoiceButton);
    expect(
      tester.getCenter(trigger).dx,
      greaterThan(tester.getCenter(find.text('Sort comics')).dx),
    );
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final menu = find.byType(prism.PopupMenu);
    final scrollable = find.descendant(
      of: menu,
      matching: find.byType(Scrollable),
    );
    await tester.drag(scrollable, const Offset(0, -120));
    await tester.pumpAndSettle();
    final aliases = find.descendant(of: menu, matching: find.text('Alias'));
    expect(aliases, findsNWidgets(2));
    await tester.tap(aliases.last);
    await tester.pumpAndSettle();
    expect(writes, ['source-id-7']);
  });
}
