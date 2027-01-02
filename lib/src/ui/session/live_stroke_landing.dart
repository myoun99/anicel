import '../../services/history_manager.dart' show HistoryGestures;
import '../canvas/interactive_brush_edit_canvas_view.dart' show StrokeLander;
import '../canvas/view_hand.dart';

/// Where the canvas leaves the one verb a save needs: land the stroke the
/// pen is in the middle of — and, since the text tool (R9-rest), the text
/// the canvas is holding with it (`_CanvasPanelText.landBeside`): what
/// has not reached the cel yet, whichever tool it is in.
///
/// 🚨★★★**A SIBLING, NOT A NAME ON THE SESSION.** `SessionInternals` only
/// shrank — to nothing, and it was deleted (2026-09-28;
/// `the_session_collaborators_are_libraries_test` keeps it gone) — and its
/// rule still says what to do instead: 「a host name a collaborator needs is
/// either a ROLE, a SIBLING it takes by constructor, or code that moves INTO
/// the collaborator」. This is the sibling — `ProjectFileDoor` takes it, the
/// canvas fills it in, and nothing else has to know either of them exists.
///
/// 🚨★★★**WHY A SAVE WANTS IT AT ALL.** The store's save snapshot records
/// each cel's edit tick, and `BrushFrameStore.adoptSavedFile` refuses to
/// mark clean anything whose tick moved past it — so a stroke that lands
/// after the snapshot is correctly kept dirty for the NEXT save, and
/// correctly missing from the file the user just asked for. Pressing Ctrl+S
/// with the pen down did exactly that. 유저 2026-09-10: 「그냥 스트로크
/// 커밋시키고 저장로직 발동시키면 되는거아닌가?」
///
/// ⚠️Null whenever no canvas is mounted, which a headless save, a test, and
/// the moments between layer switches all really are: [landAll] lands
/// nothing there rather than making every caller ask first.
class LiveStrokeLanding {
  LiveStrokeLanding({HistoryGestures? gestures}) : _gestures = gestures;

  /// Where the ink of every sheet that is up says how what is held over it
  /// lands ([HistoryGestures.holds]): a sheet's windows come and go with its
  /// pages, and hold up no hand here. ↩️A save with the pen down on one left
  /// the line out of the file (card a-save-lands-the-pen-on-a-sheet-too).
  final HistoryGestures? _gestures;

  /// Held up by the mounted canvas view and taken back when it goes — see
  /// [InteractiveBrushEditCanvasView.strokeLander], which explains
  /// why taking it back is not optional. ⛔Counted ([ViewHand]), not the
  /// last word: the view built anew comes up before the one it replaces
  /// goes down, and the last word was the old one's null (F-419).
  final ViewHand<StrokeLander> lander = ViewHand();

  /// Lands what the hand has done: the stroke in flight, before anything is
  /// waited for — and done once what the engine still works out of it has
  /// landed too ([LandedNow.coming]).
  Future<void> landAll() async {
    final onSheets = _gestures?.landHeld();
    final onTheCanvas = lander.now?.call().coming;
    await onSheets;
    await onTheCanvas;
  }
}
