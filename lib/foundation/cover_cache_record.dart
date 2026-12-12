import 'dart:convert';

String thumbnailCacheKey(String url, String? sourceKey, String? cid) =>
    "$url@$sourceKey${cid != null ? '@$cid' : ''}";

/// HTTP validators describe the original response, before a source transforms
/// image bytes. They are reusable only for the same configured request.
class ThumbnailValidators {
  const ThumbnailValidators({
    required this.requestKey,
    this.etag,
    this.lastModified,
  });

  final String requestKey;
  final String? etag;
  final String? lastModified;

  String encode(DateTime time) =>
      'thumbnail:${jsonEncode([time.millisecondsSinceEpoch, requestKey, etag, lastModified])}';

  static ({DateTime time, ThumbnailValidators validators}) decode(
    String value,
  ) {
    if (jsonDecode(value.substring('thumbnail:'.length)) case [
      final int time,
      final String key,
      final String? etag,
      final String? modified,
    ]) {
      return (
        time: DateTime.fromMillisecondsSinceEpoch(time, isUtc: true),
        validators: ThumbnailValidators(
          requestKey: key,
          etag: etag,
          lastModified: modified,
        ),
      );
    }
    throw const FormatException('Invalid thumbnail validators');
  }
}

/// Cover freshness is independent of the disk cache's access-based eviction.
class CoverCacheRecord {
  const CoverCacheRecord({
    required this.url,
    required this.cacheKey,
    required this.thumbnailKey,
    required this.checkedAt,
    required this.validators,
  });

  final String url;
  final String cacheKey;
  final String thumbnailKey;
  final DateTime checkedAt;
  final ThumbnailValidators validators;
}
