import 'package:flutter/widgets.dart';

import 'look_only_frames.dart';

/// 🚨WHILE A HAND'S MOVES ARE DRAWN IN FRAMES, THE NEXT BEAT IS ASKED FOR
/// BEFORE THE NEXT MOVE COMES (card a-camera-drag-skips-beats-on-the-mac).
///
/// A frame is asked for by what a move makes dirty, so between a frame's end
/// and the next move nothing is asked for — and a beat that finds nothing
/// asked for may be the last: Flutter's macOS shell stops the screen's signal
/// there, and starting it again costs a beat more
/// (`FlutterVSyncWaiter.mm`, onDisplayLink · waitForVSync). 🔬MacBook Neo,
/// 60 Hz, the camera dragged with the strokes' canvas beneath the window
/// (검증/맥 2026-12-31): 32–38 pictures a second, a beat skipped after nearly
/// every frame begun a millisecond late; 46–57 with a frame always asked for.
/// Drawn in Flutter's frames the canvas did not show it as much: each picture
/// told to the shell as a texture asks for a frame itself.
///
/// So a frame drawn after a hand moved asks for the next beats, only to LOOK
/// ([LookOnlyFrames]): the move that comes meanwhile is drawn on the beat,
/// and a beat nothing came in is not drawn. ⛔Not one platform's: a beat asked
/// for late begins its frame late on every one.
///
/// ⛔Of a frame DRAWN, not of a move: a stroke seen beneath the window is in no
/// frame of the app's, and its moves ask for none.
mixin HandsFramesKeepTheBeat on LookOnlyFrames {
  /// How many beats are asked for past a frame drawn: a hand's moves come
  /// about as often as the slowest screen's beats, so one may find none.
  static const int beatsKept = 2;

  bool _handMoved = false;
  int _beatsLeft = 0;

  @override
  void handlePointerEvent(PointerEvent event) {
    _handMoved = true;
    super.handlePointerEvent(event);
  }

  @override
  void handleDrawFrame() {
    super.handleDrawFrame();
    if (draws && _handMoved) {
      _beatsLeft = beatsKept;
    }
    _handMoved = _handMoved && !draws;
    if (_beatsLeft > 0) {
      _beatsLeft -= 1;
      askingOnlyToLook(scheduleFrame);
    }
  }
}
