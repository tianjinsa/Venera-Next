import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
// The probe replays the Flutter Markdown package's locked parser directly.
// ignore: depend_on_referenced_packages
import 'package:markdown/markdown.dart' as md;
import 'package:venera_next/features/agent/agent_stream_tail.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_controller.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_page.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'package:venera_next/foundation/app.dart';

class _LocalHttpOverrides extends HttpOverrides {}

/// Optional Linux VM timeline probe, enabled with flutter test --enable-vmservice.
class _Phases {
  _Phases(this._socket) : _events = StreamIterator(_socket);
  final WebSocket _socket;
  final StreamIterator<dynamic> _events;
  int _id = 0;

  static Future<_Phases?> start() async {
    final uri = (await developer.Service.getInfo()).serverWebSocketUri;
    if (uri == null) return null;
    final socket = await HttpOverrides.runWithHttpOverrides(
      () => WebSocket.connect(uri.toString()),
      _LocalHttpOverrides(),
    );
    final probe = _Phases(socket);
    await probe._call('setVMTimelineFlags', {
      'recordedStreams': ['Dart'],
    });
    await probe._call('clearVMTimeline');
    return probe;
  }

  Future<Map<String, dynamic>> _call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final id = ++_id;
    _socket.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }),
    );
    while (await _events.moveNext()) {
      final response = jsonDecode(_events.current as String) as Map;
      if (response['id'] == id) {
        if (response.containsKey('error')) {
          throw StateError('${response['error']}');
        }
        return response['result'] as Map<String, dynamic>;
      }
    }
    throw StateError('VM timeline service closed');
  }

  Future<void> report(bool mobile) async {
    try {
      final data = await _call('getVMTimeline');
      final totals = <String, int>{};
      final starts = <(int, String), List<int>>{};
      for (final event in data['traceEvents'] as List) {
        final name = (event['name'] as String? ?? '').split(' ').first;
        if (!const {'BUILD', 'LAYOUT', 'PAINT'}.contains(name)) continue;
        final timestamp = (event['ts'] as num?)?.round();
        final tid = (event['tid'] as num?)?.round();
        if (timestamp == null || tid == null) continue;
        final key = (tid, name);
        final duration = switch (event['ph']) {
          'X' => (event['dur'] as num).round(),
          'E' when starts[key]?.isNotEmpty == true =>
            timestamp - starts[key]!.removeLast(),
          _ => null,
        };
        if (event['ph'] == 'B') (starts[key] ??= []).add(timestamp);
        if (duration != null) {
          totals.update(
            name,
            (value) => value + duration,
            ifAbsent: () => duration,
          );
        }
      }
      print(
        'agent UI timeline mobile=$mobile '
        '${totals.entries.map((entry) => '${entry.key}_total_ms=${(entry.value / 1000).toStringAsFixed(3)}').join(" ")}',
      );
    } finally {
      await _events.cancel();
      await _socket.close();
    }
  }
}

class _Packets extends AgentClient {
  _Packets() : super(dio: Dio());

  final finish = Completer<void>();
  AgentDelta? _receive;
  void add(String text) => _receive!('text', text);

  @override
  Future<AgentResponse> complete({
    required AgentModel model,
    required String apiKey,
    required String? thinkingId,
    required List<AgentJson> messages,
    required List<AgentJson> tools,
    required AgentRun run,
    required AgentDelta onDelta,
  }) async {
    _receive = onDelta;
    await finish.future;
    return const AgentResponse('finished', '', []);
  }
}

String _median(List<int> values) {
  final sorted = List.of(values)..sort();
  return (sorted[sorted.length ~/ 2] / 1000).toStringAsFixed(3);
}

const _model = AgentModel(
  id: 'layout-fixture',
  name: 'Layout fixture',
  baseUrl: 'https://example.invalid/v1',
  model: 'layout-fixture',
);

const _paragraph =
    'A readable paragraph with **emphasis**, a [reference](https://example.invalid), '
    'and inline `code`. The body wraps over multiple lines at phone width.\n\n';

