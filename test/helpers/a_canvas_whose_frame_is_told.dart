import 'dart:async';

import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/playhead_cursors.dart';

/// The canvas's screen, and the test its canvas and its GPU: what it is
/// handed and what is up are the test's to say.
final class AScreenToldOf implements CanvasFrameScreen {
  @override
  Object? standHanded;

  @override
  Object? standUp;

  @override
  bool isOnItsWay = false;

  /// The frames drawn ahead of the moves to them, in order, and what each
  /// is waited for by — null while the screen draws none ahead.
  List<({int frame, Completer<void> whole})>? drawnAhead;

  /// The frames of those put up, in order, and the stand each was put up for.
  final List<({int frame, Object stand})> putUp = [];

  @override
  Future<PutUpFor>? drawAhead(DemandedPicture frame) {
    final drawn = drawnAhead;
    if (drawn == null) {
      return null;
    }
    final whole = Completer<void>();
    drawn.add((frame: frame.frameIndex, whole: whole));
    return whole.future.then(
      (_) => (stand) => putUp.add((frame: frame.frameIndex, stand: stand)),
    );
  }
}

/// Where the playhead stood for the frame up on [canvas], and whether the
/// one its screen was handed last is on its way up.
(Object?, {bool onItsWay}) standsOn(FrameOnCanvas canvas) =>
    (canvas.screen?.standUp, onItsWay: canvas.screen?.isOnItsWay ?? false);

/// Whether the picture of the frame the playhead stands on is on its way up
/// still.
bool waitsForItsPicture(PlayheadCursors cursors) =>
    !identical(cursors.shown.value.stands, cursors.shown.value.up);

/// [session] with the canvas's screen showing the frame it stands on.
AScreenToldOf aCanvasToldOf(EditorSessionManager session) {
  final screen = AScreenToldOf()
    ..standHanded = session.playheadCursors.stand
    ..standUp = session.playheadCursors.stand;
  session.playheadCursors.canvas.shownOn(screen);
  return screen;
}
