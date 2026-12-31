import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';

import '../../services/wait_window.dart' show StepBehind;
import '../debug/key_trace.dart';
import '../editor_session_manager.dart';
import 'canvas_traces.dart';
import 'cel_text_commands.dart';
import 'selection_in_hand.dart';

/// 🚨★★★**UNDO AND REDO — ONE verb each, and every door opens the same
/// one.** Ctrl+Z / Ctrl+Y and whatever the user bound them to, the two- and
/// three-finger taps, a pen or mouse button mapped to them, and the tool
/// rail's ↶ ↷.
///
/// 🗣️H42 (유저 2026-09-24): 「두손가락 핑거로 언두랑 세손가락 리두가
/// 안먹히는거같으니 **다른부분도 조사해줘**」. The survey found the rail's two
/// buttons calling the DOCUMENT's undo straight past the questions every
/// other door asks: with a polygon trace open, Ctrl+Z took a vertex back and
/// ↶ an edit; inside a transform box, Ctrl+Z took one operation back and ↶
/// landed the whole transform and undid it (유저 2026-09-20: 「변형도구
/// 사용시 변형에 대한 조작마다 언두로 기록 … 확정하면 변형 하나로서의 언두만
/// 작동」 — undo, not a key); and with a pen mid-stroke ↶ still undid.
///
/// ⛔[canUndo] and [undo] read ONE function, as [ConfirmVerb]'s two do: a
/// door that is lit always does something and a grey one never does — but
/// for the few frames an edit waits to be known as one ([showsUndo]).
class HistoryVerbs {
  HistoryVerbs({
    required this.selection,
    required this.traces,
    required this.text,
    required this.session,
    required this.contactIsDown,
    required this.behindTheWaitWindow,
    required this.pastAnUnreadPicture,
  });

  /// The canvas's selection, or a sheet's.
  final SelectionInHand selection;

  /// Every canvas's polygon trace — the canvas's and each viewer's (F-380).
  final CanvasTraces traces;

  /// The text the canvas holds (R9-rest).
  final CelTextCommands text;
  final EditorSessionManager session;

  /// 🚨★★★**A VERB IN FLIGHT REFUSES UNDO AND REDO** — asked when a door
  /// opens, never folded into [canUndo]: a button that went grey under every
  /// stroke would flicker with the hand.
  ///
  /// 🗣️유저 2026-09-21 (F-173): 「**선 그리는 도중 언두가 작동함.** 선
  /// 말고도 **도구를 사용중이면 언두/리두 작동불가**하도록」.
  ///
  /// ⛔**A CONTACT DOWN IS THE WHOLE TEST, and the fact was already there**:
  /// the shell's census (`ContactCensus`) is fed by the global pointer route,
  /// and the autosave clock has read it as 「a stroke is in flight」 since
  /// F-1. A second way to ask 「is the user in the middle of something」 is
  /// how the two come to disagree ([[no-copy-to-share]]). ⛔But one held on
  /// its way has begun nothing (`ContactCensus.anyAtWork`). A lift the window
  /// never hears is the census's to learn of, not this door's (F-232).
  ///
  /// ⚠️It stands BEFORE the channels rather than beside them. They answer
  /// 「is this about the thing I am in the middle of?」 and each falls
  /// through when it is not; this one says the press is not a press at all
  /// yet, which is a different sentence and has to come first.
  ///
  /// ⚠️The census hears a lift LAST (the pointer router runs after every
  /// hit-test target), so a door that opens on its own lift must open after
  /// the lift has been heard, or it counts itself — the H42 failure.
  final bool Function() contactIsDown;

  /// Takes a document step behind the window its first run stood behind,
  /// while what it works out ahead runs (`stepBehindTheWaitWindow`).
  final Future<void> Function(StepBehind behind, VoidCallback step)
  behindTheWaitWindow;

  /// Takes a document step — an [undo] or a redo — past a picture it would
  /// not read this moment: asked of, and taken anew once it reads
  /// (`takePastAnUnreadPicture`).
  final Future<void> Function(
    Future<void> Function() take, {
    required bool undo,
  })
  pastAnUnreadPicture;

  /// Everything [canUndo] and [canRedo] depend on.
  Listenable get changes => Listenable.merge([
    selection,
    traces.changes,
    text,
    session.canvasAdjust,
    session.sheetPhotoHold,
    session.historyManager,
  ]);

  bool get canUndo => _undo() != null;

  bool get canRedo => _redo() != null;

  /// What the ↶ button shows — [canUndo], with the document's own answer as
  /// its button shows it ([HistoryManager.showsUndo]).
  bool get showsUndo =>
      _undoOfWhatIsOpen() != null || session.historyManager.showsUndo;

  /// What the ↷ button shows ([HistoryManager.showsRedo]).
  bool get showsRedo =>
      _redoOfWhatIsOpen() != null || session.historyManager.showsRedo;

  void undo() {
    if (contactIsDown()) {
      KeyTrace.refusedUnderAContact('undo');
      return;
    }
    _undo()?.call();
  }

  void redo() {
    if (contactIsDown()) {
      KeyTrace.refusedUnderAContact('redo');
      return;
    }
    _redo()?.call();
  }

  /// What is open first, the document last ([_undoOfWhatIsOpen]).
  VoidCallback? _undo() =>
      _undoOfWhatIsOpen() ??
      (session.canUndo ? () => _stepTheDocument(undo: true) : null);

