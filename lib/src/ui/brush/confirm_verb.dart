import 'package:flutter/foundation.dart';

import '../session/canvas_adjust.dart';
import '../../services/last_stroke_slot.dart';
import 'brush_tool_state.dart';
import 'canvas_traces.dart';
import 'cel_text_commands.dart';
import 'selection_in_hand.dart';
import 'transform_tool_options.dart';

/// 🚨★★★**확정 — ONE verb.** Enter, the rail's ↵ button and the move tool's
/// 적용 are its doors.
///
/// 🗣️유저 2026-09-24 (confirm-button-Q2): 「입구 확실하게 안전하게 해서
/// **일반상태=마지막 스트로크 재입력, 변형도구=변형중이지 않으면 마지막 변형
/// 재실행, 변형중이면 확정**, 이런식으로 입구 확실하게 통일하면서」.
///
/// ↩️Enter committed an open box and nothing else, while 적용 replayed the
/// last transform first — one word, two verbs, which is what 유저 found as
/// 「구현이 안 된 것 같다」 (confirm-button, 09-15 정정).
///
/// ⛔[canConfirm] and [confirm] read ONE function, so a door that is lit
/// always does something and one that is grey never does.
class ConfirmVerb {
  ConfirmVerb({
    required this.selection,
    required this.traces,
    required this.text,
    required this.lastStroke,
    required this.tool,
    required this.transformOptions,
    required this.canvasAdjust,
    required this.landCanvasAdjust,
  });

  /// The canvas adjusted on the canvas (I-79) — the project on screen's,
  /// asked each time because the project on screen changes.
  final CanvasAdjust Function() canvasAdjust;

  /// Lands it (`landCanvasAdjust`) — behind the app's wait window, which
  /// stands on the screen the caller hands in.
  final VoidCallback landCanvasAdjust;

  /// The canvas's selection, or a sheet's.
  final SelectionInHand selection;

  /// Every canvas's polygon trace — the canvas's and each viewer's (F-380).
  final CanvasTraces traces;

  /// The text the canvas holds (R9-rest).
  final CelTextCommands text;
  final LastStrokeSlot lastStroke;
  final ValueListenable<BrushToolState> tool;

  /// Not read here: 적용 reads the armed MODE to pick the replay
  /// (`CanvasSelectionCommands.recallFor`), so a door showing [canConfirm]
  /// has to hear it change.
  final ValueListenable<TransformToolOptions> transformOptions;

  /// Everything [canConfirm] depends on.
  Listenable get changes => Listenable.merge([
    selection,
    traces.changes,
    text,
    lastStroke,
    tool,
    transformOptions,
    canvasAdjust(),
  ]);

  bool get canConfirm => _action() != null;

  void confirm() => _action()?.call();

  VoidCallback? _action() {
    // A canvas being adjusted on the canvas is a step the user took into
    // its own mode (I-79): confirming lands it.
    if (canvasAdjust().isOpen) {
      return landCanvasAdjust;
    }
    // An open polygon outline is the newest thing a confirm can be closing,
    // and it is what the user is looking at (유저 확정 — 폴리곤 확정은 확정
    // 버튼으로) — on the canvas or in a viewer. So is a shape let go and
    // waiting for its angle (I-190-Q5): confirming lays it.
    if (traces.open case final trace?) {
      return trace.closeTrace;
    }
    // R9-rest: a text held by its box is what the user is in the middle
    // of, and confirming it lets go of it — what a click away does. (Held
    // by its LETTERS, Enter never gets here: it is a line break, the
    // field's.) ⛔Without this arm the door fell through to 재입력 and laid
    // the last stroke down under the text.
    if (text.holdsText) {
      return text.confirm;
    }
    // 변형도구 — or a transform still in play, whichever tool is up: a
    // session is the transform tool's work until it lands.
    if (tool.value.tool == CanvasTool.move || selection.isOpen) {
      final hand = selection.now;
      return hand.canApplyTransform ? hand.applyTransform : null;
    }
    return lastStroke.canReinput ? lastStroke.reinput : null;
  }
}
