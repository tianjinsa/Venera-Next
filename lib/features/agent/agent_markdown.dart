import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:markdown/markdown.dart' as md;
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/java.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/rust.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/re_highlight.dart';

import 'agent_text_view.dart';

typedef AgentPartKey = (String conversation, String message, int part);
typedef AgentToken = (String? scope, String text);
typedef AgentCodeParagraph = ({String text, List<AgentToken> tokens});

/// Only immutable-by-convention content crosses isolates. Theme, selection,
/// callbacks, recognizers and the horizontal scroll position stay in the view.
class AgentMarkdownChunk {
  AgentMarkdownChunk(this.source, this.nodes, this.code);
  final String source;
  final List<md.Node> nodes;
  final Map<md.Element, List<AgentCodeParagraph>> code;
}

typedef AgentDocument = List<AgentMarkdownChunk>;

class _Tokens implements HighlightRenderer {
  final spans = <AgentToken>[];
  final _scopes = <String?>[];

  @override
  void openNode(DataNode node) => _scopes.add(node.scope);
  @override
  void closeNode(DataNode node) => _scopes.removeLast();
  @override
  void addText(String text) => spans.add((_scopes.lastOrNull, text));
}

String? agentCodeLanguage(md.Element pre) {
  final child = pre.children?.firstOrNull;
  final marker = child is md.Element ? child.attributes['class'] : null;
  return marker != null && marker.startsWith('language-')
      ? marker.substring('language-'.length)
      : null;
}

String agentCodeText(md.Element pre) {
  final text = pre.textContent;
  return text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
}

/// Lives in the worker. Completed Markdown chunks and code paragraphs remain
/// reusable as the open fence or last paragraph grows.
class AgentMarkdownParser {
  final _highlighter = Highlight();
  bool _allLanguages = false;

  // Reading builtinAllLanguages constructs every grammar. Load common probes
  // lazily on cold entry and retain the full registry for aliases and others.
  bool _supports(String language) {
    if (_highlighter.getLanguage(language) != null) return true;
    if (_allLanguages) return false;
    final mode = switch (language) {
      'bash' => langBash,
      'cpp' => langCpp,
      'dart' => langDart,
      'java' => langJava,
      'javascript' => langJavascript,
      'json' => langJson,
      'python' => langPython,
      'rust' => langRust,
      'typescript' => langTypescript,
      _ => null,
    };
    if (mode != null) {
      _highlighter.registerLanguage(language, mode);
      return true;
    }
    _highlighter.registerLanguages(builtinAllLanguages);
    _allLanguages = true;
    return _highlighter.getLanguage(language) != null;
  }

  final _paragraphs = <(String, String), List<AgentToken>>{};
  final _chunks = <String, AgentMarkdownChunk>{};
  final _chunker = AgentMarkdownChunker();

  List<AgentToken> _highlight(String? label, String text) {
    final language = switch (label?.toLowerCase()) {
      'shell' => 'bash',
      'c++' => 'cpp',
      final value => value,
    };
    if (language == null || text.length > 8192 || !_supports(language)) {
      return const [];
    }
    final key = (language, text);
    final cached = _paragraphs.remove(key);
    if (cached != null) return _paragraphs[key] = cached;
    final renderer = _Tokens();
    try {
      _highlighter.highlight(code: text, language: language).render(renderer);
    } catch (_) {
      // An incomplete or invalid grammar must never hide the source.
      return const [];
    }
    if (_paragraphs.length >= 96) _paragraphs.remove(_paragraphs.keys.first);
    return _paragraphs[key] = renderer.spans;
  }

  List<AgentCodeParagraph> _code(md.Element pre) {
    final text = agentCodeText(pre);
    final language = agentCodeLanguage(pre);
    final result = <AgentCodeParagraph>[];
    var start = 0;
    while (true) {
      final newline = text.indexOf('\n', (start + 768).clamp(0, text.length));
      final end = newline < 0 ? text.length : newline;
      final slice = text.substring(start, end);
      result.add((text: slice, tokens: _highlight(language, slice)));
      if (newline < 0) return result;
      start = end + 1;
    }
  }

