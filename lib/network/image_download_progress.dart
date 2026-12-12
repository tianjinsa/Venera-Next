import 'dart:typed_data';

import 'package:venera_next/foundation/cover_cache_record.dart';

class ImageDownloadProgress {
  final int currentBytes;

  final int? totalBytes;

  final Uint8List? imageBytes;

  final ThumbnailValidators? validators;
  final bool notModified;
  final bool validated;

  const ImageDownloadProgress({
    required this.currentBytes,
    required this.totalBytes,
    this.imageBytes,
    this.validators,
    this.notModified = false,
    this.validated = false,
  });
}
