import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsAction, SemanticsActionEvent;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/slider.dart' as prism show Slider;
import 'package:prism_ui/switch.dart' as prism show Switch;
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/reader/brightness.dart';
import 'package:venera_next/features/reader/reader_appearance.dart';
import 'package:venera_next/features/settings/reader.dart';
import 'package:venera_next/features/settings/settings_page.dart';
import 'package:venera_next/features/settings/reader_brightness.dart';
import 'package:venera_next/features/settings/setting_components.dart';
import 'package:venera_next/components/settings_save_state.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/app_data_operations.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/foundation/reader_border_crop.dart';

Directory _prepare() {
  final root = Directory.systemTemp.createTempSync('reader-settings-save-');
  App.dataPath = root.path;
  final previous = jsonDecode(jsonEncode(appdata.toJson()['settings'])) as Map;
  appdata.settings['deviceId'] = 'test-device';
  appdata.settings['deviceSpecificSettings'] = <String, dynamic>{};
  appdata.settings['comicSpecificSettings'] = <String, dynamic>{};
  appdata.settings['disableSyncFields'] = '';
  appdata.settings['autoReaderMode'] = false;
  appdata.settings['readerBrightnessEnabled'] = true;
  appdata.settings['readerBrightness'] = 50;
  addTearDown(() {
    previous.forEach((key, value) => appdata.settings[key] = value);
    root.deleteSync(recursive: true);
  });
  return root;
}

