import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:anicel/src/services/media/package_picture.dart'
    show debugEngineFrameOf;
import 'package:flutter_test/flutter_test.dart';

/// Every frame the engine's codec decodes for an import
/// ([debugEngineFrameOf]) — how many there were, and how many of their
/// pictures were in hand together.
final class WatchedEngineFrames {
  WatchedEngineFrames({this.refusedFrom}) {
    debugEngineFrameOf = _decoded;
    addTearDown(() => debugEngineFrameOf = null);
  }

  /// The codec refuses the frame of this place in its file and every one
  /// after — as it refuses one its file breaks off in.
  final int? refusedFrom;

  final _pictures = <ui.Image>[];

  /// How many frames were decoded.
  int get decoded => _pictures.length;

  /// How many of their pictures are in hand.
  int get inHand =>
      _pictures.where((picture) => !picture.debugDisposed).length;

  /// The most there were in hand together, looked at as each was decoded.
  int mostInHand = 0;

  /// The place of [_codec]'s next frame.
  int _next = 0;
  ui.Codec? _codec;

  Future<ui.FrameInfo> _decoded(ui.Codec codec) async {
    if (codec != _codec) {
      _codec = codec;
      _next = 0;
    }
    if (refusedFrom case final from? when _next >= from) {
      throw Exception('Could not getPixels for frame $_next');
    }
    _next += 1;
    final frame = await codec.getNextFrame();
    _pictures.add(frame.image);
    mostInHand = math.max(mostInHand, inHand);
    return frame;
  }
}
