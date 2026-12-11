import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/settings/app_controls.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/network/app_dio.dart';
import 'package:venera_next/network/proxy.dart';

class _CountingOverrides extends MapBase<String, String> {
  _CountingOverrides(int size)
    : _values = {for (var i = 0; i < size; i++) 'host-$i.test': '127.0.0.1'};
  final Map<String, String> _values;
  int traversals = 0;
  @override
  Iterable<MapEntry<String, String>> get entries {
    traversals++;
    return _values.entries;
  }

  @override
  String? operator [](Object? key) => _values[key];
  @override
  void operator []=(String key, String value) => _values[key] = value;
  @override
  void clear() => _values.clear();
  @override
  Iterable<String> get keys => _values.keys;
  @override
  String? remove(Object? key) => _values.remove(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  App.dataPath = Directory.systemTemp.path;

  test('DNS table traversals after a proxy change', () async {
    final saved = {
      for (final k in ['dnsOverrides', 'enableDnsOverrides', 'proxy'])
        k: appdata.settings[k],
    };
    addTearDown(() => saved.forEach((k, v) => appdata.settings[k] = v));
    final adapter = RHttpAdapter();
    addTearDown(adapter.close);
    for (final size in [0, 50, 1000]) {
      final table = _CountingOverrides(size);
      appdata.settings['dnsOverrides'] = table;
      appdata.settings['enableDnsOverrides'] = true;
      final times = <int>[];
      var first = -1, cached = -1;
      for (var i = 0; i < 11; i++) {
        final address = '127.0.0.1:${9000 + i}';
        appdata.settings['proxy'] = address;
        table.traversals = 0;
        final timer = Stopwatch()..start();
        await adapter.settings;
        first = table.traversals;
        for (var j = 0; j < 20; j++) {
          await adapter.settings;
        }
        final elapsed = timer.elapsedMicroseconds;
        cached = table.traversals - first;
        expect(await getProxy(), address);
        if (i >= 2) times.add(elapsed);
      }
      expect(first, 1);
      expect(cached, 20);
      times.sort();
      print('dns=$size first=$first next_20=$cached batch_us=${times[4]}');
    }
  });

  testWidgets('unrelated notifications on app settings rows', (tester) async {
    final saved = {
      for (final k in [
        'cacheSize',
        'authorizationRequired',
        'historyRetentionDays',
        'language',
      ])
        k: appdata.settings[k],
    };
    addTearDown(() => saved.forEach((k, v) => appdata.settings[k] = v));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              HistoryRetentionSetting(),
              AuthorizationRequiredSetting(),
            ],
          ),
        ),
      ),
    );
    var history = tester.widget<Slider>(find.byType(Slider));
    var auth = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    var historyBuilds = 0, authBuilds = 0;
    for (var i = 0; i < 30; i++) {
      appdata.settings['cacheSize'] = 500 + i;
      await tester.pump();
      final nextHistory = tester.widget<Slider>(find.byType(Slider));
      final nextAuth = tester.widget<SwitchListTile>(
        find.byType(SwitchListTile),
      );
      if (!identical(history, nextHistory)) historyBuilds++;
      if (!identical(auth, nextAuth)) authBuilds++;
      history = nextHistory;
      auth = nextAuth;
    }
    print('unrelated=30 history=$historyBuilds auth=$authBuilds');
    appdata.settings['authorizationRequired'] = !auth.value;
    await tester.pump();
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      !auth.value,
    );
    appdata.settings['historyRetentionDays'] = 30;
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 30);
    final beforeLanguage = tester.widget<Slider>(find.byType(Slider));
    final beforeAuth = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile),
    );
    appdata.settings['language'] = appdata.settings['language'] == 'en-US'
        ? 'zh-CN'
        : 'en-US';
    await tester.pump();
    expect(
      tester.widget<Slider>(find.byType(Slider)),
      isNot(same(beforeLanguage)),
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)),
      isNot(same(beforeAuth)),
    );
    expect(historyBuilds, 0);
    expect(authBuilds, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
