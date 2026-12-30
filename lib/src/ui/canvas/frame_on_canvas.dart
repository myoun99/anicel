import 'package:flutter/foundation.dart';

import '../../services/playback/frame_demand.dart' show DemandedPicture;
import '../told_outside_the_build.dart';

/// Where the playhead stands for a frame the canvas shows, and the canvas
/// that shows it: handed with the frame to the screen it goes up on, and
/// told apart by identity alone (`PlayheadCursors.stand`) — and whether a
/// run or a drag of it takes the playhead along ([carried]): the next frame
/// is on its way then, however long this one stands.
typedef CanvasStand = ({FrameOnCanvas canvas, Object stand, bool carried});

/// Where the playhead [stands], and the stand whose picture is [up] on the
/// canvas — the same one where no picture is to come
/// (`PlayheadCursors.shown`); told apart by identity.
typedef StandShown = ({Object stands, Object up});

/// Puts a frame drawn ahead up for the playhead, standing [stand] by now —
/// where it is that frame's picture still.
typedef PutUpFor = void Function(Object stand);

/// The screen the canvas's frame is shown on, as what is drawn by the
/// playhead asks of it ([FrameOnCanvas]).
abstract interface class CanvasFrameScreen {
  /// Where the playhead stood for the frame up — null where none is up.
  Object? get standUp;

  /// Where it stood for the frame this screen was handed last.
  Object? get standHanded;

  /// Whether the frame it was handed last is on its way up still. Not
  /// where it is up, nor where what is up is the same picture: nothing is
  /// drawn for it then.
  bool get isOnItsWay;

  /// Draws the frame [frame] is the picture of, where all of it is there, as
  /// this screen would show it — unseen (`ScreenTexture.drawAhead`). Ends
  /// once the GPU is through with it, or refused it, with what puts it up for
  /// the playhead's stand; null where there is nothing to wait for.
  Future<PutUpFor>? drawAhead(DemandedPicture frame);
}

/// 🚨★★★WHAT IS DRAWN BY THE PLAYHEAD IS DRAWN FOR THE FRAME THE CANVAS
/// SHOWS — which one that is, asked of the screen it shows it on.
///
/// 🗣️D7-2-Q4 (유저 2026-12-19): 「눈금자가 캔버스를 따라간다」 — the marks
/// tied to a frame (the playhead on every axis, the cell it stands on) and
/// what Flutter lays over the canvas (the camera's frame, the guides) draw
/// the frame the canvas shows now, and change in the one frame it changes
/// in. ↩️A canvas frame is up once the GPU has finished it, a frame of the
/// app's after the one that asked (`ScreenTexture.present`), and those were
/// drawn in the one that asked: 🔬a ruler scrub 1 → 6 stood on 6 over the
/// picture of 1 for a frame, 11 times of 16 (Surface Pro 11, 검증 12-19),
/// and a cut's perspective lines came a frame before its picture (12-15).
///
/// One for the canvas, whatever it shows its frame on: the editing
/// canvas's own, or the film's stack (`CanvasTrackStackView`).
final class FrameOnCanvas extends ChangeNotifier {
  /// The screen that shows the canvas's frame — null while none does: what
  /// is drawn by the playhead waits for nothing then.
  CanvasFrameScreen? get screen => _screen;
  CanvasFrameScreen? _screen;

  /// Whether the film stands on a frame till the one asked for is whole
  /// (`_WholeFilmFrames`): its screen is handed that one only then.
  bool get awaitsTheFilm => _awaitsTheFilm;
  bool _awaitsTheFilm = false;

  set awaitsTheFilm(bool awaits) {
    if (_awaitsTheFilm != awaits) {
      _awaitsTheFilm = awaits;
      moved();
    }
  }

  /// [screen] shows the canvas's frame from now on.
  void shownOn(CanvasFrameScreen screen) {
    _screen = screen;
    moved();
  }

  /// [screen] shows it no more — where another has not taken its place.
  void letGoOf(CanvasFrameScreen screen) {
    if (identical(_screen, screen)) {
      _screen = null;
      moved();
    }
  }

  /// What the screen answers may have changed: told at once, or once the
  /// app's frame is done where one is being made — a frame goes up in the
  /// paint that drew it on a screen a test reads back.
  void moved() => tellOutsideTheBuild(() {
    if (!_disposed) {
      notifyListeners();
    }
  });

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