  AgentMarkdownChunk _parse(String source) {
    final cached = _chunks.remove(source);
    if (cached != null) return _chunks[source] = cached;
    final nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parseLines(const LineSplitter().convert(source));
    final code = <md.Element, List<AgentCodeParagraph>>{};
    void visit(List<md.Node> children) {
      for (final node in children.whereType<md.Element>()) {
        if (node.tag == 'pre') {
          code[node] = _code(node);
        } else if (node.children case final nested?) {
          visit(nested);
        }
      }
    }

    visit(nodes);
    final result = AgentMarkdownChunk(source, nodes, code);
    if (source.length <= 4096) {
      if (_chunks.length >= 32) _chunks.remove(_chunks.keys.first);
      _chunks[source] = result;
    }
    return result;
  }

  AgentDocument parse(String source) =>
      _chunker.split(source).map(_parse).toList();
}

AgentDocument _plain(String text) => [
  AgentMarkdownChunk(text, [md.Element.text('p', text)], const {}),
];

void _worker(SendPort output) {
  final input = ReceivePort();
  final parser = AgentMarkdownParser();
  output.send(input.sendPort);
  input.listen((message) {
    final text = message as String;
    try {
      output.send(parser.parse(text));
    } catch (_) {
      output.send(_plain(text));
    }
  });
}

typedef _Snapshot = ({String source, AgentDocument document});

/// The cache is scoped to the controller, not a route. Keep only the latest
/// version of each part, and bound both entry count and retained input.
class AgentMarkdownCache {
  static final _owners = Expando<AgentMarkdownCache>();
  static AgentMarkdownCache of(Object owner) =>
      _owners[owner] ??= AgentMarkdownCache();

  final _entries = <AgentPartKey, _Snapshot>{};
  int _units = 0;

  AgentDocument? lookup(AgentPartKey key, String source) {
    final hit = _entries[key];
    if (hit == null || hit.source != source) return null;
    _entries.remove(key);
    _entries[key] = hit;
    return hit.document;
  }

  void store(AgentPartKey key, String source, AgentDocument document) {
    _units -= _entries.remove(key)?.source.length ?? 0;
    if (source.length > 256 * 1024) return;
    _entries[key] = (source: source, document: document);
    _units += source.length;
    while (_entries.length > 96 || _units > 256 * 1024) {
      _units -= _entries.remove(_entries.keys.first)!.source.length;
    }
  }
}

class _Request {
  _Request(this.owner, this.key, this.text, this.ready, this.live);
  final bool live;
  final Object owner;
  final AgentPartKey key;
  final String text;
  final void Function(AgentDocument) ready;
}

/// One receiver per visible chat. Never enqueue the entire conversation or
/// post every streaming delta to an isolate mailbox. Only the current request
/// is sent. Queued versions for a mounted part replace one another in place.
class AgentMarkdownQueue {
  AgentMarkdownQueue(this.cache, {this.frameBatched = false});
  final bool frameBatched;
  bool restoring = false;

  // Only mounted history parts count. A speculative preload can be superseded
  // or never reach the viewport, and must never hold up tab entry.
  final _pendingLayout = <Object>{};
  bool get hasPendingLayout => _pendingLayout.isNotEmpty;

  void setLayoutPending(Object owner, bool pending) {
    if (pending) {
      _pendingLayout.add(owner);
    } else {
      _pendingLayout.remove(owner);
    }
  }

  factory AgentMarkdownQueue.create(AgentMarkdownCache cache) =>
      factoryForTesting?.call(cache) ??
      AgentMarkdownQueue(cache, frameBatched: true);

  /// Virtual-time animation tests can inject a deterministic renderer.
  @visibleForTesting
  static AgentMarkdownQueue Function(AgentMarkdownCache cache)?
  factoryForTesting;

