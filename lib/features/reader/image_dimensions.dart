import 'package:flutter/material.dart';
import 'package:venera_next/foundation/image_provider/base_image_provider.dart';
import 'package:venera_next/foundation/translations.dart';

Size decodedOriginalSize(ImageStream? stream, ImageInfo info) =>
    (stream?.completer is OriginalImageSize
        ? (stream!.completer as OriginalImageSize).originalImageSize
        : null) ??
    Size(info.image.width.toDouble(), info.image.height.toDouble());

class ImageDimensionsOverlay extends StatelessWidget {
  const ImageDimensionsOverlay({
    super.key,
    required this.size,
    required this.child,
  });
  final Size? size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = this.size;
    if (size == null) return child;
    final width = size.width.round();
    final height = size.height.round();
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          bottom: 4,
          right: 4,
          left: 4,
          child: Align(
            alignment: Alignment.bottomRight,
            child: IgnorePointer(
              child: Semantics(
                label: 'Image dimensions: @width × @height pixels'.tlParams({
                  'width': width,
                  'height': height,
                }),
                excludeSemantics: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(
                      alpha: 0.9,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '$width × $height',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.onSurface),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
