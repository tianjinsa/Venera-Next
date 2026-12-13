import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_qjs/flutter_qjs.dart' show JSError;
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/features/comic_source/source_images_parser.dart';
import 'package:venera_next/features/comic_source/source_parser_context.dart';
import 'package:venera_next/features/local_comics/import_export/comic_directory_copy.dart';
import 'package:venera_next/features/local_comics/local.dart';
import 'package:venera_next/features/reader/chapter_loader.dart';
import 'package:venera_next/features/reader/history_writer.dart';
import 'package:venera_next/features/reader/waterfall_controller.dart';
import 'package:venera_next/features/reader/waterfall_flow.dart';
import 'package:venera_next/foundation/app.dart';
import 'package:venera_next/foundation/comic_type.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/foundation/js_engine.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/operation_failure.dart';
import 'package:venera_next/foundation/persistence_failure.dart';
import 'package:venera_next/foundation/res.dart';
import 'package:venera_next/network/cloudflare.dart';
import 'package:venera_next/network/owned_dio_client.dart';
import 'package:venera_next/network/request_scope.dart';

const _key = 'local_chapter_test';
final _type = ComicType.fromKey(_key);
const _chapters = ComicChapters({'first': 'First', 'second': 'Second'});

class _FallbackChapterAdapter implements HttpClientAdapter {
  final primaryStarted = Completer<void>();
  final fallbackStarted = Completer<void>();
  final fallbackResponse = Completer<ResponseBody>();
  final requests = <RequestOptions>[];
  var closed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    if (options.path.endsWith('/primary')) {
      primaryStarted.complete();
      return cancelFuture!.then((_) => throw options.cancelToken!.cancelError!);
    }
    fallbackStarted.complete();
    return fallbackResponse.future;
  }

  @override
  void close({bool force = false}) => closed = true;
}

