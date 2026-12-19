import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/reader/image_precache.dart';
import 'package:venera_next/foundation/image_work.dart';
import 'package:venera_next/foundation/reader_diagnostics.dart';
import 'package:venera_next/foundation/image_provider/base_image_provider.dart';
import 'package:venera_next/foundation/image_provider/image_provider_lifecycle.dart';
import 'package:venera_next/foundation/image_provider/reader_image.dart';
import 'package:venera_next/network/image_stream.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
);

class _Provider extends ReaderImageProvider {
  _Provider(String key, this.read, {this.decoder})
    : super(key, null, 'comic', 'chapter', 1);
  final Future<Uint8List> Function(void Function() checkStop) read;
  final ImageDecoderCallback? decoder;
  int loads = 0;
  @override
  Future<Uint8List> load(chunkEvents, checkStop) {
    loads++;
    return read(checkStop);
  }

  @override
  ImageStreamCompleter loadImage(
    ReaderImageProvider key,
    ImageDecoderCallback decode,
  ) => super.loadImage(key, decoder ?? decode);
}

class _Frame implements ui.FrameInfo {
  _Frame(this.image);
  @override
  final ui.Image image;
  @override
  Duration get duration => const Duration(milliseconds: 10);
}

class _Codec implements ui.Codec {
  _Codec(this.frame);
  final Future<ui.FrameInfo> frame;
  int reads = 0;
  int disposals = 0;
  @override
  int get frameCount => 1;
  @override
  int get repetitionCount => 0;
  @override
  Future<ui.FrameInfo> getNextFrame() {
    reads++;
    return frame;
  }

  @override
  void dispose() => disposals++;
}

