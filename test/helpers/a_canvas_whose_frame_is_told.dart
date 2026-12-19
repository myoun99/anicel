import 'package:anicel/src/ui/canvas/frame_on_canvas.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// The canvas's screen, and the test its canvas and its GPU: what it is
/// handed and what is up are the test's to say.
final class AScreenToldOf implements CanvasFrameScreen {
  @override
  Object? standHanded;

  @override
  Object? standUp;

  @override
  bool isOnItsWay = false;
}

/// Where the playhead stood for the frame up on [canvas], and whether the
/// one its screen was handed last is on its way up.
(Object?, {bool onItsWay}) standsOn(FrameOnCanvas canvas) =>
    (canvas.screen?.standUp, onItsWay: canvas.screen?.isOnItsWay ?? false);

/// [session] with the canvas's screen showing the frame it stands on.
AScreenToldOf aCanvasToldOf(EditorSessionManager session) {
  final screen = AScreenToldOf()
    ..standHanded = session.playheadCursors.stand
    ..standUp = session.playheadCursors.stand;
  session.playheadCursors.canvas.shownOn(screen);
  return screen;
}
