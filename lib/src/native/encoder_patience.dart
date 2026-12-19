import 'package:flutter/foundation.dart' show visibleForTesting;

/// What the engine's movie writer answers of a step it takes without
/// waiting — its own numbers (`rust/native/video/src/export/mod.rs`,
/// `Step`), in their order.
enum EncoderStep {
  /// It will not be done; the writer's last error says why.
  refused,
  done,

  /// Not yet, and nothing moved since it was last asked: an encoder at its
  /// own work, or one that has stopped.
  still,

  /// Not yet, and something moved.
  moving,
}

/// How long nothing may move before an encoder is given up, counted in naps
/// of a millisecond: ten seconds of an app that is running. Counted and not
/// timed, so that an app put aside does not give up the moment it is back.
@visibleForTesting
const int encoderPatienceNaps = 10000;

/// THE WAIT FOR A MOVIE ENCODER, one for every platform and every step —
/// a picture, its sound, the end: [ask]s till the step is done. False where
/// it was refused, or where nothing moved for [encoderPatienceNaps]; the
/// writer's last error says which, and of what.
///
/// 🚨★★★**A BUSY ENCODER IS WAITED FOR, AND NOT ON THE WINDOW'S TIME.** The
/// writers are called from the isolate that draws. Each used to wait inside
/// the call in a law of its own: Android's gave a busy encoder 100 ms and
/// then failed the whole export — a film of 1000 frames stopped past its
/// 488th, on an emulator whose PC was busy (검증/메인PC 2026-12-19, card
/// an-android-movie-export-dies-when-the-encoder-is-busy-for-a-tenth-of-a-
/// second) — and Apple's waited 10 s with the window held and Cancel
/// unheard. The turn goes to the app between two asks, so it draws and
/// Cancel is pressed.
///
/// [leaveOff], asked between them, ends the wait where nothing needs it any
/// more: true, for nothing was refused. What was handed waits on in the
/// writer for the end.
Future<bool> untilTheEncoderIsDone(
  EncoderStep Function() ask, {
  bool Function()? leaveOff,
}) async {
  var still = 0;
  while (true) {
    switch (ask()) {
      case EncoderStep.refused:
        return false;
      case EncoderStep.done:
        return true;
      case EncoderStep.still when still == encoderPatienceNaps:
        return false;
      case EncoderStep.still:
        still += 1;
      case EncoderStep.moving:
        still = 0;
    }
    if (leaveOff?.call() ?? false) {
      return true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}