  final AgentMarkdownCache cache;
  final _waiting = LinkedHashMap<Object, _Request>.identity();
  _Request? _running;
  ReceivePort? _output;
  SendPort? _input;
  Isolate? _isolate;
  bool _disposed = false;

  final _deliveries =
      LinkedHashMap<Object, (_Request, AgentDocument)>.identity();
  bool _framePending = false;

  // Layout of cached Markdown is still UI work. Bound both cold deliveries
  // and warm cache hits, keeping the bottom-up request order of the sliver.
  void _flushNextFrame() {
    if (_framePending || _deliveries.isEmpty) return;
    _framePending = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _framePending = false;
      if (_disposed) return;
      for (var i = 0; i < 2 && _deliveries.isNotEmpty; i++) {
        final (job, document) = _deliveries.remove(_deliveries.keys.first)!;
        job.ready(document);
      }
      _flushNextFrame();
    });
  }

  void cancel(Object owner) {
    _pendingLayout.remove(owner);
    _deliveries.remove(owner);
    _waiting.remove(owner);
    if (identical(_priority, owner)) _priority = null;
    if (identical(_running?.owner, owner)) _running = null;
  }

  AgentDocument? request(
    Object owner,
    AgentPartKey key,
    String text,
    void Function(AgentDocument) ready, {
    required bool live,
  }) {
    cancel(owner);
    final hit = cache.lookup(key, text);
    if (_disposed) return null;
    final job = _Request(owner, key, text, ready, live);
    if (hit != null) {
      if (!frameBatched || live || restoring) return hit;
      _deliveries[owner] = (job, hit);
      _flushNextFrame();
      return null;
    }
    if (_running?.key == key && _running?.text == text) {
      _running = job;
      if (live) _priority = owner;
      return null;
    }
    _waiting.removeWhere(
      (_, pending) => pending.key == key && pending.text == text,
    );
    _waiting[owner] = job;
    if (live) _priority = owner;
    if (_output == null) {
      unawaited(_start());
    } else {
      _send();
    }
    return null;
  }

  Object? _priority;
  bool _busy = false;

  Future<void> _start() async {
    final output = _output = ReceivePort();
    output.listen((event) {
      if (_disposed) return;
      if (event is SendPort) {
        _input = event;
      } else if (event is AgentDocument) {
        _busy = false;
        final request = _running;
        _running = null;
        if (request != null) {
          cache.store(request.key, request.text, event);
          if (frameBatched && !request.live) {
            _deliveries[request.owner] = (request, event);
            _flushNextFrame();
          } else {
            request.ready(event);
          }
        }
      } else {
        _failed();
        return;
      }
      _send();
    });
    try {
      final worker = await Isolate.spawn(
        _worker,
        output.sendPort,
        onExit: output.sendPort,
        onError: output.sendPort,
        debugName: 'Agent Markdown',
      );
      if (_disposed) {
        worker.kill(priority: Isolate.immediate);
      } else {
        _isolate = worker;
      }
    } catch (_) {
      if (!_disposed) _failed();
    }
  }

  void _send() {
    if (_busy || _input == null || _waiting.isEmpty) return;
    final owner = _waiting.containsKey(_priority)
        ? _priority
        : _waiting.keys.first;
    _priority = null;
    _running = _waiting.remove(owner)!;
    _busy = true;
    _input!.send(_running!.text);
  }

  void _failed() {
    final pending = [?_running, ..._waiting.values];
    _stop();
    for (final job in pending) {
      job.ready(_plain(job.text));
    }
  }

  void _stop() {
    _output?.close();
    _output = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _input = null;
    _busy = false;
    _running = null;
    _priority = null;
    _waiting.clear();
  }

  void dispose() {
    _disposed = true;
    _pendingLayout.clear();
    _deliveries.clear();
    _stop();
  }
}
