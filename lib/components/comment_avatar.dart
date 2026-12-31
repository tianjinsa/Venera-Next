import 'package:flutter/material.dart';
import 'package:venera_next/components/image.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';

/// Preview, full comments and reader replies share the decoded avatar for
/// the same source and screen density.
class CommentAvatar extends StatelessWidget {
  const CommentAvatar({super.key, required this.url, required this.sourceKey});

  final String? url;
  final String? sourceKey;
  static const _size = 36.0;

  @override
  Widget build(BuildContext context) {
    final pixels = (_size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: SizedBox.square(
        dimension: _size,
        child: ClipOval(
          child: ColoredBox(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: url == null
                ? null
                : AnimatedImage(
                    thumbnail: true,
                    image: ResizeImage(
                      CachedImageProvider(url!, sourceKey: sourceKey),
                      width: pixels,
                      height: pixels,
                      policy: ResizeImagePolicy.fit,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