Future<void> _flush(WidgetTester tester, Future<void> operation) async {
  var done = false;
  Object? failure;
  operation.then(
    (_) => done = true,
    onError: (Object error) {
      failure = error;
      done = true;
    },
  );
  for (var i = 0; i < 500 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(done, isTrue);
  expect(failure, isNull);
}

void _commitDimmer(WidgetTester tester, int value) {
  final slider = tester.widget<Slider>(
    find.descendant(
      of: find.byType(ReaderBrightnessControl),
      matching: find.byType(Slider),
    ),
  );
  slider.onChanged!(value.toDouble());
  slider.onChangeEnd!(value.toDouble());
}

Widget _host(Widget child, {ImageWork? work, bool mobile = false}) =>
    MaterialApp(
      localizationsDelegates: [if (mobile) MobileUiLocalizations.delegate],
      builder: mobile
          ? (_, content) => MobileUiTheme(glass: 'off', child: content!)
          : null,
      home: Scaffold(
        body: work == null
            ? child
            : SettingsSaveScope(work: work, child: child),
      ),
    );

void main() {
  for (final mobile in [false, true]) {
    testWidgets(
      'full reading settings show ready controls immediately mobile=$mobile',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = mobile
            ? const Size(390, 900)
            : const Size(640, 900);
        addTearDown(tester.view.reset);
        _prepare();
        appdata.settings['readerBrightnessEnabled'] = false;
        appdata.settings['language'] = 'en-US';
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: [
              if (mobile) MobileUiLocalizations.delegate,
            ],
            builder: mobile
                ? (_, child) => MobileUiTheme(glass: 'off', child: child!)
                : null,
            home: const SettingsPage(),
          ),
        );
        await tester.tap(find.text('Reading'));
        final form = find.byType(ReaderSettings);
        for (var frame = 0; frame < 12 && form.evaluate().isEmpty; frame++) {
          await tester.pump(const Duration(milliseconds: 8));
        }
        expect(form, findsOneWidget);
        final dimmer = find.descendant(
          of: form,
          matching: find.byType(ReaderBrightnessControl),
        );
        expect(
          find.descendant(of: form, matching: find.text('Line enhancement')),
          findsOneWidget,
        );
        final initial = tester.getSize(dimmer).height;
        await tester.pumpAndSettle();
        expect(tester.getSize(dimmer).height, initial);
        await tester.tap(
          find.descendant(
            of: dimmer,
            matching: find.byType(mobile ? prism.Switch : Switch),
          ),
        );
        await tester.pump();
        final expanded = tester.getSize(dimmer).height;
        expect(expanded, greaterThan(initial + 20));
        expect(
          find.descendant(of: dimmer, matching: find.text('Reader brightness')),
          findsOneWidget,
        );
        await _flush(tester, AppDataOperations.instance.run(() {}));
        await tester.pumpAndSettle();
        expect(tester.getSize(dimmer).height, expanded);
        expect(appdata.settings['readerBrightnessEnabled'], isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'manual crop persists for the comic independently of the override switch',
    (tester) async {
      final root = _prepare();
      appdata.settings['readerMode'] = 'continuousTopToBottom';
      appdata.settings['language'] = 'en-US';
      appdata.settings['cropWhiteBorders'] = true;
      String? changed;
      await tester.pumpWidget(
        _host(
          ReaderSettings(
            comicId: 'crop-book',
            comicSource: 'local',
            currentReaderMode: () => 'continuousTopToBottom',
            editManualCrop: (_, original) async {
              expect(original.mode, ReaderBorderCropMode.off);
              return ReaderBorderCrop.manual(0.04, 0.08);
            },
            onChanged: (key) => changed = key,
          ),
        ),
      );
      final setting = find.byType(PopupMenuButton<ReaderBorderCropMode>);
      await tester.scrollUntilVisible(
        setting,
        400,
        maxScrolls: 30,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        appdata.settings.isComicSpecificSettingsEnabled('crop-book', 'local'),
        isFalse,
      );
      tester.widget<PopupMenuButton<ReaderBorderCropMode>>(setting).onSelected!(
        ReaderBorderCropMode.manual,
      );
      await tester.pump();
      await _flush(tester, appdata.saveData(false));
      expect(changed, ReaderBorderCrop.overrideKey);
      final saved = jsonDecode(
        File('${root.path}/appdata.json').readAsStringSync(),
      )['settings'];
      expect(
        saved['comicSpecificSettings']['crop-book@local'][ReaderBorderCrop
            .overrideKey],
        {'mode': 'manual', 'left': 0.04, 'right': 0.08},
      );
      expect(
        appdata.settings
            .readerSettings('another-book', 'local')
            .borderCrop
            .mode,
        ReaderBorderCropMode.off,
      );
      expect(saved['cropWhiteBorders'], isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'device scope saves and clears only this device while preserving global values',
    (tester) async {
      _prepare();
      appdata.settings['deviceSpecificSettings'] = <String, dynamic>{
        'other-device': {'enabled': true, 'readerBrightness': 90},
      };
      await tester.pumpWidget(_host(const ReaderSettings()));
      final release = Completer<void>();
      final exclusive = AppDataOperations.instance.run(() => release.future);
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(
              SwitchListTile,
              'Enable device specific settings',
            ),
          )
          .onChanged!(true);
      expect(appdata.settings.isDeviceSpecificSettingsEnabled(), isFalse);
      // The second edit must resolve the scope at its queue head, after the
      // admitted toggle, even though the live settings still use global scope.
      _commitDimmer(tester, 25);
      expect(appdata.settings['readerBrightness'], 50);
      release.complete();
      await _flush(tester, Future.wait([exclusive, appdata.saveData(false)]));
      expect(appdata.settings.isDeviceSpecificSettingsEnabled(), isTrue);
      expect(appdata.settings.getDeviceReaderSetting('readerBrightness'), 25);
      expect(appdata.settings['readerBrightness'], 50);
      await tester.tap(
        find.text('Clear specific reader settings for this device'),
      );
      await _flush(tester, appdata.saveData(false));
      expect(appdata.settings.isDeviceSpecificSettingsEnabled(), isFalse);
      expect(
        appdata
            .settings['deviceSpecificSettings']['other-device']['readerBrightness'],
        90,
      );
      expect(appdata.settings.getDeviceReaderSetting('readerBrightness'), 50);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final mobile in [false, true]) {
    testWidgets(
      'reading settings preview dimming and save one settled sample mobile=$mobile',
      (tester) async {
        final root = _prepare();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 900);
        addTearDown(tester.view.reset);
        final preview = ReaderBrightnessPreview();
        final work = ImageWork();
        var saves = 0;
        final detach = work.retainTasks((_) {
          saves++;
          return () {};
        });
        final settings = appdata.settings;
        settings.setEnabledDeviceSpecificSettings(true);
        settings.setEnabledComicSpecificSettings('book', 'local', mobile);
        await tester.pumpWidget(
          _host(
            ReaderSettings(
              comicId: 'book',
              comicSource: 'local',
              brightnessPreview: preview,
            ),
            work: work,
            mobile: mobile,
          ),
        );
        final control = find.widgetWithText(
          ReaderPictureSlider,
          'Reader brightness',
        );
        final track = find.descendant(
          of: control,
          matching: find.byType(mobile ? prism.Slider : Slider),
        );
        await Scrollable.ensureVisible(tester.element(track), alignment: .55);
        await tester.pumpAndSettle();
        final bounds = tester.getRect(track);
        Future<TestGesture> drag() async {
          final pointer = await tester.startGesture(bounds.center);
          for (final fraction in [.65, .75, .90]) {
            await pointer.moveTo(
              Offset(bounds.left + bounds.width * fraction, bounds.center.dy),
            );
            await tester.pump();
          }
          expect(tester.getRect(track), bounds);
          expect(preview.brightness, greaterThan(70));
          expect(saves, 0);
          expect(
            settings.getReaderSetting('book', 'local', 'readerBrightness'),
            50,
          );
          return pointer;
        }

        final cancelled = await drag();
        await cancelled.cancel();
        await tester.pumpAndSettle();
        expect(preview.brightness, isNull);
        expect(saves, 0);

        final release = Completer<void>();
        final exclusive = AppDataOperations.instance.run(() => release.future);
        try {
          final gesture = await drag();
          final finalValue = preview.brightness!;
          await gesture.up();
          await tester.pump();
          expect(preview.brightness, finalValue);
          expect(saves, 1);
          await tester.pumpWidget(const SizedBox.shrink());
          expect(preview.brightness, finalValue);
          final closing = work.dispose();
          release.complete();
          await _flush(tester, Future.wait([exclusive, closing]));
          expect(preview.brightness, isNull);
          final persisted = jsonDecode(
            File('${root.path}/appdata.json').readAsStringSync(),
          )['settings'];
          expect(persisted['readerBrightness'], 50);
          if (mobile) {
            expect(
              persisted['comicSpecificSettings']['book@local']['readerBrightness'],
              finalValue,
            );
            expect(
              persisted['deviceSpecificSettings']['test-device']['readerBrightness'],
              isNull,
            );
          } else {
            expect(
              persisted['deviceSpecificSettings']['test-device']['readerBrightness'],
              finalValue,
            );
          }
        } finally {
          if (!release.isCompleted) release.complete();
          await _flush(tester, exclusive);
          detach();
          preview.dispose();
        }
      },
    );

    testWidgets(
      'brightness keeps keyboard and assistive steps mobile=$mobile',
      (tester) async {
        _prepare();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 800);
        addTearDown(tester.view.reset);
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          _host(const ReaderBrightnessSetting(), mobile: mobile),
        );
        final control = find.byType(mobile ? prism.Slider : Slider);
        final node = tester.semantics
            .simulatedAccessibilityTraversal()
            .singleWhere(
              (node) =>
                  node.getSemanticsData().hasAction(SemanticsAction.increase),
            );
        tester.binding.performSemanticsAction(
          SemanticsActionEvent(
            type: SemanticsAction.increase,
            viewId: tester.view.viewId,
            nodeId: node.id,
          ),
        );
        await _flush(tester, AppDataOperations.instance.run(() {}));
        expect(appdata.settings['readerBrightness'], 55);
        await tester.pumpAndSettle();
        final focus = tester.widget<Focus>(
          find.descendant(of: control, matching: find.byType(Focus)).last,
        );
        final target = Focus.of(tester.element(find.byWidget(focus.child)));
        target.requestFocus();
        await tester.pump();
        expect(target.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await _flush(tester, AppDataOperations.instance.run(() {}));
        expect(appdata.settings['readerBrightness'], 60);
        await tester.pumpWidget(const SizedBox.shrink());
        semantics.dispose();
      },
    );
  }

  for (final scope in ['global', 'device', 'comic']) {
    testWidgets(
      'picture slider release saves only in the active $scope scope',
      (tester) async {
        _prepare();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 800);
        addTearDown(tester.view.reset);
        appdata.settings['language'] = 'en-US';
        appdata.settings['readerNightMode'] = 'warm';
        appdata.settings['readerNightModeIntensity'] = 0.25;
        if (scope == 'device') {
          appdata.settings.setEnabledDeviceSpecificSettings(true);
        }
        if (scope == 'comic') {
          appdata.settings.setEnabledComicSpecificSettings(
            'book',
            'local',
            true,
          );
        }
        final brightness = ReaderBrightnessPreview();
        final colors = ReaderColorPreview();
        final callbacks = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [MobileUiLocalizations.delegate],
            builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
            home: Scaffold(
              body: ReaderBrightnessSetting(
                comicId: 'book',
                sourceKey: 'local',
                panel: true,
                usePrism: true,
                preview: brightness,
                colorPreview: colors,
                onChanged: callbacks.add,
              ),
            ),
          ),
        );
        prism.Slider slider(String title) => tester.widget<prism.Slider>(
          find.descendant(
            of: find.widgetWithText(ReaderPictureSlider, title),
            matching: find.byType(prism.Slider),
          ),
        );
        final dimmer = slider('Reader brightness');
        expect((dimmer.min, dimmer.max, dimmer.divisions), (20.0, 100.0, 16));
        dimmer.onChanged!(25);
        dimmer.onChanged!(75);
        final night = slider('Night mode intensity');
        expect((night.min, night.max, night.divisions), (0.0, 0.8, 16));
        night.onChanged!(0.35);
        night.onChanged!(0.7);
        await _flush(tester, appdata.saveData(false));
        expect(brightness.brightness, 75);
        expect(colors.valueOf(ReaderColorAdjustment.nightIntensity), 0.7);
        expect(
          appdata.settings.getReaderSetting(
            'book',
            'local',
            'readerBrightness',
          ),
          50,
        );
        expect(
          appdata.settings.getReaderSetting(
            'book',
            'local',
            'readerNightModeIntensity',
          ),
          0.25,
        );
        expect(callbacks, isEmpty);

        dimmer.onChangeEnd!(75);
        night.onChangeEnd!(0.7);
        await _flush(tester, appdata.saveData(false));
        expect(brightness.brightness, isNull);
        expect(colors.valueOf(ReaderColorAdjustment.nightIntensity), isNull);
        expect(callbacks, ['readerBrightness', 'readerNightModeIntensity']);
        expect(
          appdata.settings.getReaderSetting(
            'book',
            'local',
            'readerBrightness',
          ),
          75,
        );
        expect(
          appdata.settings.getReaderSetting(
            'book',
            'local',
            'readerNightModeIntensity',
          ),
          0.7,
        );
        expect(
          appdata.settings['readerBrightness'],
          scope == 'global' ? 75 : 50,
        );
        expect(
          appdata.settings['readerNightModeIntensity'],
          scope == 'global' ? 0.7 : 0.25,
        );
        expect(
          appdata.settings.getDeviceReaderSetting('readerBrightness'),
          scope == 'comic' ? 50 : 75,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        brightness.dispose();
        colors.dispose();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'detached brightness form retains preview and the reader owns its queued assignment',
    (tester) async {
      _prepare();
      final preview = ReaderBrightnessPreview();
      final work = ImageWork();
      await tester.pumpWidget(
        _host(ReaderBrightnessSetting(preview: preview), work: work),
      );
      final release = Completer<void>();
      final exclusive = AppDataOperations.instance.run(() => release.future);
      _commitDimmer(tester, 25);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(preview.brightness, 25);
      var drained = false;
      final closing = work.dispose().then((_) => drained = true);
      await tester.pump();
      expect(drained, isFalse);
      release.complete();
      await _flush(tester, Future.wait([exclusive, closing]));
      expect(appdata.settings['readerBrightness'], 25);
      expect(preview.brightness, isNull);
      expect(tester.takeException(), isNull);
      preview.dispose();
    },
  );

  testWidgets(
    'repaired brightness failure does not remain in the reader exit report',
    (tester) async {
      final root = _prepare();
      final work = ImageWork();
      await tester.pumpWidget(
        _host(const ReaderBrightnessSetting(), work: work),
      );
      final blocked = Directory('${root.path}/appdata.json')..createSync();
      _commitDimmer(tester, 30);
      for (var i = 0; i < 500 && find.text('Retry').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('Retry'), findsOneWidget);
      blocked.deleteSync();
      await tester.tap(find.text('Retry'));
      await _flush(tester, appdata.saveData(false));
      final resume = await work.prepareForExit();
      resume();
      expect(appdata.settings['readerBrightness'], 30);
      expect(find.text('Retry'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await work.dispose();
    },
  );

  testWidgets(
    'retargeted form keeps the original assignment and clears only its own preview',
    (tester) async {
      _prepare();
      appdata.settings.setEnabledComicSpecificSettings('one', 'local', true);
      appdata.settings.setEnabledComicSpecificSettings('two', 'local', true);
      var comic = 'one';
      var callbacks = 0;
      late StateSetter updateHost;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (_, update) {
              updateHost = update;
              return ReaderBrightnessSetting(
                comicId: comic,
                sourceKey: 'local',
                onChanged: (_) => callbacks++,
              );
            },
          ),
        ),
      );
      final release = Completer<void>();
      final exclusive = AppDataOperations.instance.run(() => release.future);
      _commitDimmer(tester, 20);
      updateHost(() => comic = 'two');
      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 50);
      release.complete();
      await _flush(tester, Future.wait([exclusive, appdata.saveData(false)]));
      expect(
        appdata.settings.getReaderSetting('one', 'local', 'readerBrightness'),
        20,
      );
      expect(
        appdata.settings.getReaderSetting('two', 'local', 'readerBrightness'),
        50,
      );
      expect(callbacks, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'comic scope toggle and reset wait for admission and preserve another comic',
    (tester) async {
      _prepare();
      appdata.settings.setReaderSetting(
        'other',
        'local',
        'readerBrightness',
        80,
      );
      var callbacks = 0;
      await tester.pumpWidget(
        _host(
          ReaderSettings(
            comicId: 'comic',
            comicSource: 'local',
            onChanged: (_) => callbacks++,
          ),
        ),
      );
      final release = Completer<void>();
      final exclusive = AppDataOperations.instance.run(() => release.future);
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(
              SwitchListTile,
              'Customize other settings for this comic',
            ),
          )
          .onChanged!(true);
      expect(
        appdata.settings.isComicSpecificSettingsEnabled('comic', 'local'),
        isFalse,
      );
      expect(callbacks, 0);
      release.complete();
      await _flush(tester, Future.wait([exclusive, appdata.saveData(false)]));
      expect(
        appdata.settings.isComicSpecificSettingsEnabled('comic', 'local'),
        isTrue,
      );
      expect(callbacks, 1);
      await tester.tap(find.text('Reset all settings for this comic'));
      await _flush(tester, appdata.saveData(false));
      expect(
        appdata.settings.isComicSpecificSettingsEnabled('comic', 'local'),
        isFalse,
      );
      expect(
        appdata
            .settings['comicSpecificSettings']['other@local']['readerBrightness'],
        80,
      );
      expect(callbacks, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'disabling chapter comments commits both flags in one draft after admission',
    (tester) async {
      final root = _prepare();
      appdata.settings['showChapterComments'] = true;
      appdata.settings['showChapterCommentsAtEnd'] = true;
      await tester.pumpWidget(_host(const ReaderSettings()));
      await tester.scrollUntilVisible(
        find.text('Show Chapter Comments'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      final control = find.ancestor(
        of: find.text('Show Chapter Comments'),
        matching: find.byType(SwitchSetting),
      );
      await Scrollable.ensureVisible(tester.element(control), alignment: 0.5);
      await tester.pumpAndSettle();
      final release = Completer<void>();
      final exclusive = AppDataOperations.instance.run(() => release.future);
      await tester.tap(
        find.descendant(of: control, matching: find.byType(Switch)),
      );
      await tester.pump();
      expect(appdata.settings['showChapterComments'], isTrue);
      expect(appdata.settings['showChapterCommentsAtEnd'], isTrue);
      release.complete();
      await _flush(tester, Future.wait([exclusive, appdata.saveData(false)]));
      final saved = jsonDecode(
        File('${root.path}/appdata.json').readAsStringSync(),
      )['settings'];
      expect(saved['showChapterComments'], isFalse);
      expect(saved['showChapterCommentsAtEnd'], isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
