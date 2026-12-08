import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_client.dart';
import 'package:venera_next/features/agent/agent_controller.dart';
import 'package:venera_next/features/agent/agent_http_adapter.dart';
import 'package:venera_next/features/agent/agent_models.dart';
import 'package:venera_next/features/agent/agent_page.dart';
import 'package:venera_next/features/agent/agent_store.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/network/app_dio.dart';

const _samples = 12;
final _response = utf8.encode(
  '{"choices":[{"message":{"role":"assistant","content":"好的。"},"finish_reason":"stop"}]}',
);

class _Sample {
  _Sample(this.text);
  final String text;
  final clock = Stopwatch();
  int? entered, published, bubble, wireReady, adapter, arrived, port, bytes;
}

class _ObservedAdapter extends AgentHttpAdapter {
  _ObservedAdapter(this.current);
  final _Sample Function() current;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final sample = current();
    sample.adapter ??= sample.clock.elapsedMicroseconds;
    return super.fetch(options, requestStream, cancelFuture);
  }
}

class _ObservedClient extends AgentClient {
  _ObservedClient(this.current)
    : super(dio: Dio()..httpClientAdapter = _ObservedAdapter(current));
  final _Sample Function() current;

  @override
  Future<AgentResponse> complete({
    required AgentModel model,
    required String apiKey,
    required String? thinkingId,
    required List<AgentJson> messages,
    required List<AgentJson> tools,
    required AgentRun run,
    required AgentDelta onDelta,
  }) {
    final sample = current();
    sample.wireReady ??= sample.clock.elapsedMicroseconds;
    return super.complete(
      model: model,
      apiKey: apiKey,
      thinkingId: thinkingId,
      messages: messages,
      tools: tools,
      run: run,
      onDelta: onDelta,
    );
  }
}

class _ObservedController extends AgentController {
  _ObservedController(super.store, this.current)
    : super(client: _ObservedClient(current));

  final _Sample Function() current;

  @override
  Future<void> send(
    String text, {
    List<AgentImageDraft> images = const [],
    List<AgentTextDraft> files = const [],
    AgentSendMode mode = AgentSendMode.insert,
  }) {
    final sample = current();
    sample.entered = sample.clock.elapsedMicroseconds;
    return super.send(text, images: images, files: files, mode: mode);
  }
}

AgentMessage _message(String conversation, bool user, int index, String text) =>
    AgentMessage(
      id: agentId(),
      conversationId: conversation,
      role: user ? 'user' : 'assistant',
      parts: [
        {'type': 'text', 'text': text},
      ],
      state: 'done',
      createdAt: index,
    );

typedef _Fixture = ({
  Directory root,
  HttpServer server,
  AgentController controller,
});

Future<_Fixture> _fixture(int history, _Sample Function() current) async {
  final root = await Directory.systemTemp.createTemp('agent-send-path-');
  App.dataPath = root.path;
  App.cachePath = root.path;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final sample = current();
    sample.arrived = sample.clock.elapsedMicroseconds;
    sample.port = request.connectionInfo!.remotePort;
    var length = 0;
    await for (final chunk in request) {
      length += chunk.length;
    }
    sample.bytes = length;
    request.response
      ..headers.contentType = ContentType.json
      ..contentLength = _response.length
      ..add(_response);
    await request.response.close();
  });
  final model = AgentModel(
    id: 'loopback',
    name: 'Test model',
    baseUrl: 'http://127.0.0.1:${server.port}/v1',
    model: 'loopback',
  );
  final store = await AgentStore.open(root.path);
  await store.saveSettings(AgentSettings(models: [model]), {});
  final conversation = store.createConversation(modelId: model.id);
  for (var index = 0; index < history; index++) {
    store.saveMessage(
      _message(
        conversation.id,
        index.isEven,
        index,
        List.filled(24, '历史对话内容').join(),
      ),
    );
  }
  final controller = _ObservedController(store, current);
  controller.addListener(() {
    final sample = current();
    if (controller.messages.any(
      (message) => message.role == 'user' && message.text == sample.text,
    )) {
      sample.published ??= sample.clock.elapsedMicroseconds;
    }
  });
  return (root: root, server: server, controller: controller);
}

String _medianMs(Iterable<int> values) {
  final sorted = values.toList()..sort();
  return (sorted[sorted.length ~/ 2] / 1000).toStringAsFixed(3);
}