AgentMessage _message(
  String id,
  String conversation,
  String role,
  String text,
  int at,
) => AgentMessage(
  id: id,
  conversationId: conversation,
  role: role,
  createdAt: at,
  modelId: _model.id,
  state: 'done',
  parts: [
    {'type': 'text', 'text': text},
  ],
);

const _fenceProbe = bool.fromEnvironment('VENERA_LONG_FENCE');
const _packetBytes = 512;
const _packetCount = 32;

List<String> _fencePackets(bool code) {
  if (!code) {
    final paragraph = '这是持续流入的中文段落，保留布局和换行。' * 20;
    return List.generate(
      _packetCount,
      (_) => '${paragraph.substring(0, 170)}\n\n',
    );
  }
  const start = '```cpp\n';
  const end = '```\n';
  const line =
      'int combine(int first, int second) { return first + second; }\n';
  return List.generate(_packetCount, (index) {
    final prefix = index == 0 ? start : '';
    final suffix = index == _packetCount - 1 ? end : '';
    final available = _packetBytes - prefix.length - suffix.length;
    final lines = line * ((available - 3) ~/ line.length);
    final padding = ' ' * (available - lines.length - 3);
    return '$prefix$lines//$padding\n$suffix';
  });
}

int _parseSamples(List<String> samples) {
  var nodes = 0;
  for (final text in samples) {
    final parser = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    nodes += parser.parseLines(const LineSplitter().convert(text)).length;
  }
  return nodes;
}

