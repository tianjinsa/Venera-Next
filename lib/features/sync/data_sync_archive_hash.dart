import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Move archive I/O and SHA-256 off the UI isolate. Only a path crosses into
/// the worker. Isolate.run transfers ownership of its result on exit.
abstract final class DataSyncArchiveHash {
  // Hash precisely the bytes the SDK can replay for authentication challenges.
  static Future<({Uint8List bytes, String hash})> prepare(String path) =>
      Isolate.run(() {
        final bytes = File(path).readAsBytesSync();
        return (bytes: bytes, hash: sha256.convert(bytes).toString());
      });

  // Verification and recovery never need a second archive-sized byte buffer.
  static Future<String> read(String path) => Isolate.run(() async {
    final digest = await sha256.bind(File(path).openRead()).single;
    return digest.toString();
  });
}