  /// Undo means the thing the user is in the MIDDLE of, if there is one.
  ///
  /// While a polygon outline is open, it takes that trace's last vertex
  /// back (유저 확정). They are NOT document history: a trace of twenty
  /// taps would otherwise bury the twenty real edits under it, and the
  /// undo cap is 200. An open transform box answers the same way for its
  /// own operations (유저 2026-09-20).
  ///
  /// ⛔Each channel answers false once its own thing is back where it
  /// started, so undo falls straight through to the document — undo never
  /// becomes a dead key just because something was open a moment ago. And
  /// the document is LAST: asked first, it would land an open session and
  /// undo somebody else's edit while the user was still transforming.
  VoidCallback? _undoOfWhatIsOpen() {
    // 🗣️F-377 (유저 2026-10-17): 「변형 상태는 모두 기본적으로 그걸
    // 따르도록」 — a canvas or the camera's frame adjusted on the canvas
    // (I-79 · I-80) takes undo a grab at a time, as the open box below
    // does. Asked first, as 확정 asks it first (`ConfirmVerb`): it is a
    // mode the user stepped into over whatever was open.
    if (session.canvasAdjust.canStepBack) {
      return session.canvasAdjust.stepBack;
    }
    if (traces.open case final trace?) {
      return trace.undoTraceStep;
    }
    // 🚨★★★**AN OPEN TRANSFORM BOX TAKES UNDO THE SAME WAY** — 유저
    // 2026-09-20: 「**변형도구 사용시 변형에 대한 조작마다 언두로 기록**
    // 된단거야 … **확정하면 변형 하나로서의 언두만 작동**」.
    //
    // ⛔It answers false once the box stands as it opened, so undo falls
    // through to the document exactly as it does after the last vertex —
    // 「is this about the thing I am in the middle of?」 is one question with
    // one shape, asked twice.
    final hand = selection.now;
    if (hand.canUndoTransformStep) {
      return hand.undoTransformStep;
    }
    // F-377: a photo held on a sheet (I-97) wears the box's chrome and
    // keeps its law — a grab back at a time while held, ONE step once let
    // go (`HistoryRun`).
    if (session.sheetPhotoHold.canStepBack) {
      return session.sheetPhotoHold.stepBack;
    }
    // F-377: and a text held by its box (R9-rest) — what its box landed
    // goes back a step at a time while it is held, ONE once the box lets
    // go: its letters taken up, or the text let go of.
    if (text.canStepBack) {
      return text.stepBack;
    }
    // R9-rest: a text being TYPED answers the same way — a step back is a
    // word, a letter taken out, a change of setting — and falls through
    // once its letters stand as they were when the visit began. (Ctrl+Z
    // itself never gets here while the field holds the keyboard; this is
    // the rail's ↶ and the taps mapped to it, saying what the key says.)
    if (text.canUndoLetters) {
      return text.undoLetters;
    }
    return null;
  }

  VoidCallback? _redo() =>
      _redoOfWhatIsOpen() ??
      (session.canRedo ? () => _stepTheDocument(undo: false) : null);

  /// The mirror of [_undoOfWhatIsOpen]: a vertex the trace took back is put
  /// back before the document's redo. A transform box has no redo of its own
  /// — 유저 asked for its undo only.
  VoidCallback? _redoOfWhatIsOpen() {
    if (traces.toRedo case final trace?) {
      return trace.redoPolygonPoint;
    }
    if (text.canRedoLetters) {
      return text.redoLetters;
    }
    return null;
  }

  /// The document's own undo — or, with [undo] false, redo — behind the
  /// wait window its first run stood behind
  /// ([EditorSessionManager.historyStepBehind]), else at once.
  ///
  /// 🗣️a-resize-redo-moves-every-cel-on-the-ui-thread-Q1 (유저 2026-10-22:
  /// 「다시 하기도 대기 창 뒤에서 옮긴다」): a redo that runs a resize again
  /// moves every cel of the cut, as the first run did. 🗣️F-551-Q1 (유저
  /// 2026-11-04: 「전부 늘 띄운다」): and every step a heavy door took behind
  /// its window, its undo and redo every time.
  ///
  /// 🗣️F-615: a session still open lands FIRST, through 확정's own door
  /// ([SelectionInHand.landPendingMoveThen]) — behind the window
  /// where it lands on many cels — and the step is taken once that window
  /// is down. ↩️The history manager's hook landed it on the UI thread
  /// inside the press, so a range froze the screen with nothing on it; the
  /// hook still runs, and finds nothing left to land.
  ///
  /// 🚨A step whose cel would not read this moment stops before the history
  /// moves (`CelUnreadableNow`), and is asked of ([pastAnUnreadPicture]) —
  /// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-
  /// read-Q3 a (유저 2026-12-17): 취소 leaves the history where it stood,
  /// 다시 읽기 takes the step once it reads. ↩️It threw out of the press,
  /// the hand told nothing (card ⓐ, 공통 12-17).
  void _stepTheDocument({required bool undo}) =>
      selection.landPendingMoveThen(
        () => unawaited(
          pastAnUnreadPicture(
            () => _stepTheLandedDocument(undo: undo),
            undo: undo,
          ),
        ),
      );

  Future<void> _stepTheLandedDocument({required bool undo}) async {
    final step = undo ? session.undo : session.redo;
    final behind = session.historyStepBehind(undo: undo);
    if (behind == null) {
      step();
      return;
    }
    final history = session.historyManager;
    final asked = history.revision;
    await behindTheWaitWindow(behind, () {
      // A step that waited is taken only over the history it was asked
      // of, and never over work begun since ([HistoryManager.revision]).
      if (history.revision == asked &&
          !(history.pendingBeforeUndoRedo?.call() ?? false)) {
        step();
      }
    });
  }
}
