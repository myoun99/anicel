import 'dart:ui' show PlatformDispatcher;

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
///
/// 🚨AND A MOVE THAT COMES JUST AFTER A BEAT FOUND NONE IS DRAWN AT ONCE, not
/// a beat later: that beat has no picture yet. 🔬On that Mac a hand's moves
/// are handed over once a beat, four together, 0.6 ms after it, where the
/// app's frame is begun (검증/맥 2026-12-31): a frame begun after them ran
/// late, the next was begun before them, found nothing and drew nothing —
/// 68 of 111 such, and none of the 183 whose moves had come. ⛔Not by
/// [scheduleWarmUpFrame]: it begins the clock of what is animated over
/// ([resetEpoch]), a beat lost at each, and asks for a frame to DRAW after.
mixin HandsFramesKeepTheBeat on LookOnlyFrames {
  /// How many beats are asked for past a frame drawn: a hand's moves come
  /// about as often as the slowest screen's beats, so one may find none.
  static const int beatsKept = 2;

  bool _handMoved = false;

  /// Whether a move is being handled now.
  bool _handling = false;
  int _beatsLeft = 0;

  /// Whether the newest beat drew nothing, and nothing was drawn since.
  bool _beatIsFree = false;

  /// Whether a frame in a free beat is begun and not yet drawn.
  bool _inAFreeBeat = false;

  @override
  void scheduleFrame() {
    super.scheduleFrame();
    if (_beatIsFree && _handling && drawIsAsked) {
      _beatIsFree = false;
      PlatformDispatcher.instance.scheduleWarmUpFrame(
        beginFrame: _beginInAFreeBeat,
        drawFrame: _drawInAFreeBeat,
      );
    }
  }

  void _beginInAFreeBeat() {
    // A beat that came first has drawn what this was for.
    if (drawIsAsked) {
      handleBeginFrame(null);
      _inAFreeBeat = true;
    }
  }

  void _drawInAFreeBeat() {
    if (_inAFreeBeat) {
      handleDrawFrame();
    }
  }

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    // A beat between the two is that frame's: begun already, drawn by it.
    if (!_inAFreeBeat) {
      super.handleBeginFrame(rawTimeStamp);
    }
  }

  @override
  void handlePointerEvent(PointerEvent event) {
    _handMoved = true;
    _handling = true;
    try {
      super.handlePointerEvent(event);
    } finally {
      _handling = false;
    }
  }

  @override
  void handleDrawFrame() {
    super.handleDrawFrame();
    _inAFreeBeat = false;
    _beatIsFree = !draws;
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
