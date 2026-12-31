import 'dart:ui' as ui;

import 'package_picture.dart' show engineFrameOf;

/// A picture file's frames through the engine's codec, read FORWARD: one is
/// decoded as it is asked for, those before it on the way — a frame says only
/// what changed from the last — and let go of; the next asked for is read on
/// from there.
///
/// 🚨THE PLACE IT HAS READ TO IS KEPT, never the frames. A codec opened for
/// each frame asked for reads the file from its first every time: 🔬a GIF of
/// 300 of 960×540 (the Surface, `flutter test`, 2026-12-30) gave the viewer
/// its tenth in 33 ms, its fiftieth in 139 and its hundred and fiftieth in
/// 461 (card a-long-gif-plays-slower-the-further-it-goes). And every frame
/// kept is the file unrolled (`ImageFrames`).
///
/// ⚠️One frame at a time: whoever asks waits for the last asked for.
final class CodecWalk {
  /// [_descriptor]'s frames, at their own size. The descriptor stays its
  /// owner's.
  CodecWalk(this._descriptor);

  final ui.ImageDescriptor _descriptor;

  ui.Codec? _codec;

  /// The frame [_codec] hands out next.
  int _next = 0;

  /// The [index]th frame, its image whoever asks's own to let go of. One
  /// before the last asked for has the file read from its first again.
  /// Throws where the codec refuses it — and lets go of the place: a codec
  /// goes past the frame it refuses, so what it hands out next is not known.
  Future<ui.FrameInfo> at(int index) async {
    if (index < _next) {
      dispose();
    }
    final codec = _codec ??= await _descriptor.instantiateCodec();
    try {
      while (true) {
        final frame = await engineFrameOf(codec);
        _next += 1;
        if (_next > index) {
          return frame;
        }
        frame.image.dispose();
      }
    } on Object {
      dispose();
      rethrow;
    }
  }

  /// Lets go of the place it has read to; the next asked for is read from the
  /// first.
  void dispose() {
    _codec?.dispose();
    _codec = null;
    _next = 0;
  }
}
