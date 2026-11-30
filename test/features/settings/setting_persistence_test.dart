import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/popup.dart' as prism;
import 'package:venera_next/components/mobile_setting_row.dart';
import 'package:venera_next/features/settings/reader_mode.dart';
import 'package:venera_next/components/message.dart';
import 'package:venera_next/components/mobile_choice.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/components/window_frame.dart';
import 'package:venera_next/features/settings/setting_components.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/routing/app_navigation.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/reader_preferences.dart';
import 'package:venera_next/foundation/application_preferences.dart';
import 'package:venera_next/foundation/preferences.dart';
import 'package:window_manager/window_manager.dart';

Future<void> _flush(WidgetTester tester, Future<void> operation) async {
  var finished = false;
  Object? failure;
  operation.then(
    (_) => finished = true,
    onError: (Object error) {
      failure = error;
      finished = true;
    },
  );
  for (var i = 0; i < 500 && !finished; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(finished, isTrue, reason: 'The real save must finish');
  expect(failure, isNull);
  await operation;
  await tester.pump();
}

Directory _prepare() {
  final root = Directory.systemTemp.createTempSync('settings-persistence-');
  App.dataPath = root.path;
  final previous = jsonDecode(jsonEncode(appdata.toJson()['settings'])) as Map;
  appdata.settings['showPageNumberInReader'] = true;
  appdata.settings['readerSideMargin'] = 0;
  appdata.settings['deviceSpecificSettings'] = <String, dynamic>{};
  appdata.settings['disableSyncFields'] = '';
  registerShowMessageHandler(
    (context, message) => showToast(message: message, context: context),
  );
  addTearDown(() {
    registerShowMessageHandler((context, message) {});
    previous.forEach((key, value) => appdata.settings[key] = value);
    root.deleteSync(recursive: true);
  });
  return root;
}

Widget _host(Widget child) =>
    MaterialApp(home: OverlayWidget(Scaffold(body: child)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('narrow phone SelectSetting trails its wrapped label', (
    tester,
  ) async {
    _prepare();
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 720);
    addTearDown(tester.view.reset);
    const title = '主题模式及显示方式';
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(2)),
          child: MobileUiTheme(glass: 'off', child: child!),
        ),
        home: Scaffold(
          body: SelectSetting.preference(
            preference: AppearancePreferences.themeMode,
            title: title,
            optionTranslation: const {
              'system': '跟随系统',
              'light': '浅色',
              'dark': '深色',
            },
          ),
        ),
      ),
    );
    final label = tester.getRect(find.text(title));
    final button = tester.getRect(find.byType(MobileChoiceButton));
    expect(label.right, lessThanOrEqualTo(button.left));
    expect(label.center.dy, closeTo(button.center.dy, 1));
    await tester.tap(find.byType(MobileChoiceButton));
    await tester.pumpAndSettle();
    expect(find.text('深色').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'per-comic reading mode opens an anchored list; cancel changes nothing',
    (tester) async {
      _prepare();
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final before = jsonEncode(
        appdata.settings.comicReaderModeOverride('42', 'source'),
      );
      var callbacks = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [MobileUiLocalizations.delegate],
          builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
          home: Scaffold(
            body: ListView(
              children: [
                ReaderModeSettings(
                  comicId: '42',
                  sourceKey: 'source',
                  onChanged: () => callbacks++,
                ),
              ],
            ),
          ),
        ),
      );
      final row = find.ancestor(
        of: find.byType(MobileChoiceButton),
        matching: find.byType(SettingRow),
      );
      expect(row, findsOneWidget);
      await tester.tap(find.byWidget(tester.widget<SettingRow>(row).title));
      await tester.pumpAndSettle();
      final menu = tester.widget<prism.PopupMenu>(find.byType(prism.PopupMenu));
      expect(menu.items.length, 8); // seven reading modes plus follow-default
      expect(menu.items.where((item) => item.checked == true), hasLength(1));
      expect(find.byType(MobileChoiceSheetFrame), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        jsonEncode(appdata.settings.comicReaderModeOverride('42', 'source')),
        before,
      );
      expect(callbacks, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'switch waits for admission and reports success only after persistence',
    (tester) async {
      final root = _prepare();
      var callbacks = 0;
      final setting = SwitchSetting.reader(
        title: 'Page number',
        preference: ReaderPreferences.showPageNumberInReader,
        onChanged: () => callbacks++,
      );
      await tester.pumpWidget(_host(setting));
      final release = Completer<void>();
      final exclusive = AppDataOperations.instance.run(() => release.future);
      final originalSwitch = tester.element(find.byType(Switch));
      final originalTitle = tester.getRect(find.text('Page number'));
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(tester.element(find.byType(Switch)), same(originalSwitch));
      expect(tester.getRect(find.text('Page number')), originalTitle);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(appdata.settings['showPageNumberInReader'], isTrue);
      expect(callbacks, 0);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle();
      expect(callbacks, 0);
      release.complete();
      await _flush(tester, Future.wait([exclusive, appdata.saveData(false)]));
      expect(callbacks, 1);
      expect(
        jsonDecode(
          File('${root.path}/appdata.json').readAsStringSync(),
        )['settings']['showPageNumberInReader'],
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_host(setting));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'rapid slider changes keep the final value and window owns unmounted saves',
    (tester) async {
      final root = _prepare();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('window_manager'),
            (call) async => false,
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('window_manager'),
              null,
            ),
      );
      var showing = true;
      var exits = 0;
      var callbacks = 0;
      late StateSetter updateHost;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: appNavigation.rootNavigatorKey,
          builder: (_, child) => WindowFrame(child!, onExit: () => exits++),
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHost = setState;
              return Scaffold(
                body: showing
                    ? SliderSetting.reader(
                        title: 'Margin',
                        preference: ReaderPreferences.readerSideMargin,
                        onChanged: () => callbacks++,
                      )
                    : const Text('Closed settings'),
              );
            },
          ),
        ),
      );
      final release = Completer<void>();
      final exclusive = AppDataOperations.instance.run(() => release.future);
      final change = tester.widget<Slider>(find.byType(Slider)).onChanged!;
      change(5);
      change(10);
      change(20);
      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 20);
      expect(appdata.settings['readerSideMargin'], 0);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      updateHost(() => showing = false);
      await tester.pump();
      (tester.state(find.byType(WindowFrame)) as WindowListener)
          .onWindowClose();
      await tester.pump();
      expect(exits, 0);
      release.complete();
      await _flush(tester, Future.wait([exclusive, appdata.saveData(false)]));
      for (var i = 0; i < 10 && exits == 0; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(exits, 1);
      expect(callbacks, 0);
      final value = jsonDecode(
        File('${root.path}/appdata.json').readAsStringSync(),
      )['settings']['readerSideMargin'];
      expect(value, 20);
      expect(value, isA<int>());
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (width, typed) in [
    for (final width in [360.0, 600.0])
      for (final typed in [false, true]) (width, typed),
  ]) {
    testWidgets(
      'nullable selector rejects a late selection for a replaced field at $width (typed=$typed)',
      (tester) async {
        _prepare();
        tester.view.physicalSize = Size(width, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        appdata.settings['defaultSearchTarget'] = null;
        appdata.settings['initialPage'] = '0';
        var key = 'defaultSearchTarget';
        late StateSetter updateHost;
        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, setState) {
                updateHost = setState;
                if (typed) {
                  return SelectSetting.preference(
                    title: 'Choose target',
                    preference: key == 'defaultSearchTarget'
                        ? DiscoveryPreferences.defaultSearchTarget
                        : const StringPreference('initialPage', '0'),
                    optionTranslation: const {
                      '0': 'Default option',
                      'other': 'Other option',
                    },
                  );
                }
                return SelectSetting(
                  title: 'Choose target',
                  settingKey: key,
                  optionTranslation: const {
                    '0': 'Default option',
                    'other': 'Other option',
                  },
                );
              },
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        await tester.tap(
          width < 450
              ? find.byType(ListTile)
              : find.byIcon(Icons.arrow_drop_down),
        );
        await tester.pumpAndSettle();
        updateHost(() => key = 'initialPage');
        await tester.pump();
        await tester.tap(find.text('Other option').last);
        await tester.pumpAndSettle();
        await _flush(tester, appdata.saveData(false));
        expect(appdata.settings['initialPage'], '0');
        expect(appdata.settings['defaultSearchTarget'], isNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('failed save has no success callback and can be saved again', (
    tester,
  ) async {
    final root = _prepare();
    final blockedFile = Directory('${root.path}/appdata.json')..createSync();
    var callbacks = 0;
    await tester.pumpWidget(
      _host(
        SwitchSetting.reader(
          title: 'Page number',
          preference: ReaderPreferences.showPageNumberInReader,
          onChanged: () => callbacks++,
        ),
      ),
    );
    await tester.tap(find.byType(Switch));
    await tester.pump();
    for (var i = 0; i < 500 && find.text('Retry').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(callbacks, 0);
    expect(find.textContaining('appdata.json'), findsWidgets);
    expect(tester.takeException(), isNull);
    blockedFile.deleteSync();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await _flush(tester, appdata.saveData(false));
    expect(callbacks, 1);
    expect(File('${root.path}/appdata.json').existsSync(), isTrue);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
