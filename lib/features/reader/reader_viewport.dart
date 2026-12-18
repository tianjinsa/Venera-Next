import 'package:flutter/services.dart';

import 'reader_controller.dart';
import 'image_picker.dart';
import 'image_read.dart';

/// Owns the current viewport without retaining a reader State.
class ReaderViewportBinding {
  ReaderImageViewController? _current;
  bool _disposed = false;

  ReaderImageViewController? get current => _current;

  void update(ReaderImageViewController viewport, bool attached) {
    if (_disposed) return;
    if (attached) {
      _current = viewport;
    } else if (identical(_current, viewport)) {
      _current = null;
    }
  }

  void clear() => _current = null;

  void dispose() {
    _disposed = true;
    clear();
  }
}

/// Relative turns use the visible strip. Absolute navigation still takes an
/// image number, including selections made by the progress slider.
abstract interface class ReaderScreenTurnViewport
    implements ReaderImageViewController {
  /// Only a reached boundary may fall through to volume-key chapter navigation.
  bool turnScreen(bool forward);
}

/// A settled page already backed by a display-size image can slide directly.
abstract interface class ReaderPreparedViewport {
  bool get displayingPreparedPage;
}

abstract interface class ReaderImageViewController
    implements ReaderNavigationViewport, ReaderImagePickingViewport {
  void handleDoubleTap(Offset location);

  void handleLongPressDown(Offset location);

  void handleLongPressUp(Offset location);

  void handleKeyEvent(KeyEvent event);

  /// End held keys and repeat work when keyboard ownership leaves this view.
  void cancelKeyboardInput();

  /// Returns true if the event is handled.
  bool handleOnTap(Offset location);

  Future<Uint8List?> getImageByOffset(Offset offset);

  ReaderImageRead? getImageReadByOffset(Offset offset);
}
