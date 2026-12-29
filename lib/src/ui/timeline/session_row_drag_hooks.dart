import '../../models/timeline_row_address.dart';
import '../editor_session_manager.dart';
import 'layer_row_drag.dart';

/// The row drags of [session] as a panel's rows take them — the timeline's,
/// the conte's and the effects panel's. A Shift press selects from the row
/// [standing] on (🗣️I-182).
///
/// 🗣️유저 2026-12-29, of the effects panel: 「지금 애초에 이펙트패널이
/// 타임라인이랑 동작 다른게 또 버그네. 선택범위로 여러개 선택 안된다던가.
/// 다 기존재료 쓰면 되는것들인데」. ↩️The two hosts each wrote these; the
/// panel made it three.
///
/// 🚨A host makes them ONCE (F-244): its rail keeps every row's drag wrapper
/// across an edit only while this is the same object. Nothing in it reads
/// the build it was made in: the verbs are the session's, and the closures
/// ask the session at the event.
///
/// 🚨A5-3② (유저 2026-08-22): 「스토리보드패널에서는 되긴 하는데 **통일이
/// 안 돼 있다** — 선택범위로 선택하고 이동하는 게 규칙인데 **그냥 바로
/// 드래그 작동**해버림」. ⑨'s law is ONE law, the cells' grammar transposed:
/// the first drag SELECTS, and a drag that starts INSIDE the selection
/// moves it.
///
/// 🚨EVERY ROW, WHATEVER IT IS. T5 (유저 2026-08-13): 「모든 셀은 선택범위
/// 자유롭게 규칙없이 가능하듯이 **모든 행은 자유롭게 규칙없이 선택가능.**
/// 지금 fx랑 fx멤버가 선택범위 안됨」 · 「셀과 같은문법으로 통일」; and the V
/// rows (유저 2026-08-29): 「v행트랙이든 뭐든 **선택범위는 작동하게**. 거기서
/// 드래그는 뭐 트랜지션은 불가로 남아있잖아? 그런식으로 **행에따라 불가는
/// 남아있지만 선택범위는 다 작동해야해**」. A row may refuse to MOVE — the
/// drop policy says which — never to be SELECTED.
///
/// [takesFiles]: a file from the pool over the layer area raises the caret a
/// moved row does (「레이어 영역(가로선) → 새 레이어」) AND the row it would
/// make, standing in that gap (라운드 2d 2부) — one verb, as the line and
/// the row are one answer.
TimelineRowDragHooks sessionRowDragHooks(
  EditorSessionManager session, {
  required TimelineRowAddress Function() standing,
  bool takesFiles = false,
}) {
  final drags = session.layerRowDragVerbs;
  final selection = session.rowSelectionVerbs;
  return TimelineRowDragHooks(
    drag: drags.inFlight,
    onBegin: drags.beginLayerRowDrag,
    onUpdate: drags.updateLayerRowDrag,
    onRowTarget: drags.updateLayerRowDropOnRow,
    // R5 #9: the V row re-orders TRACKS, and the track list is the
    // composite order (user, 2026-08-09).
    onTrackUpdate: drags.updateTrackRowDrag,
    onEffectUpdate: drags.updateEffectRowDrag,
    onEnd: drags.endLayerRowDrag,
    onCancel: drags.cancelLayerRowDrag,
    onPlacementHover: takesFiles ? session.showLayerPlacement : null,
    onPlacementLeave: takesFiles ? session.clearLayerPlacement : null,
    acceptsPlacement: takesFiles
        ? (displayLayers, slot, dropped) =>
              session.layerSlotDropOf(displayLayers, slot, dropped) != null
        : null,
    isInRowSelection: (subject) =>
        selection.rowIsSelected(timelineRowAddressOfDragSubject(subject)),
    onSelectBegin: (subject) =>
        selection.beginRowSelection(timelineRowAddressOfDragSubject(subject)),
    onShiftSelectBegin: (subject) => selection.beginRowSelectionFrom(
      standing(),
      timelineRowAddressOfDragSubject(subject),
    ),
    onSelectEnd: selection.endRowSelection,
    // I-39: what a picked-up row carries, named at the pointer.
    rowsActedOnBy: selection.rowsActedOnBy,
  );
}