void _report(String mode, int history, List<_Sample> samples) {
  String med(int Function(_Sample) read) => _medianMs(samples.map(read));
  print(
    'agent send mode=$mode history=$history '
    'ports=${samples.map((s) => s.port).toSet().length} '
    'input_ms=${med((s) => s.entered!)} '
    'publish_ms=${med((s) => s.published!)} '
    'bubble_ms=${mode == 'widget' ? med((s) => s.bubble!) : '-'} '
    'wire_ms=${med((s) => s.wireReady! - s.published!)} '
    'serialize_ms=${med((s) => s.adapter! - s.wireReady!)} '
    'transport_ms=${med((s) => s.arrived! - s.adapter!)} '
    'arrive_ms=${med((s) => s.arrived!)} '
    'payload_kb=${med((s) => s.bytes!)}',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(rhttp.Rhttp.init);
  Object? previousProxy;
  setUp(() {
    previousProxy = appdata.settings['proxy'];
    appdata.settings['proxy'] = 'direct';
  });
  tearDown(() => appdata.settings['proxy'] = previousProxy);

  test('Agent standalone conversation and message persistence', () async {
    final root = await Directory.systemTemp.createTemp('agent-send-store-');
    final store = await AgentStore.open(root.path);
    try {
      final conversation = store.createConversation();
      final headers = <int>[], messages = <int>[];
      for (var index = -3; index < 30; index++) {
        final user = _message(conversation.id, true, index, '测试 $index');
        final clock = Stopwatch()..start();
        store.saveConversation(conversation);
        final savedHeader = clock.elapsedMicroseconds;
        store.saveMessageWithAttachments(user);
        if (index >= 0) {
          headers.add(savedHeader);
          messages.add(clock.elapsedMicroseconds - savedHeader);
        }
      }
      print(
        'agent send store standalone_conversation_ms=${_medianMs(headers)} '
        'standalone_message_ms=${_medianMs(messages)}',
      );
    } finally {
      store.close();
      await root.delete(recursive: true);
    }
  });

  for (final history in [0, 80]) {
    test(
      'Agent controller and real loopback with $history previous messages',
      () async {
        var active = _Sample('');
        final fixture = await _fixture(history, () => active);
        final samples = <_Sample>[];
        try {
          for (var index = -3; index < _samples; index++) {
            active = _Sample('测试发送第 ${index + 4} 条');
            active.clock.start();
            await fixture.controller
                .send(active.text)
                .timeout(const Duration(seconds: 8));
            expect(fixture.controller.error, isNull);
            expect(active.arrived, isNotNull);
            if (index >= 0) samples.add(active);
          }
          _report('controller', history, samples);
        } finally {
          fixture.controller.dispose();
          await fixture.server.close(force: true);
          await fixture.root.delete(recursive: true);
        }
      },
    );
  }

  testWidgets('Agent tap shows the user bubble and sends HTTP', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(400, 900);
    addTearDown(tester.view.reset);
    var active = _Sample('');
    final fixture = (await tester.runAsync(() => _fixture(0, () => active)))!;
    addTearDown(
      () => tester.runAsync(() async {
        await fixture.server.close(force: true);
        await fixture.root.delete(recursive: true);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        localizationsDelegates: const [MobileUiLocalizations.delegate],
        home: AgentPage(controller: fixture.controller),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('agent-input'));
    final send = find.byKey(const ValueKey('agent-send'));
    final list = find.byKey(const ValueKey('agent-messages'));
    final samples = <_Sample>[];
    for (var index = -3; index < _samples; index++) {
      active = _Sample('测试发送第 ${index + 4} 条');
      await tester.enterText(input, active.text);
      await tester.pump();
      active.clock.start();
      await tester.tap(send);
      await tester.pump();
      active.bubble = active.clock.elapsedMicroseconds;
      expect(
        find.descendant(of: list, matching: find.text(active.text)),
        findsOneWidget,
      );
      while (active.arrived == null || fixture.controller.busy) {
        if (active.clock.elapsed > const Duration(seconds: 8)) {
          fail(
            'Agent turn timed out, adapter=${active.adapter}, '
            'arrived=${active.arrived}, error=${fixture.controller.error}',
          );
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(fixture.controller.error, isNull);
      await tester.pumpAndSettle();
      if (index >= 0) samples.add(active);
    }
    await tester.pumpWidget(const SizedBox());
    _report('widget', 0, samples);
  });
}
