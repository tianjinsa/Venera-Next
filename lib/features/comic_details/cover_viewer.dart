import 'package:venera_next/components/comic_cover.dart';
import 'package:venera_next/foundation/comic_cover.dart';
import 'package:venera_next/foundation/image_provider/cached_image.dart';
import 'package:venera_next/components/file_save_task.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';
import 'package:venera_next/components/effects.dart';
import 'package:venera_next/components/image_save_binding.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/foundation/context.dart';
import 'package:venera_next/foundation/image_provider/read_image.dart';
import 'package:venera_next/foundation/image_save_work.dart';
import 'package:venera_next/foundation/log.dart';
import 'package:venera_next/foundation/translations.dart';
import 'package:venera_next/foundation/widget_utils.dart';

class ComicCoverViewer extends StatefulWidget {
  const ComicCoverViewer({
    super.key,
    required this.imageProvider,
    required this.title,
    required this.heroTag,
    this.identity,
  });

  final ImageProvider imageProvider;
  final ComicCoverIdentity? identity;
  final String title;
  final String heroTag;

  @override
  State<ComicCoverViewer> createState() => _ComicCoverViewerState();
}

class _ComicCoverViewerState extends State<ComicCoverViewer> {
  bool isAppBarShow = true;

  late final _saves = ImageSaveWork(
    deliver: (bytes, filename, checkStop) => saveFileForWindow(
      context,
      data: bytes,
      filename: filename,
      checkStop: checkStop,
    ),
    onError: (error, stack) {
      Log.error('Image save', error, stack);
      if (mounted) context.showMessage(message: 'Error'.tl);
    },
  );

  @override
  Widget build(BuildContext context) {
    return ImageSaveBinding(
      work: _saves,
      child: PopScope(
        canPop: true,
        child: Scaffold(
          backgroundColor: context.colorScheme.surface,
          body: Stack(
            children: [
              Positioned.fill(
                child: _withCover(
                  (provider) => PhotoView(
                    imageProvider: provider,
                    gaplessPlayback: true,
                    minScale: PhotoViewComputedScale.contained * 1.0,
                    maxScale: PhotoViewComputedScale.covered * 3.0,
                    backgroundDecoration: BoxDecoration(
                      color: context.colorScheme.surface,
                    ),
                    loadingBuilder: (context, event) => Center(
                      child: SizedBox(
                        width: 24.0,
                        height: 24.0,
                        child: CircularProgressIndicator(
                          value:
                              event == null || event.expectedTotalBytes == null
                              ? null
                              : event.cumulativeBytesLoaded /
                                    event.expectedTotalBytes!,
                        ),
                      ),
                    ),
                    onTapUp: (context, details, controllerValue) {
                      setState(() {
                        isAppBarShow = !isAppBarShow;
                      });
                    },
                    heroAttributes: PhotoViewHeroAttributes(
                      tag: widget.heroTag,
                    ),
                  ),
                ),
              ),
              AnimatedPositioned(
                top: isAppBarShow ? 0 : -(context.padding.top + 52),
                left: 0,
                right: 0,
                duration: const Duration(milliseconds: 180),
                child: _buildAppBar(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    if (MobileUi.enabledOf(context)) {
      return TickerMode(
        enabled: isAppBarShow,
        child: ExcludeFocus(
          excluding: !isAppBarShow,
          child: ExcludeSemantics(
            excluding: !isAppBarShow,
            child: IgnorePointer(
              ignoring: !isAppBarShow,
              child: MobileToolbar(
                title: Text(widget.title),
                height: 52,
                leading: MobileToolbarButton(
                  label: 'Close'.tl,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                shortcuts: [
                  MobileToolbarButton(
                    label: 'Save Image'.tl,
                    icon: const Icon(Icons.save_alt),
                    onPressed: _saveCover,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Material(
      color: context.colorScheme.surface.toOpacity(0.72),
      child: BlurEffect(
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: context.colorScheme.outlineVariant,
                width: 0.5,
              ),
            ),
          ),
          height: 52,
          child: Row(
            children: [
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  Navigator.of(context).maybePop();
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(fontSize: 18),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.save_alt),
                onPressed: _saveCover,
              ),
              const SizedBox(width: 8),
            ],
          ),
        ).paddingTop(context.padding.top),
      ),
    );
  }

  Widget _withCover(Widget Function(ImageProvider) build) {
    final id = widget.identity;
    final image = widget.imageProvider;
    if (id == null || image is! CachedImageProvider) return build(image);
    return ComicCoverImage(
      sourceKey: id.sourceKey,
      id: id.id,
      url: image.url,
      image: image,
      builder: (provider, _) => build(provider),
    );
  }

  void _saveCover() {
    final id = widget.identity;
    final manager = ComicCoverManager.instance;
    final provider = id == null
        ? widget.imageProvider
        : validatedComicCoverProvider(manager, id, manager?.snapshotFor(id)) ??
              widget.imageProvider;
    final name = 'cover_${widget.title}';
    unawaited(
      _saves.save(
        read: (scope) => readImageProvider(provider, scope: scope),
        name: name,
      ),
    );
  }
}
