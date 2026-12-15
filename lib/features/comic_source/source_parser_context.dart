import 'dart:async';
import 'dart:convert';

import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:venera_next/foundation/js_engine.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/foundation/operation_failure.dart';
import 'package:venera_next/network/request_scope.dart';
import 'models.dart';
import 'normalization.dart';

/// Only managed scripts wait. Parsed previews and native sources have no
/// background initializer. A replacement always gets a separate instance.
class SourceRuntimeInitialization {
  Completer<void>? _ready;

  void begin() {
    final ready = _ready = Completer<void>();
    // Init may fail without any reader. Its owner reports that failure once.
    ready.future.ignore();
  }

  void succeed() {
    final ready = _ready;
    _ready = null;
    if (ready != null && !ready.isCompleted) ready.complete();
  }

  void fail(Object error, StackTrace stack) {
    final ready = _ready;
    if (ready == null) return;
    // A late rejection cannot change what timed-out waiters received. Keep
    // its actual cause for future calls without running init again.
    if (ready.isCompleted) begin();
    _ready!.completeError(
      OperationFailure(
        message: 'Comic source initialization failed: $error',
        cause: error,
        stackTrace: stack,
        reported: true,
      ),
      stack,
    );
  }

  void retire() {
    final ready = _ready;
    if (ready != null && !ready.isCompleted) {
      ready.completeError(const RequestCancelled());
    }
  }

  /// Scheduling hint for bounded queues. They may still use a cached image
  /// after init fails. The source API delivers the failure on an actual call.
  Future<void>? get pending {
    final ready = _ready;
    if (ready == null || ready.isCompleted) return null;
    return ready.future.catchError((Object _) {});
  }

  /// A waiting caller can leave without cancelling shared initialization.
  /// After dispatch the engine still owns the complete original JS call.
  Future<void>? get beforeCall {
    final ready = _ready?.future;
    if (ready == null) return null;
    return RequestScope.current?.run(() => ready) ?? ready;
  }
}

/// A capability owns one runtime instance, including after an async boundary.
class SourceParserContext {
  SourceParserContext({
    required this.key,
    required this.name,
    required this.callbacks,
    JsSourceIdentity? identity,
  }) : identity = identity ?? _captureIdentity(key);
  final String key;
  final String name;
  final JsCallbackScope callbacks;
  final JsSourceIdentity identity;
  JsEngine get engine => identity.engine;
  final initialization = SourceRuntimeInitialization();

  static JsSourceIdentity _captureIdentity(String key) {
    final engine = JsEngine();
    return JsSourceIdentity(
      engine,
      engine.runCode(
            '__sourceRuntime.identity(ComicSource.sources[${jsonEncode(key)}])',
          )
          as String,
    );
  }

  String get sourceExpression {
    callbacks.checkActive();
    return '__sourceRuntime.require(${jsonEncode(key)}, ${jsonEncode(identity.id)})';
  }

  void checkCurrent() {
    engine.runCode('$sourceExpression != null');
  }

  dynamic _guardValue(dynamic value) {
    try {
      checkCurrent();
      return value;
    } catch (error, stack) {
      try {
        discardJsResult(value);
      } on JsResourceReleaseFailure catch (cleanup) {
        throw JsResourceReleaseFailure([
          (resource: 'source identity', error: error, stack: stack),
          ...cleanup.failures,
        ]);
      }
      rethrow;
    }
  }

  dynamic _guardResult(dynamic result) => result is Future
      ? result.then<dynamic>(_guardValue)
      : _guardValue(result);

  dynamic runCode(String code, [String? name]) {
    checkCurrent();
    return _guardResult(engine.runCode(code, name));
  }

  dynamic runOwnedCode(String code) {
    checkCurrent();
    return _guardResult(engine.runOwnedCode(code));
  }

  /// Synchronous capability contracts lend values only for conversion. An
  /// unsupported Promise result is observed and released under its runtime,
  /// while the immediate validator/selector retains its synchronous contract.
  T consumeSynchronous<T>(
    dynamic Function() evaluate,
    T Function(dynamic value) consume,
  ) {
    Object? result;
    Object? failure;
    StackTrace? failureStack;
    try {
      checkCurrent();
      result = evaluate();
      checkCurrent();
      return consume(result);
    } catch (error, stack) {
      failure = error;
      failureStack = stack;
      rethrow;
    } finally {
      final graph = [result, failure];
      try {
        discardJsResult(graph);
      } on JsResourceReleaseFailure catch (cleanup) {
        if (failure == null) rethrow;
        throw JsResourceReleaseFailure([
          (
            resource: 'synchronous source call',
            error: failure,
            stack: failureStack!,
          ),
          ...cleanup.failures,
        ]);
      } finally {
        unawaited(
          drainJsResultDescendants(graph).catchError((
            Object error,
            StackTrace stack,
          ) {
            Log.error('Synchronous source result cleanup', error, stack);
          }),
        );
      }
    }
  }

  Future<T> runCodeToCompletion<T>(
    String code, {
    required T Function(dynamic result) consume,
    String? name,
  }) async {
    final ready = initialization.beforeCall;
    if (ready != null) {
      await ready;
      RequestScope.current?.check();
    }
    checkCurrent();
    return engine.runCodeToCompletion<T>(
      code,
      consume: (value) {
        checkCurrent();
        return consume(value);
      },
      name: name,
    );
  }

  Future<T> runReadCodeToCompletion<T>(
    String code, {
    required T Function(dynamic result) consume,
    String? name,
  }) async {
    final ready = initialization.beforeCall;
    if (ready != null) await ready;
    checkCurrent();
    return engine.runReadCodeToCompletion<T>(
      code,
      consume: (value) {
        checkCurrent();
        return consume(value);
      },
      name: name,
    );
  }

  JsCallback retainCallback(JSInvokable function, {JsCallbackScope? scope}) {
    final callback = (scope ?? callbacks).retain(function);
    return (arguments, {consume}) {
      checkCurrent();
      if (consume != null) {
        return callback(
          arguments,
          consume: (value) {
            checkCurrent();
            consume(value);
          },
        );
      }
      return _guardResult(callback(arguments));
    };
  }

  bool checkExists(String index) => runCode('${_propertyPath(index)} != null');
  dynamic getValue(String index) => runCode(_propertyPath(index));
  String _propertyPath(String index) =>
      '$sourceExpression?.${index.replaceAll(RegExp(r'(?<!\?)\.'), '?.')}';

  Res<List<Comic>> parseComicListResult(dynamic value, String subDataKey) {
    final data = normalizeComicSourceStringKeyedMap(value);
    final comics = normalizeComicSourceComicList(data?["comics"], key);
    if (data == null || comics == null) {
      throw OperationFailure.message("Invalid data");
    }
    return Res(comics, subData: data[subDataKey]);
  }

  /// A retired request may still finish with a real JS or cleanup failure.
  /// Classify the actual error, never the current state of its request.
  Res<T> failureResult<T>(
    Object error,
    StackTrace stack, {
    String? category,
    String? description,
  }) {
    final reported = reportFailure(
      error,
      stack,
      category: category,
      description: description,
    );
    return Res.fromException(error, stack, reported: reported);
  }

  bool reportFailure(
    Object error,
    StackTrace stack, {
    String? category,
    String? description,
  }) {
    if (!shouldReportRequestFailure(error)) return false;
    final jsFailure = error is JSError || isJsResourceReleaseFailure(error);
    final detail = description == null ? '$error' : '$description\n$error';
    Log.error(
      category ?? (jsFailure ? 'JS Engine' : 'Network'),
      '[$key] $detail',
      stack,
    );
    return true;
  }
}