ComicSource source(LoadComicPagesFunc load) => ComicSource(
  'Test',
  _key,
  null,
  null,
  null,
  null,
  const [],
  null,
  null,
  null,
  null,
  load,
  null,
  null,
  '',
  '',
  '1.0.0',
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  false,
  false,
  null,
  null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var nativeAvailable = true;
  try {
    if (Platform.isWindows) {
      final path = Directory('build/windows/x64/runner/Release').absolute.path;
      DynamicLibrary.open('$path/flutter_windows.dll');
      DynamicLibrary.open('$path/flutter_qjs_plugin.dll');
    } else {
      DynamicLibrary.open(
        Platform.isLinux
            ? 'libflutter_qjs_plugin.so'
            : 'flutter_qjs.framework/flutter_qjs',
      );
    }
  } catch (_) {
    nativeAvailable = false;
  }
  late Directory temporary;
  late String root;
  late LocalManager manager;
  var onlineCalls = 0;
  setUp(() async {
    temporary = Directory.systemTemp.createTempSync('venera-chapter-loader-');
    root = temporary.path;
    App.dataPath = root;
    App.cachePath = root;
    Log.isMuted = true;
    LocalManager.current?.dispose();
    LocalManager(initializeSources: () async {});
    manager = LocalManager();
    await manager.init();
    onlineCalls = 0;
    ComicSourceManager().add(
      source((id, ep) async {
        onlineCalls++;
        return Res(['https://example.invalid/${ep!}.jpg']);
      }),
    );
  });
  tearDown(() {
    ComicSourceManager().remove(_key);
    LocalManager.current?.dispose();
    Log.isMuted = false;
    temporary.deleteSync(recursive: true);
  });

  Future<void> add({bool local = false, bool writeImage = true}) async {
    final directory = Directory('${manager.path}/book/first');
    directory.createSync(recursive: true);
    if (writeImage) File('${directory.path}/1.jpg').writeAsBytesSync([1]);
    await manager.add(
      LocalComic(
        id: 'book',
        title: 'Book',
        subtitle: '',
        tags: const [],
        directory: 'book',
        chapters: _chapters,
        cover: '',
        comicType: local ? ComicType.local : _type,
        downloadedChapters: ['first'],
        createdAt: DateTime(2026),
      ),
    );
  }

  Future<List<String>> load({
    RequestScope? scope,
    bool local = false,
    int chapter = 1,
    ComicChapters chapters = _chapters,
    void Function()? onOnlineFallback,
  }) => loadReaderChapterImages(
    scope: scope,
    comicId: 'book',
    type: local ? ComicType.local : _type,
    chapter: chapter,
    chapters: chapters,
    onOnlineFallback: onOnlineFallback,
  );

  test('cancelled owner never starts a source request', () async {
    final scope = RequestScope()..cancel();
    await expectLater(load(scope: scope), throwsA(isA<RequestCancelled>()));
    expect(onlineCalls, 0);
    scope.dispose();
  });

  test('a missing source exposes a structured unsupported result', () async {
    ComicSourceManager().remove(_key);
    await expectLater(
      load(),
      throwsA(
        isA<OperationFailure>()
            .having((error) => error.kind, 'kind', FailureKind.unsupported)
            .having((error) => error.stackTrace, 'stack', isNotNull),
      ),
    );
    expect(onlineCalls, 0);
  });

  test('cancellation waits for source and suppresses late recovery', () async {
    await add(writeImage: false);
    final response = Completer<Res<List<String>>>();
    final started = Completer<RequestScope>();
    ComicSourceManager().remove(_key);
    ComicSourceManager().add(
      source((id, ep) {
        started.complete(RequestScope.current!);
        return response.future;
      }),
    );
    final owner = RequestScope();
    var notified = false;
    final pending = load(scope: owner, onOnlineFallback: () => notified = true);
    var settled = false;
    final expectation = expectLater(
      pending,
      throwsA(isA<RequestCancelled>()),
    ).then((_) => settled = true);
    final child = await started.future;
    owner.cancel();
    await pumpEventQueue();
    expect(settled, false);
    expect(child.cancelToken.isCancelled, true);
    response.complete(Res(['https://example.invalid/late.jpg']));
    await expectation;
    expect(notified, false);
    owner.dispose();
  });

  test('one owner cancellation leaves another chapter request alive', () async {
    final responses = <Completer<Res<List<String>>>>[];
    ComicSourceManager().remove(_key);
    ComicSourceManager().add(
      source((id, ep) {
        final response = Completer<Res<List<String>>>();
        responses.add(response);
        return response.future;
      }),
    );
    final first = RequestScope();
    final second = RequestScope();
    final cancelled = expectLater(
      load(scope: first),
      throwsA(isA<RequestCancelled>()),
    );
    final remaining = load(scope: second);
    expect(responses.length, 2);
    first.cancel();
    responses[1].complete(Res(['second.jpg']));
    expect(await remaining, ['second.jpg']);
    responses[0].complete(Res(['first.jpg']));
    await cancelled;
    first.dispose();
    second.dispose();
  });

  final stack = StackTrace.fromString('original chapter source stack');
  final options = RequestOptions(path: 'https://fixture.invalid/chapter');
  final http = DioException.badResponse(
    statusCode: 400,
    requestOptions: options,
    response: Response<void>(requestOptions: options, statusCode: 400),
  );
  final js = JSError(
    'Error: Reading page failed (HTTP 400)',
    'original JS stack',
  );
  DioCleanupFailure cleanup(Object cause) => DioCleanupFailure(
    [(error: StateError('transport release'), stack: stack)],
    cause: cause,
    stackTrace: stack,
  );

  Future<void> checkFailure(
    Object failure, {
    required bool cancelled,
    bool read = false,
  }) async {
    final response = Completer<Res<List<String>>>();
    ComicSourceManager().remove(_key);
    ComicSourceManager().add(source((id, ep) => response.future));
    final owner = RequestScope();
    addTearDown(owner.dispose);
    final checked = load(scope: owner).then<void>(
      (_) => fail('unexpected success'),
      onError: (Object error, StackTrace actualStack) {
        if (cancelled && read) {
          expect(error, isA<RequestCancelled>());
        } else {
          expect(error, same(failure));
          expect(actualStack, same(stack));
        }
      },
    );
    if (cancelled) owner.cancel();
    response.complete(Res.fromException(failure, stack));
    await checked;
  }

  for (final cancelled in [false, true]) {
    for (final entry in <String, Object>{
      'HTTP 400': http,
      'StateError': StateError('late source cause'),
      'JSError': js,
      'nested HTTP error': DioException(
        requestOptions: options,
        error: OperationFailure(message: 'source', cause: js),
      ),
      'string': 'Connection reset by peer',
      'argument': ArgumentError('source argument'),
      'format': const FormatException('source format'),
      'unsupported': UnsupportedError('source capability'),
    }.entries) {
      test(
        'source read ${entry.key}; cancelled=$cancelled',
        () => checkFailure(entry.value, cancelled: cancelled, read: true),
      );
    }
  }

  for (final entry in <String, Object>{
    'file write': const FileSystemException('local write failed'),
    'unknown': Exception('unknown failure'),
    'cyclic HTTP error': CloudflareException('https://fixture.invalid/chapter'),
    'JS release': JsResourceReleaseFailure([
      (resource: 'chapter result', error: StateError('release'), stack: stack),
    ]),
    'HTTP cleanup after HTTP': cleanup(http),
    'HTTP cleanup after JS': cleanup(js),
    'HTTP wrapping cleanup': DioException(
      requestOptions: options,
      error: cleanup(js),
    ),
    'persistence': PersistenceFailure(
      commitState: PersistenceCommitState.unknown,
      cause: StateError('write'),
      stackTrace: stack,
    ),
    'progress': ReaderProgressFailure([
      ReaderProgressWriteFailure(
        revision: 1,
        cause: StateError('progress'),
        stackTrace: stack,
      ),
    ]),
    'copy cleanup': ComicDirectoryCopyFailure(
      sourcePath: 'source',
      outputPath: 'target',
      cause: StateError('copy'),
      stackTrace: stack,
      cleanupError: StateError('release'),
    ),
  }.entries) {
    test(
      'cancelled source retains ${entry.key}',
      () => checkFailure(entry.value, cancelled: true),
    );
  }

  test(
    'uncancelled cleanup retains the failure and its stack',
    () => checkFailure(cleanup(js), cancelled: false),
  );

  test(
    'legacy server error respects the original cancellation reason',
    () async {
      final response = Completer<Res<List<String>>>();
      ComicSourceManager().remove(_key);
      ComicSourceManager().add(source((id, ep) => response.future));
      final owner = RequestScope();
      addTearDown(owner.dispose);
      final reason = TimeoutException('original request deadline');
      final checked = expectLater(load(scope: owner), throwsA(same(reason)));
      owner.cancel(reason);
      response.complete(const Res.error('HTTP 400'));
      await checked;
    },
  );

  test('late HTTP diagnostics keep the original error and stack', () async {
    Log.isMuted = false;
    try {
      await checkFailure(js, cancelled: true, read: true);
      final log = Log.logs.last;
      expect(log.title, 'Cancelled chapter read');
      expect(log.content, contains('HTTP 400'));
      expect(log.content, contains(stack.toString()));
    } finally {
      Log.isMuted = true;
    }
  });

  test(
    'downloaded chapter remains readable after reopening the database',
    () async {
      await add();
      final before = await load();
      LocalManager.current?.dispose();
      LocalManager(initializeSources: () async {});
      manager = LocalManager();
      await manager.init();
      expect(await load(), before);
      expect(onlineCalls, 0);
    },
  );

  test(
    'uses stable chapter ID when source and download order differ',
    () async {
      await add();
      final images = await load(
        chapter: 2,
        chapters: const ComicChapters({'second': 'Second', 'first': 'First'}),
      );
      expect(images.single, endsWith('first${Platform.pathSeparator}1.jpg'));
      expect(onlineCalls, 0);
      expect(manager.find('book', _type)!.chapters!.ids, ['first', 'second']);
    },
  );

  test(
    'missing chapter after restart falls back online without deleting records',
    () async {
      await add();
      Directory('${manager.path}/book/first').deleteSync(recursive: true);
      LocalManager.current?.dispose();
      LocalManager(initializeSources: () async {});
      manager = LocalManager();
      await manager.init();
      var notified = 0;
      expect(await load(onOnlineFallback: () => notified++), [
        'https://example.invalid/first.jpg',
      ]);
      expect(onlineCalls, 1);
      expect(notified, 1);
      expect(manager.find('book', _type)!.downloadedChapters, ['first']);
      expect(Directory('${manager.path}/book/first').existsSync(), false);
    },
  );

  test('empty downloaded chapter can recover online', () async {
    await add(writeImage: false);
    expect(await load(), ['https://example.invalid/first.jpg']);
    expect(onlineCalls, 1);
  });

  test(
    'online recovery errors are reported and keep download records',
    () async {
      await add(writeImage: false);
      ComicSourceManager().remove(_key);
      ComicSourceManager().add(
        source((id, ep) async => const Res.error('offline')),
      );
      var notified = false;
      await expectLater(
        load(onOnlineFallback: () => notified = true),
        throwsA(
          isA<OperationFailure>().having(
            (error) => error.message,
            'message',
            'offline',
          ),
        ),
      );
      expect(notified, false);
      expect(manager.find('book', _type)!.downloadedChapters, ['first']);
    },
  );

  test(
    'local imports show a repairable error without creating empty directories',
    () async {
      await add(local: true);
      final missing = Directory('${manager.path}/book/first');
      missing.deleteSync(recursive: true);
      await expectLater(
        load(local: true),
        throwsA(isA<LocalComicFilesUnavailable>()),
      );
      expect(missing.existsSync(), false);
      expect(onlineCalls, 0);
      expect(manager.find('book', ComicType.local), isNotNull);
    },
  );

  WaterfallController waterfall(ImageWork work) {
    final controller =
        WaterfallController(
          maxChapter: 2,
          imageWork: work,
          load: (chapter, scope) => load(chapter: chapter, scope: scope),
          chapterId: (chapter) => _chapters.ids.elementAt(chapter - 1),
          onChanged: () {},
          onPreviousError: (_, _) => fail('unexpected UI error'),
        )..initialize(
          WaterfallChapterSegment(
            chapter: 1,
            eid: 'first',
            images: ['first-page'],
          ),
        );
    addTearDown(controller.dispose);
    return controller;
  }

  void registerChapter(JsEngine engine) {
    final callbacks = JsCallbackScope(engine: engine);
    addTearDown(callbacks.dispose);
    final parser = SourceImagesParser(
      SourceParserContext(
        key: _key,
        name: 'Chapter completion test',
        callbacks: callbacks,
        identity: JsSourceIdentity(
          engine,
          engine.runCode('__sourceRuntime.identity(ComicSource.sources.$_key)')
              as String,
        ),
      ),
    );
    ComicSourceManager().remove(_key);
    ComicSourceManager().add(source(parser.parseLoadComicPagesFunc()!));
  }

  test(
    'HTTP cleanup after JS reaches exit preparation with its own diagnostics',
    () async {
      final response = Completer<Res<List<String>>>();
      ComicSourceManager().remove(_key);
      ComicSourceManager().add(source((id, ep) => response.future));
      final failure = cleanup(js);
      final work = ImageWork();
      final controller = waterfall(work);
      final loading = controller.ensureAfter(current: 1, threshold: 1);
      final checked = expectLater(
        work.prepareForExit(),
        throwsA(
          isA<ImageWorkFailure>().having((error) => error.failures, 'cleanup', [
            (error: failure, stack: stack),
          ]),
        ),
      );
      await loading;
      response.complete(Res.fromException(failure, stack));
      await checked;
      expect(controller.flow.lastChapter, 1);
    },
  );

  for (final rejection in [
    null,
    '"Connection reset by peer"',
    'new Error("Reading page failed (HTTP 400)")',
    'new RangeError("Invalid argument(s): 1")',
  ]) {
    test(
      'waterfall exit joins production chapter JS Promise; rejection=$rejection',
      () async {
        App.version = 'test';
        App.isInitialized = false;
        JsEngine.cacheJsInit(await File('assets/init.js').readAsBytes());
        final engine = JsEngine();
        await engine.init();
        addTearDown(engine.closeAndWait);
        engine.runCode('''
        void (globalThis.nativeChapterCalls = 0);
        void (ComicSource.sources.$_key = {comic: {
          loadEp: (id, episode) => {
            ++nativeChapterCalls;
            return new Promise((resolve, reject) => {
              globalThis.finishNativeChapter = resolve;
              globalThis.failNativeChapter = reject;
            });
          }
        }});
      ''');
        registerChapter(engine);
        final work = ImageWork();
        final controller = waterfall(work);
        final loading = controller.ensureAfter(current: 1, threshold: 1);
        expect(engine.runCode('nativeChapterCalls'), 1);
        var prepared = false;
        final preparation = work.prepareForExit();
        final checked = preparation.then((release) {
          prepared = true;
          release();
        });
        await loading;
        await pumpEventQueue();
        expect(prepared, false);
        engine.runCode(
          rejection != null
              ? 'void failNativeChapter($rejection)'
              : 'void finishNativeChapter({images: ["late-native-page"], extra: () => 1})',
        );
        await checked;
        expect(engine.runCode('nativeChapterCalls'), 1);
        expect(controller.flow.lastChapter, 1);
        expect(controller.afterError, isNull);
        expect(engine.debugOwnedReferenceCount, 0);
      },
      skip: !nativeAvailable ? 'QuickJS native library unavailable' : false,
    );
  }

  test(
    'waterfall exit joins a cancelled primary HTTP call and a late JS fallback error',
    () async {
      App.version = 'test';
      App.isInitialized = false;
      final adapter = _FallbackChapterAdapter();
      final engine = JsEngine.create(
        createHttpClient: () =>
            Dio(BaseOptions(validateStatus: (_) => true))
              ..httpClientAdapter = adapter,
        loadInitScript: () => File('assets/init.js').readAsBytes(),
      );
      await engine.init();
      addTearDown(() async {
        await engine.closeAndWait();
        expect(adapter.closed, isTrue);
      });
      engine.runCode('''
        void (globalThis.nativeChapterCalls = 0);
        void (ComicSource.sources.$_key = {comic: {
          loadEp: async (id, episode) => {
            ++nativeChapterCalls;
            try {
              await Network.get("https://fixture.invalid/primary");
            } catch (_) {
              const fallback = await Network.get("https://fixture.invalid/fallback");
              throw new Error("Reading page failed (HTTP " + fallback.status + ")");
            }
            return {images: ["unexpected-page"]};
          }
        }});
      ''');
      registerChapter(engine);
      final work = ImageWork();
      final controller = waterfall(work);
      try {
        final loading = controller.ensureAfter(current: 1, threshold: 1);
        await adapter.primaryStarted.future;
        var prepared = false;
        final checked = work.prepareForExit().then((release) {
          prepared = true;
          release();
        });
        await loading;
        await adapter.fallbackStarted.future;
        expect(adapter.requests.first.cancelToken!.isCancelled, true);
        expect(prepared, false);
        Log.isMuted = false;
        adapter.fallbackResponse.complete(
          ResponseBody.fromString('{"error":"bad_request"}', 400),
        );
        await checked;
        expect(engine.runCode('nativeChapterCalls'), 1);
        final log = Log.logs.lastWhere(
          (log) => log.title == 'Cancelled chapter read',
        );
        expect(log.content, contains('Reading page failed (HTTP 400)'));
        expect(adapter.requests.map((request) => request.path), [
          'https://fixture.invalid/primary',
          'https://fixture.invalid/fallback',
        ]);
        expect(controller.flow.lastChapter, 1);
        expect(controller.afterError, isNull);
        expect(engine.debugOwnedReferenceCount, 0);
      } finally {
        Log.isMuted = true;
        if (!adapter.fallbackResponse.isCompleted) {
          adapter.fallbackResponse.complete(ResponseBody.fromString('', 400));
        }
      }
    },
    skip: !nativeAvailable ? 'QuickJS native library unavailable' : false,
  );
}
