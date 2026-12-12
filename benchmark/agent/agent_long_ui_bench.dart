import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:venera_next/features/agent/agent_stream_tail.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_controller.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_page.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'package:venera_next/features/agent/agent_turn_view.dart';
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

class _FrameSamples {
  final elapsedUs = <int>[];
  final steps = <double>[];
  double travel = 0;
  double maxStep = 0;
  double maxLag = 0;
  int moves = 0;
  int _stall = 0;
  int maxStall = 0;

  void record(int us, double step, double? lag, bool hadRoomToFollow) {
    elapsedUs.add(us);
    travel += step;
    if (step.abs() > .01) {
      moves++;
      steps.add(step.abs());
    }
    if (step.abs() > maxStep) maxStep = step.abs();
    if (lag != null && lag > maxLag) maxLag = lag;
    _stall = hadRoomToFollow && step.abs() <= .01 ? _stall + 1 : 0;
    if (_stall > maxStall) maxStall = _stall;
  }

  void report(String phase) {
    final sorted = elapsedUs..sort();
    steps.sort();
    final p95Step = steps.isEmpty
        ? 0.0
        : steps[(steps.length * .95).ceil() - 1];
    String ms(int us) => (us / 1000).toStringAsFixed(2);
    print(
      'agent frames phase=$phase samples=${sorted.length} '
      'pump_p50_ms=${ms(sorted[sorted.length ~/ 2])} '
      'pump_p95_ms=${ms(sorted[(sorted.length * .95).ceil() - 1])} '
      'pump_max_ms=${ms(sorted.last)} '
      'over_8.33_ms=${sorted.where((us) => us > 8333).length} '
      'over_16.67_ms=${sorted.where((us) => us > 16667).length} '
      'moved_frames=$moves travel_px=${travel.toStringAsFixed(2)} '
      'p95_step_px=${p95Step.toStringAsFixed(2)} max_step_px=${maxStep.toStringAsFixed(2)} '
      'max_lag_px=${maxLag.toStringAsFixed(2)} gap_frames=$maxStall',
    );
  }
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
const _scrollProbe = bool.fromEnvironment('VENERA_STREAM_SCROLL');
const _exportDirectory = String.fromEnvironment('VENERA_STREAM_FIXTURES');
// Stepping at 8 ms approximates the tighter 120 Hz budget in the virtual clock.
// It doesn't change the host engine's display refresh rate.
const _step = Duration(milliseconds: 8);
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

// Isolate ports advance on the real event loop, outside the virtual clock.
// Give the worker a turn between frames, outside pump timing samples.
Future<void> _receive(WidgetTester tester) => tester.runAsync(
  () => Future<void>.delayed(const Duration(milliseconds: 1)),
);

Future<void> _replayScroll(
  WidgetTester tester,
  _Packets packets,
  String scenario,
  Finder list,
  ScrollPosition position,
  Future<void> running,
  AgentController controller,
) async {
  final cjk = _fencePackets(false);
  final code = _fencePackets(true);
  final (deliveries, interval) = switch (scenario) {
    'cjk-sparse' => (
      List.generate(8, (i) => cjk.skip(i * 4).take(4).join()),
      64,
    ),
    'cpp-open' => (code, 10),
    'cpp-closed' => ([code.join(), ...cjk.take(12)], 64),
    'dense-gesture' => (
      List.generate(256, (i) => i % 6 == 0 ? '继续。\n\n' : '中文'),
      2,
    ),
    _ => throw ArgumentError.value(scenario),
  };
  final frames = <String, _FrameSamples>{};
  final tailFinder = find.byType(AgentStreamTail);
  var elapsed = 0;
  int? firstLayout;
  Future<void> frame(
    String phase, {
    bool following = false,
    Future<void> Function()? input,
  }) async {
    await _receive(tester);
    final before = position.pixels;
    final needsFollow = following && position.extentAfter > 1;
    final clock = Stopwatch()..start();
    if (input != null) await input();
    await tester.pump(_step);
    clock.stop();
    elapsed += _step.inMilliseconds;
    (frames[phase] ??= _FrameSamples()).record(
      clock.elapsedMicroseconds,
      position.pixels - before,
      following ? position.extentAfter : null,
      needsFollow,
    );
    if (firstLayout == null && tailFinder.evaluate().isNotEmpty) {
      firstLayout = elapsed;
    }
  }

  final viewport = tester.getRect(list);
  final touch = Offset(viewport.left + 4, viewport.center.dy);
  TestGesture? hold;
  double? held;
  double? detached;
  final delivered = StringBuffer();
  final schedule = <Map<String, Object>>[];
  void deliver(String packet) {
    if (_exportDirectory.isNotEmpty) {
      schedule.add({'at_ms': elapsed, 'text': packet});
    }
    delivered.write(packet);
    packets.add(packet);
  }

  for (var i = 0; i < deliveries.length; i++) {
    if (scenario == 'dense-gesture') {
      if (i == 70) {
        hold = await tester.startGesture(touch);
        held = position.pixels;
      }
      if (i == 86) {
        expect(position.pixels, closeTo(held!, 1));
        await frame('drag', input: () => hold!.moveBy(const Offset(0, 85)));
        await frame('drag', input: () => hold!.moveBy(const Offset(0, 85)));
        expect(position.pixels, lessThan(held - 100));
        for (var j = 0; j < 16; j++) {
          await frame('hold');
        }
        await hold!.up();
        detached = position.pixels;
      }
      if (i == 135) {
        expect(position.pixels, closeTo(detached!, 1));
        final resume = await tester.startGesture(touch);
        // Move toward the newest message, while still receiving packets.
        for (var j = 0; j < 8; j++) {
          await frame(
            'drag',
            input: () async {
              await resume.moveBy(const Offset(0, -90));
              deliver(deliveries[i++]);
            },
          );
          await frame('drag');
        }
        for (var j = 0; j < 16; j++) {
          await frame('hold');
        }
        await resume.up();
      }
    }
    final phase = scenario != 'dense-gesture' || i < 70
        ? 'follow'
        : i < 86
        ? 'hold'
        : i < 135
        ? 'detached'
        : 'resumed';
    deliver(deliveries[i]);
    for (var j = 0; j < interval; j++) {
      await frame(phase, following: phase == 'follow' || phase == 'resumed');
    }
  }

  // Complete before the last group of dense deltas is necessarily published.
  final finishAt = elapsed;
  packets.finish.complete();
  await running;
  int? finalLayout;
  int? finalSweep;
  for (var i = 0; i < 160; i++) {
    await frame('finish', following: true);
    if (finalLayout == null) {
      final tail = tester
          .widgetList<AgentStreamTail>(tailFinder)
          .where((tail) => tail.end == delivered.length)
          .firstOrNull;
      if (tail != null || tailFinder.evaluate().isEmpty) {
        finalLayout = elapsed - finishAt;
        finalSweep = tail?.duration.inMilliseconds ?? 0;
      }
    }
    if (finalLayout != null &&
        tailFinder.evaluate().isEmpty &&
        position.extentAfter < 1) {
      break;
    }
  }
  expect(firstLayout, isNotNull);
  expect(finalLayout, isNotNull);
  expect(tailFinder, findsNothing);
  expect(controller.messages.last.text, delivered.toString());
  expect(position.extentAfter, lessThan(1));
  if (scenario == 'dense-gesture') {
    expect(frames['resumed']!.travel, greaterThan(0));
  }
  print(
    'agent replay scenario=$scenario units=${delivered.length} '
    'step_ms=${_step.inMilliseconds} interval_frames=$interval packets=${deliveries.length} '
    'first_layout_ms=$firstLayout final_layout_ms=$finalLayout '
    'last_sweep_ms=$finalSweep settled_ms=${elapsed - finishAt}',
  );
  for (final MapEntry(:key, :value) in frames.entries) {
    value.report(key);
  }
  if (_exportDirectory.isNotEmpty) {
    await tester.runAsync(() async {
      final directory = await Directory(
        _exportDirectory,
      ).create(recursive: true);
      await File('${directory.path}/$scenario.json').writeAsString(
        jsonEncode({'finish_at_ms': finishAt, 'packets': schedule}),
      );
    });
  }
}

void main() {
  final scenarios = _scrollProbe
      ? [
          (true, 'cjk-sparse'),
          (true, 'cpp-open'),
          (true, 'cpp-closed'),
          (true, 'dense-gesture'),
        ]
      : _fenceProbe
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
          final loading = find.byType(LinearProgressIndicator);
          final opening = Stopwatch()..start();
          while (tester.binding.hasScheduledFrame ||
              loading.evaluate().isNotEmpty) {
            if (opening.elapsed.inSeconds > 10) {
              fail('Opening history timed out');
            }
            await _receive(tester);
            await tester.pump(_step);
          }
          expect(controller.messages, hasLength(160));
          running = controller.send('Continue the long conversation');
          for (var i = 0; i < 20 && packets._receive == null; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(packets._receive, isNotNull);
          final list = find.byKey(const ValueKey('agent-messages'));
          final scroll = tester.widget<ScrollView>(list).controller!;
          final builds = <String, int>{};
          final parsed = <String>[];
          var oldTurnBuilds = 0;
          var scrollChanges = 0;
          scroll.addListener(() => scrollChanges++);
          debugOnRebuildDirtyWidget = (element, _) {
            final widget = element.widget;
            if ((_fenceProbe || _scrollProbe) && widget is MarkdownBody) {
              parsed.add(widget.data);
            }
            if (widget is AgentTurnView &&
                widget.messages.first.id.startsWith('answer-')) {
              oldTurnBuilds++;
            }
            final name = widget is MarkdownBody
                ? 'MarkdownBody'
                : widget.runtimeType.toString();
            builds.update(name, (count) => count + 1, ifAbsent: () => 1);
          };
          if (_scrollProbe) {
            for (var i = 0; i < 3; i++) {
              scroll.jumpTo(scroll.position.maxScrollExtent);
              await tester.pump(_step);
            }
            final phases = await tester.runAsync(_Phases.start);
            builds.clear();
            parsed.clear();
            oldTurnBuilds = scrollChanges = 0;
            await _replayScroll(
              tester,
              packets,
              scenario,
              list,
              scroll.position,
              running,
              controller,
            );
            if (phases != null) {
              await tester.runAsync(() => phases.report(mobile));
            }
            final parseUs = <int>[];
            for (var i = 0; i < 5; i++) {
              final clock = Stopwatch()..start();
              _parseSamples(parsed);
              parseUs.add(clock.elapsedMicroseconds);
            }
            print(
              'agent work scenario=$scenario old_turn_builds=$oldTurnBuilds '
              'chunk_builds=${builds['_MarkdownChunk'] ?? 0} '
              'markdown_builds=${parsed.length} scroll_changes=$scrollChanges '
              'parse_replay_p50_ms=${_median(parseUs)}',
            );
            return;
          }
          // A long reply already being displayed when another packet arrives.
          if (!_fenceProbe) {
            packets.add(
              List.generate(200, (i) => '### Topic $i\n\n$_paragraph').join(),
            );
          }
          for (var i = 0; i < 30; i++) {
            await _receive(tester);
            await tester.pump(const Duration(milliseconds: 80));
          }
          for (var i = 0; i < 3; i++) {
            scroll.jumpTo(scroll.position.maxScrollExtent);
            await tester.pump(const Duration(milliseconds: 32));
          }
          if (!_fenceProbe) {
            expect(find.bySubtype<MarkdownBody>(), findsWidgets);
          }
          final times = <int>[];
          final settledMarkdown = tester
              .widgetList<MarkdownBody>(find.bySubtype<MarkdownBody>())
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
            await _receive(tester);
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
              await _receive(tester);
              await tester.pump(const Duration(milliseconds: 16));
            }
            expect(lastSweep, isNotNull);
          }
          final retained = tester
              .widgetList<MarkdownBody>(find.bySubtype<MarkdownBody>())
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
          if (!packets.finish.isCompleted) packets.finish.complete();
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
