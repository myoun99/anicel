import 'package:flutter/widgets.dart';

import 'canvas/canvas_selection_pill.dart' show SelectionNudgeWay;
import 'dialogs/app_progress_dialog.dart' show AppWaitWindow;
import 'dialogs/behind_the_wait_window.dart';
import 'editor_session_manager.dart';

/// THE NUDGE'S PRESS — the selection pill's ▲▼◀▶, the shared pill's
/// (I-239) and their keys (I-200, I-40) through one door: the picture
/// inside the marquee, or the whole of it with none, slid [way] on every cel
/// the press names ([PixelVerbs.nudgeStep]), behind the wait window where it
/// lands on more than one block, as the colour edit's rows are (F-566).
Future<void> pressSelectionNudge(
  BuildContext context,
  EditorSessionManager session,
  SelectionNudgeWay way,
) => takeBehindTheWaitWindow(
  context,
  session.pixelVerbs.nudgeStep(dx: way.dx, dy: way.dy),
  window: AppWaitWindow.working(way.label),
  blocks: session.pixelVerbs.pieceGround().cels,
);