Future<ui.Image> _image() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xff00ff00), ui.BlendMode.src);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(1, 1);
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var nextProvider = 0;
  final owners = <ReaderImagePrecache>[];
  final sessions = <ImageWork>[];
  final releasePending = <void Function()>[];

  Future<void> frame() async {
    SchedulerBinding.instance.handleBeginFrame(Duration.zero);
    SchedulerBinding.instance.handleDrawFrame();
    await pumpEventQueue();
  }

  ImageWork work() {
    final result = ImageWork();
    sessions.add(result);
    return result;
  }

  ReaderImagePrecache owner(ImageWork session, {int concurrent = 1}) {
    final result = ReaderImagePrecache(
      work: session,
      maximumConcurrent: concurrent,
    );
    owners.add(result);
    return result;
  }

  _Provider provider(
    Future<Uint8List> Function(void Function()) read, {
    ImageDecoderCallback? decoder,
  }) => _Provider('prefetch-${nextProvider++}', read, decoder: decoder);

  tearDown(() async {
    for (final release in releasePending) {
      release();
    }
    releasePending.clear();
    final closing = owners.map((cache) => cache.dispose()).toList();
    await frame();
    await Future.wait(closing);
    owners.clear();
    for (final session in sessions) {
      await session.dispose();
    }
    sessions.clear();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await frame();
    expect(BaseImageProvider.debugActiveLoadCount, 0);
  });

  test(
    'single-image windows own a snapshot and release stale queued work',
    () async {
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final precache = owner(work());
      final first = provider((_) => bytes.future);
      final stale = provider((_) async => _png);
      final next = provider((_) async => _png);
      final window = [first];
      precache.replace(window, ImageConfiguration.empty);
      for (var i = 0; i < 30; i++) {
        precache.replace(window, ImageConfiguration.empty);
      }
      expect(first.loads, 1);
      precache.preload(stale, ImageConfiguration.empty);
      precache.replace(window, ImageConfiguration.empty);
      window[0] = next;
      bytes.complete(_png);
      for (var i = 0; i < 8; i++) {
        await frame();
      }
      expect([first.loads, stale.loads, next.loads], [1, 0, 0]);
      precache.replace(window, ImageConfiguration.empty);
      expect(next.loads, 1);
    },
  );

  test('speculative reads are serial, bounded and deduplicated', () async {
    final bytes = Completer<Uint8List>();
    releasePending.add(() {
      if (!bytes.isCompleted) bytes.complete(_png);
    });
    final precache = owner(work());
    final images = List.generate(
      ReaderImagePrecache.maximumPending + 2,
      (_) => provider((_) => bytes.future),
    );
    for (final image in images) {
      precache.preload(image, ImageConfiguration.empty);
      precache.preload(image, ImageConfiguration.empty);
    }
    expect(images.map((image) => image.loads), [1, 0, 0, 0, 0, 0]);
    // Queued entries already belong to the session, but have not opened a
    // stream, read a file, or allocated an encoded/native image buffer.
    final closing = precache.dispose();
    bytes.complete(_png);
    await frame();
    await closing;
    expect(images.map((image) => image.loads), [1, 0, 0, 0, 0, 0]);
  });

  test('concurrency stays within the hard limit in release builds too', () {
    final session = work();
    for (final limit in [0, 3]) {
      expect(
        () => ReaderImagePrecache(work: session, maximumConcurrent: limit),
        throwsRangeError,
      );
    }
  });

  for (final concurrent in [1, 2]) {
    test(
      '$concurrent-slot queue measures a 50ms blocked native decode',
      () async {
        var now = 0;
        final diagnostics = ReaderDiagnostics(
          nowMicros: () => now,
          attachTimings: (_) {},
          detachTimings: (_) {},
        );
        addTearDown(diagnostics.dispose);
        diagnostics.start(
          mode: ReaderDiagnosticMode.paged,
          processingEnabled: false,
          appVersion: '1.18.4-rc.1+250',
          refreshRate: 120,
        );
        final session = ImageWork(diagnostics: diagnostics);
        sessions.add(session);
        final precache = owner(session, concurrent: concurrent);
        final native = Completer<ui.FrameInfo>();
        final pixels = await _image();
        final codec = _Codec(native.future);
        releasePending.add(() {
          if (!native.isCompleted) native.complete(_Frame(pixels));
        });
        final first = provider(
          (_) async => _png,
          decoder: (buffer, {getTargetSize}) async {
            buffer.dispose();
            return codec;
          },
        );
        final next = provider((_) async => _png);
        precache.replace([first, next], ImageConfiguration.empty);
        await pumpEventQueue();
        expect(codec.reads, 1);
        expect(next.loads, concurrent == 1 ? 0 : 1);
        now = 50000;
        native.complete(_Frame(pixels));
        for (
          var i = 0;
          i < 30 &&
              !PaintingBinding.instance.imageCache.statusForKey(next).keepAlive;
          i++
        ) {
          await frame();
        }
        final closing = precache.dispose();
        await frame();
        await closing;
        diagnostics.stop(ReaderDiagnosticStop.review);
        final report =
            jsonDecode(diagnostics.exportJson()) as Map<String, dynamic>;
        final queued = (report['imageEvents'] as List)
            .where((e) => e['stage'] == 'precacheQueueWait')
            .toList();
        expect(queued, hasLength(2));
        expect(queued.last['success'], isTrue);
        expect(queued.last['waitUs'], concurrent == 1 ? 50000 : 0);
        expect(next.loads, 1);
      },
    );
  }

  test(
    'paged work overlaps two reads and deduplicates repeated windows',
    () async {
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final precache = owner(work(), concurrent: 2);
      final images = List.generate(6, (_) => provider((_) => bytes.future));
      for (var i = 0; i < 20; i++) {
        precache.replace(images, ImageConfiguration.empty);
      }
      expect(images.map((image) => image.loads), [1, 1, 0, 0, 0, 0]);
      final closing = precache.dispose();
      bytes.complete(_png);
      await frame();
      await closing;
      expect(images.map((image) => image.loads), [1, 1, 0, 0, 0, 0]);
    },
  );

  test(
    'a multi-image window refills without another viewport update',
    () async {
      final session = work();
      var retained = 0, peakRetained = 0;
      session.retainTasks((_) {
        retained++;
        if (retained > peakRetained) peakRetained = retained;
        return () => retained--;
      });
      final precache = owner(session, concurrent: 2);
      final images = List.generate(6, (_) => provider((_) async => _png));
      precache.replace(images, ImageConfiguration.empty);
      for (var i = 0; i < 30 && images.last.loads == 0; i++) {
        await frame();
      }
      expect(images.map((image) => image.loads), everyElement(1));
      expect(
        peakRetained,
        lessThanOrEqualTo(ReaderImagePrecache.maximumPending),
      );
    },
  );

  test(
    'incoming decode survives a window handoff before display subscribes',
    () async {
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final precache = owner(work());
      final incoming = provider((check) async {
        final value = await bytes.future;
        check();
        return value;
      });
      final next = provider((_) async => _png);
      final cache = PaintingBinding.instance.imageCache;
      precache.replace([incoming], ImageConfiguration.empty);
      final original = cache.putIfAbsent(
        incoming,
        () => throw StateError('cached'),
      );
      precache.replace([next], ImageConfiguration.empty, retain: [incoming]);
      await frame();
      expect(cache.statusForKey(incoming).pending, isTrue);
      final stream = incoming.resolve(ImageConfiguration.empty);
      expect(stream.completer, same(original));
      final received = Completer<void>();
      final listener = ImageStreamListener((info, _) {
        info.dispose();
        if (!received.isCompleted) received.complete();
      });
      stream.addListener(listener);
      bytes.complete(_png);
      await received.future;
      stream.removeListener(listener);
      expect(incoming.loads, 1);
      expect(cache.statusForKey(incoming).keepAlive, isTrue);
    },
  );

  test(
    'reversing priority preserves active reads and reorders queued work',
    () async {
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final precache = owner(work(), concurrent: 2);
      final first = provider((_) => bytes.future);
      final second = provider((_) => bytes.future);
      final forward = provider((_) async => _png);
      final backward = provider((_) async => _png);
      precache.replace([
        first,
        second,
        forward,
        backward,
      ], ImageConfiguration.empty);
      precache.replace([
        backward,
        forward,
        second,
        first,
      ], ImageConfiguration.empty);
      expect(first.loads, 1);
      expect(second.loads, 1);
      expect(
        PaintingBinding.instance.imageCache.statusForKey(first).pending,
        isTrue,
      );
      expect(
        PaintingBinding.instance.imageCache.statusForKey(second).pending,
        isTrue,
      );
      final started = <String>[];
      // One remaining slot must follow the new order while the second read waits.
      final ready = Completer<Uint8List>();
      releasePending.add(() {
        if (!ready.isCompleted) ready.complete(_png);
      });
      final current = provider((_) => ready.future);
      final ahead = provider((_) async {
        started.add('ahead');
        return _png;
      });
      final behind = provider((_) async {
        started.add('behind');
        return _png;
      });
      precache.replace(
        [current, ahead, behind],
        ImageConfiguration.empty,
        retain: [first, second],
      );
      precache.replace(
        [current, behind, ahead],
        ImageConfiguration.empty,
        retain: [first, second],
      );
      bytes.complete(_png);
      for (var i = 0; i < 20 && started.isEmpty; i++) {
        await frame();
      }
      expect(started.first, 'behind');
      expect(first.loads, 1);
      expect(second.loads, 1);
      ready.complete(_png);
    },
  );

  test(
    'two-slot admission includes cancelled native work until cleanup',
    () async {
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final precache = owner(work(), concurrent: 2);
      final old = List.generate(2, (_) => provider((_) => bytes.future));
      final next = provider((_) async => _png);
      precache.replace(old, ImageConfiguration.empty);
      precache.replace([next], ImageConfiguration.empty);
      await frame();
      expect(next.loads, 0);
      bytes.complete(_png);
      for (var i = 0; i < 20 && next.loads == 0; i++) {
        await frame();
      }
      expect(next.loads, 1);
    },
  );

  test(
    'a new viewport drops stale queued work and joins the old read',
    () async {
      final firstBytes = Completer<Uint8List>();
      final nextBytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!firstBytes.isCompleted) firstBytes.complete(_png);
        if (!nextBytes.isCompleted) nextBytes.complete(_png);
      });
      final precache = owner(work());
      final first = provider((_) => firstBytes.future);
      final stale = provider((_) async => _png);
      final next = provider((_) => nextBytes.future);
      precache.replace([first, stale], ImageConfiguration.empty);
      expect(first.loads, 1);
      expect(stale.loads, 0);
      precache.replace([next], ImageConfiguration.empty);
      await frame();
      expect(stale.loads, 0);
      expect(next.loads, 0);
      firstBytes.complete(_png);
      for (var i = 0; i < 4 && next.loads == 0; i++) {
        await frame();
      }
      expect(next.loads, 1);
      expect(stale.loads, 0);
      final closing = precache.dispose();
      nextBytes.complete(_png);
      await frame();
      await closing;
    },
  );

  test(
    'the next decode waits for the previous native frame and cleanup',
    () async {
      final native = Completer<ui.FrameInfo>();
      final pixels = await _image();
      final codec = _Codec(native.future);
      releasePending.add(() {
        if (!native.isCompleted) native.complete(_Frame(pixels));
      });
      final precache = owner(work());
      final first = provider(
        (_) async => _png,
        decoder: (buffer, {getTargetSize}) async {
          buffer.dispose();
          return codec;
        },
      );
      final next = provider((_) async => _png);
      precache.replace([first, next], ImageConfiguration.empty);
      await pumpEventQueue();
      expect(codec.reads, 1);
      expect(next.loads, 0);
      precache.replace([next], ImageConfiguration.empty);
      await frame();
      expect(next.loads, 0);
      native.complete(_Frame(pixels));
      for (var i = 0; i < 4 && next.loads == 0; i++) {
        await frame();
      }
      expect(codec.disposals, 1);
      expect(pixels.debugDisposed, isTrue);
      expect(next.loads, 1);
    },
  );

  test('a session hold cancels unresolved queued pages too', () async {
    final bytes = Completer<Uint8List>();
    releasePending.add(() {
      if (!bytes.isCompleted) bytes.complete(_png);
    });
    final session = work();
    final precache = owner(session);
    final first = provider((_) => bytes.future);
    final queued = provider((_) async => _png);
    precache.replace([first, queued], ImageConfiguration.empty);
    final preparing = session.prepareForExit();
    await frame();
    expect(queued.loads, 0);
    bytes.complete(_png);
    final release = await preparing;
    release();
    await frame();
    expect(queued.loads, 0);
    precache.replace([queued], ImageConfiguration.empty);
    expect(queued.loads, 1);
  });

  test('held sessions reject precache without resolving an image', () async {
    final session = work();
    final precache = owner(session);
    final bytes = Completer<Uint8List>();
    releasePending.add(() {
      if (!bytes.isCompleted) bytes.complete(_png);
    });
    final image = provider((_) => bytes.future);
    final release = session.holdForExit();
    precache.preload(image, ImageConfiguration.empty);
    expect(image.loads, 0);
    release();
    precache.preload(image, ImageConfiguration.empty);
    precache.preload(image, ImageConfiguration.empty);
    expect(image.loads, 1);
    final closing = precache.dispose();
    expect(precache.dispose(), same(closing));
    bytes.complete(_png);
    await frame();
    await closing;
    precache.preload(image, ImageConfiguration.empty);
    expect(image.loads, 1);
    final otherTask = session.start();
    expect(otherTask, isNotNull);
    otherTask!.finish();
  });

  test(
    'dispose waits for a pending local read and removes pending cache',
    () async {
      final session = work();
      final precache = owner(session);
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final image = provider((_) => bytes.future);
      precache.preload(image, ImageConfiguration.empty);
      expect(
        PaintingBinding.instance.imageCache.statusForKey(image).pending,
        isTrue,
      );
      var closed = false;
      final closing = precache.dispose().then((_) => closed = true);
      await frame();
      expect(closed, isFalse);
      expect(
        PaintingBinding.instance.imageCache.statusForKey(image).pending,
        isFalse,
      );
      bytes.complete(_png);
      await closing;
      expect(closed, isTrue);
    },
  );

  test(
    'session preparation releases precache and waits before the view unmounts',
    () async {
      final session = work();
      final precache = owner(session);
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final image = provider((_) => bytes.future);
      precache.preload(image, ImageConfiguration.empty);
      var ready = false;
      final preparing = session.prepareForExit().then((release) {
        ready = true;
        return release;
      });
      await frame();
      expect(ready, isFalse);
      bytes.complete(_png);
      final release = await preparing;
      expect(ready, isTrue);
      release();
      // The live view can start another owned preload after failed exit recovery.
      final next = provider((_) async => _png);
      precache.preload(next, ImageConfiguration.empty);
      expect(next.loads, 1);
      await pumpEventQueue();
      final closing = precache.dispose();
      await frame();
      await closing;
    },
  );

  test(
    'releasing one reader preserves another reader and visible consumer',
    () async {
      final bytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!bytes.isCompleted) bytes.complete(_png);
      });
      final image = provider((_) => bytes.future);
      final first = owner(work());
      final second = owner(work());
      first.preload(image, ImageConfiguration.empty);
      second.preload(image, ImageConfiguration.empty);
      final stream = image.resolve(ImageConfiguration.empty);
      final received = Completer<void>();
      final listener = ImageStreamListener((info, _) {
        info.dispose();
        if (!received.isCompleted) received.complete();
      });
      stream.addListener(listener);
      await first.dispose();
      await second.dispose();
      expect(image.loads, 1);
      expect(received.isCompleted, isFalse);
      bytes.complete(_png);
      await received.future;
      stream.removeListener(listener);
      await frame();
    },
  );

  test(
    'retired owner waits for its stream without evicting a same-key replacement',
    () async {
      final oldBytes = Completer<Uint8List>();
      final newBytes = Completer<Uint8List>();
      releasePending.add(() {
        if (!oldBytes.isCompleted) oldBytes.complete(_png);
        if (!newBytes.isCompleted) newBytes.complete(_png);
      });
      final oldImage = provider((_) => oldBytes.future);
      final newImage = _Provider(oldImage.imageKey, (_) => newBytes.future);
      expect(newImage, equals(oldImage));
      final first = owner(work());
      final second = owner(work());
      final cache = PaintingBinding.instance.imageCache;
      first.preload(oldImage, ImageConfiguration.empty);
      expect(oldImage.loads, 1);
      expect(cache.evict(oldImage, includeLive: true), isTrue);
      second.preload(newImage, ImageConfiguration.empty);
      expect(newImage.loads, 1);
      expect(cache.statusForKey(newImage).pending, isTrue);

      var oldClosed = false;
      final closing = first.dispose().then((_) => oldClosed = true);
      expect(cache.statusForKey(newImage).pending, isTrue);
      await frame();
      expect(oldClosed, isFalse);
      expect(cache.statusForKey(newImage).pending, isTrue);

      final stream = newImage.resolve(ImageConfiguration.empty);
      final received = Completer<void>();
      final listener = ImageStreamListener((info, _) {
        info.dispose();
        if (!received.isCompleted) received.complete();
      });
      stream.addListener(listener);
      newBytes.complete(_png);
      await received.future;
      stream.removeListener(listener);
      expect(cache.statusForKey(newImage).keepAlive, isTrue);
      oldBytes.complete(_png);
      await closing;
      expect(oldClosed, isTrue);
      await frame();
      final newClosing = second.dispose();
      await frame();
      await newClosing;
      expect(cache.statusForKey(newImage).keepAlive, isTrue);
      expect(newImage.loads, 1);
    },
  );

  test(
    'successful decoded prefetch remains cached after frame release',
    () async {
      final precache = owner(work());
      final image = provider((_) async => _png);
      precache.preload(image, ImageConfiguration.empty);
      final stream = image.resolve(ImageConfiguration.empty);
      final received = Completer<void>();
      final listener = ImageStreamListener((info, _) {
        info.dispose();
        if (!received.isCompleted) received.complete();
      });
      stream.addListener(listener);
      await received.future;
      stream.removeListener(listener);
      await frame();
      final closing = precache.dispose();
      await frame();
      await closing;
      expect(
        PaintingBinding.instance.imageCache.statusForKey(image).keepAlive,
        isTrue,
      );
      expect(image.loads, 1);
    },
  );

  test(
    'release waits for accepted decoder completion and disposes its codec',
    () async {
      final decoded = Completer<ui.Codec>();
      var decoding = false;
      final nativeImage = await _image();
      final codec = _Codec(Future.value(_Frame(nativeImage)));
      releasePending.add(() {
        if (!decoded.isCompleted) decoded.complete(codec);
        if (!nativeImage.debugDisposed) nativeImage.dispose();
      });
      final image = provider(
        (_) async => _png,
        decoder: (buffer, {getTargetSize}) {
          buffer.dispose();
          decoding = true;
          return decoded.future;
        },
      );
      final precache = owner(work());
      precache.preload(image, ImageConfiguration.empty);
      await pumpEventQueue();
      expect(decoding, isTrue);
      var closed = false;
      final closing = precache.dispose().then((_) => closed = true);
      await frame();
      expect(closed, isFalse);
      decoded.complete(codec);
      await closing;
      expect(codec.disposals, 1);
      expect(codec.reads, 0);
      nativeImage.dispose();
    },
  );

  test(
    'active cleanup error and final provider cleanup report the same cause once',
    () async {
      final cleanupError = StateError('subscription cleanup');
      final cleanupStack = StackTrace.fromString('subscription cleanup stack');
      final error = ImageStreamCleanupFailure([
        (
          stage: 'subscription cancellation',
          error: cleanupError,
          stack: cleanupStack,
        ),
      ]);
      final stack = StackTrace.fromString('original image stream stack');
      final image = provider((_) => Future<Uint8List>.error(error, stack));
      final session = work();
      final precache = owner(session);
      precache.preload(image, ImageConfiguration.empty);
      await pumpEventQueue();
      final observed = expectLater(
        session.prepareForExit(),
        throwsA(
          isA<ImageWorkFailure>().having(
            (failure) => failure.failures,
            'one original error with its original stack',
            [(error: error, stack: stack)],
          ),
        ),
      );
      await frame();
      await observed;
      await precache.dispose();
      (await BaseImageProvider.prepareForExit())();
      (await session.prepareForExit())();
    },
  );

  test(
    'nested provider failures keep distinct causes and original stacks once',
    () async {
      final first = StateError('native frame');
      final firstStack = StackTrace.fromString('native frame stack');
      final second = StateError('native codec release');
      final secondStack = StackTrace.fromString('native codec release stack');
      final wrapped = ImageProviderPreparationFailure([
        (error: first, stack: firstStack),
        (
          error: ImageProviderPreparationFailure([
            (error: first, stack: firstStack),
            (error: second, stack: secondStack),
          ]),
          stack: StackTrace.fromString('intermediate aggregation stack'),
        ),
      ]);
      final image = provider((_) => Future<Uint8List>.error(wrapped));
      final session = work();
      final precache = owner(session);
      precache.preload(image, ImageConfiguration.empty);
      await pumpEventQueue();
      final observed = expectLater(
        session.prepareForExit(),
        throwsA(
          isA<ImageWorkFailure>().having(
            (failure) => failure.failures,
            'distinct original causes and stacks',
            [
              (error: first, stack: firstStack),
              (error: second, stack: secondStack),
            ],
          ),
        ),
      );
      await frame();
      await observed;
      await precache.dispose();
      (await BaseImageProvider.prepareForExit())();
    },
  );

  test(
    'late native frame failure belongs to the last reader and is not replayed globally',
    () async {
      final nativeFrame = Completer<ui.FrameInfo>();
      final codec = _Codec(nativeFrame.future);
      final error = StateError('late native frame failure');
      final stack = StackTrace.fromString('original native frame stack');
      final image = provider(
        (_) async => _png,
        decoder: (buffer, {getTargetSize}) async {
          buffer.dispose();
          return codec;
        },
      );
      final session = work();
      final precache = owner(session);
      precache.preload(image, ImageConfiguration.empty);
      await pumpEventQueue();
      expect(codec.reads, 1);
      final observed = expectLater(
        session.prepareForExit(),
        throwsA(
          isA<ImageWorkFailure>().having(
            (failure) => failure.failures,
            'original native error and stack returned to reader',
            [(error: error, stack: stack)],
          ),
        ),
      );
      await frame();
      nativeFrame.completeError(error, stack);
      await observed;
      expect(codec.disposals, 1);
      await precache.dispose();
      // A later unrelated window shutdown must not report this consumed failure.
      (await BaseImageProvider.prepareForExit())();
      (await session.prepareForExit())();
    },
  );

  test(
    'release waits for native frame creation and disposes a late frame',
    () async {
      final nativeFrame = Completer<ui.FrameInfo>();
      final codec = _Codec(nativeFrame.future);
      final nativeImage = await _image();
      releasePending.add(() {
        if (!nativeFrame.isCompleted) nativeFrame.complete(_Frame(nativeImage));
      });
      final image = provider(
        (_) async => _png,
        decoder: (buffer, {getTargetSize}) async {
          buffer.dispose();
          return codec;
        },
      );
      final precache = owner(work());
      precache.preload(image, ImageConfiguration.empty);
      await pumpEventQueue();
      expect(codec.reads, 1);
      var closed = false;
      final closing = precache.dispose().then((_) => closed = true);
      await frame();
      expect(closed, isFalse);
      nativeFrame.complete(_Frame(nativeImage));
      await closing;
      expect(codec.disposals, 1);
      expect(nativeImage.debugDisposed, isTrue);
    },
  );
}