void main() {
  final scenarios = _fenceProbe
      ? [(true, 'cjk'), (true, 'cpp')]
      : [(false, 'paragraphs'), (true, 'paragraphs')];
  for (final (mobile, scenario) in scenarios) {
    testWidgets(
      'actual long Agent conversation follows streamed Markdown mobile=$mobile scenario=$scenario',
      (tester) async {
        final root = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('agent-long-ui-'),
        ))!;
        App.dataPath = root.path;
        App.cachePath = root.path;
        final packets = _Packets();
        final controller = (await tester.runAsync(() async {
          final store = await AgentStore.open(root.path);
          await store.saveSettings(const AgentSettings(models: [_model]), {});
          for (var i = 0; i < 100; i++) {
            store.createConversation(modelId: _model.id);
          }
          final conversation = store.createConversation(modelId: _model.id);
          for (var i = 0; i < 80; i++) {
            store.saveMessage(
              _message(
                'question-$i',
                conversation.id,
                'user',
                'Previous question $i',
                2 * i,
              ),
            );
            store.saveMessage(
              _message(
                'answer-$i',
                conversation.id,
                'assistant',
                'Previous answer $i.\n\n$_paragraph',
                2 * i + 1,
              ),
            );
          }
          return AgentController(store, client: packets);
        }))!;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(mobile ? 400 : 1200, 820);
        final previousDebugHook = debugOnRebuildDirtyWidget;
        Future<void>? running;
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                platform: mobile
                    ? TargetPlatform.android
                    : TargetPlatform.linux,
              ),
              localizationsDelegates: const [MobileUiLocalizations.delegate],
              builder: (_, child) =>
                  mobile ? MobileUiTheme(glass: 'off', child: child!) : child!,
              home: AgentPage(controller: controller),
            ),
          );
          await tester.pumpAndSettle();
          expect(controller.messages, hasLength(160));
          running = controller.send('Continue the long conversation');
          for (var i = 0; i < 20 && packets._receive == null; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(packets._receive, isNotNull);
          final list = find.byKey(const ValueKey('agent-messages'));
          final scroll = tester.widget<ListView>(list).controller!;
          final builds = <String, int>{};
          final parsed = <String>[];
          debugOnRebuildDirtyWidget = (element, _) {
            final widget = element.widget;
            if (_fenceProbe && widget is MarkdownBody) parsed.add(widget.data);
            final name = widget.runtimeType.toString();
            builds.update(name, (count) => count + 1, ifAbsent: () => 1);
          };
          var scrollChanges = 0;
          scroll.addListener(() => scrollChanges++);
          // A long reply already being displayed when another packet arrives.
          if (!_fenceProbe) {
            packets.add(
              List.generate(200, (i) => '### Topic $i\n\n$_paragraph').join(),
            );
          }
          for (var i = 0; i < 30; i++) {
            await tester.pump(const Duration(milliseconds: 80));
          }
          for (var i = 0; i < 3; i++) {
            scroll.jumpTo(scroll.position.maxScrollExtent);
            await tester.pump(const Duration(milliseconds: 32));
          }
          if (!_fenceProbe) expect(find.byType(MarkdownBody), findsWidgets);
          final times = <int>[];
          final settledMarkdown = tester
              .widgetList<MarkdownBody>(find.byType(MarkdownBody))
              .toSet();
          final phases = await tester.runAsync(_Phases.start);
          builds.clear();
          scrollChanges = 0;
          parsed.clear();
          final deliveries = _fenceProbe
              ? _fencePackets(scenario == 'cpp')
              : List.generate(12, (i) => '### Update $i\n\n$_paragraph');
          if (_fenceProbe) {
            expect(deliveries.map((part) => utf8.encode(part).length).toSet(), {
              _packetBytes,
            });
          }
          for (final packet in deliveries) {
            packets.add(packet);
            final clock = Stopwatch()..start();
            if (_fenceProbe) {
              for (var i = 0; i < 5; i++) {
                await tester.pump(const Duration(milliseconds: 16));
              }
            } else {
              await tester.pump(const Duration(milliseconds: 80));
              await tester.pump(const Duration(milliseconds: 16));
              await tester.pump(const Duration(milliseconds: 16));
            }
            times.add(clock.elapsedMicroseconds);
          }
          var revealFrames = 0;
          Duration? lastSweep;
          if (_fenceProbe) {
            final target = deliveries.join().length;
            expect(controller.messages.last.text.length, target);
            for (; revealFrames < 300; revealFrames++) {
              final tail = tester
                  .widgetList<AgentStreamTail>(find.byType(AgentStreamTail))
                  .where((tail) => tail.end == target)
                  .firstOrNull;
              if (tail != null) {
                lastSweep = tail.duration;
                break;
              }
              await tester.pump(const Duration(milliseconds: 16));
            }
            expect(lastSweep, isNotNull);
          }
          final retained = tester
              .widgetList<MarkdownBody>(find.byType(MarkdownBody))
              .where(settledMarkdown.contains)
              .length;
          print(
            'agent ui mobile=$mobile scenario=$scenario past_turns=80 '
            'packet_pump_build_layout_paint_p50_ms=${_median(times)} '
            'history_builds=${builds['AgentHistoryPanel'] ?? 0} '
            'turn_builds=${builds['AgentTurnView'] ?? 0} '
            'chunk_builds=${builds['_MarkdownChunk'] ?? 0} '
            'markdown_builds=${builds['MarkdownBody'] ?? 0} '
            'retained_markdown_bodies=$retained/${settledMarkdown.length} '
            'scroll_changes=$scrollChanges',
          );
          if (phases != null) {
            await tester.runAsync(() => phases.report(mobile));
          }
          if (_fenceProbe) {
            expect(_parseSamples(parsed), greaterThan(0));
            final elapsed = <int>[];
            for (var i = 0; i < 5; i++) {
              final clock = Stopwatch()..start();
              _parseSamples(parsed);
              elapsed.add(clock.elapsedMicroseconds);
            }
            print(
              'agent fence scenario=$scenario bytes=${_packetBytes * _packetCount} '
              'utf16=${deliveries.join().length} packet_interval_ms=80 '
              'markdown_inputs=${parsed.length} parse_only_total_p50_ms=${_median(elapsed)} '
              'last_slice_start_virtual_ms=${revealFrames * 16} '
              'last_sweep_ms=${lastSweep!.inMilliseconds}',
            );
          }
        } finally {
          debugOnRebuildDirtyWidget = previousDebugHook;
          packets.finish.complete();
          await running;
          await tester.pumpWidget(const SizedBox());
          tester.view.reset();
          await tester.runAsync(() => root.delete(recursive: true));
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
