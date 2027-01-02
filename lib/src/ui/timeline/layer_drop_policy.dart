/// Where a row-order drag would land — the ONE answer, shared by every
/// surface that draws a rail.
///
/// Three things live here and nowhere else:
///
/// * **What travels.** A folder carries its subtree, an attach base carries
///   its group; both are contiguous runs of the stack, and the model already
///   knows where they start and end ([LayerFolderIndex],
///   [attachedGroupStartIndex]).
/// * **Which way is up.** The horizontal rail renders the stack REVERSED and
///   the sheet renders it raw. That direction is INFERRED from the two lists
///   rather than passed in: a flag would be a fourth place where a surface
///   gets its own opinion about which way the stack runs, and R9 #22 is what
///   that costs. So [stack] here is the stack as the surfaces list it
///   ([sectionedLayerOrder]): raw, a cut's rows may stand across its
///   sections (F-538), and no two rows would say which way the list runs.
/// * **Whether it may.** The proposed stack is handed to
///   [folderStructureProblem] — the structure validator that already exists.
///   A drop that would split a folder's run, mix an attach organizer with
///   ordinary rows, or make a cycle is refused by the same rule that refuses
///   it everywhere else, so this file invents no rule of its own.
/// * **What it ATTACHES and DETACHES** (P3). A slot strictly inside an
///   attach group means "ride this base"; leaving the group means "stop
///   riding it". See [_slotInsideGroup] for why those two tests are not the
///   same interval.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import '../../models/attached_layer_mount.dart';
import '../../models/attached_layer_resolve.dart';
import '../../models/attached_placement.dart';
import '../../models/conte_group.dart' show ridesTheConte;
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_folder.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/new_row_placement.dart';
import '../../models/timeline_row_address.dart';
import '../../services/editing/rows_left_by_a_delete.dart'
    show attachGroupAround;
import 'effect_lane_policy.dart' show parseEffectLaneId;
import 'number_lane.dart' show laneBearing;
import 'property_lane_model.dart' show PropertyLaneRow, TimelineDisplayRow;
import 'timeline_drag_preview.dart'
    show MediaPlacementPreview, TimelineDragPreview;
import 'timeline_row_edges.dart';
import 'timeline_section_policy.dart';

/// A legal landing: the cut's new stack order, and the rows whose folder
/// membership the drop changes.
class LayerDropPlan {
  const LayerDropPlan({
    required this.order,
    required this.movedIds,
    required this.folderIds,
    required this.joinedFolderId,
    this.attach = const LayerAttachDrop(),
  });

  /// The cut's layers, bottom → top, after the move.
  final List<LayerId> order;

  /// The rows that travelled — the whole run, whatever else of the stack
  /// flowed around it: what the move is restated by in a linked cut
  /// (`mirroredPlacementAfterMove`).
  ///
  /// ↩️Whoever landed a plan worked the run out again. A drag did it without
  /// the selection it carried: of rows dragged together, the held one alone
  /// moved in the linked cuts.
  final Set<LayerId> movedIds;

  /// The moved rows whose parent changes, to the folder they land in (null
  /// = out of every folder). Empty when the drop only re-orders.
  final Map<LayerId, LayerId?> folderIds;

  /// The folder the run lands INSIDE, for the caret's label ("이 폴더 안으로")
  /// — null at top level.
  final LayerId? joinedFolderId;

  /// The attach relationships this landing makes and breaks — the part of a
  /// drop that changes what a row IS rather than where it sits, and the part
  /// the caret has to say out loud before the release.
  final LayerAttachDrop attach;
}

/// The contiguous stack slice a drag on [movingId] carries.
///
/// `[start, endExclusive)` in [stack] order. A folder takes its subtree (and
/// sits directly above it — the folder invariant), an attach base takes its
/// whole group (R26 #36: the group is unsplittable), everything else takes
/// itself. An attach ROW takes only itself, which is what keeps it inside
/// its group.
///
/// ㊵ (유저 2026-08-12): 「선택범위로 레이어 여러개 선택하고 드래그하면 한
/// 레이어만 이동된다」. [alsoMoving] is the row SELECTION, and a selection that
/// contains [movingId] widens the run to span every selected row's own run —
/// so "what travels" stays ONE question with one answer, and every rule below
/// (what a slot may refuse, which side of a base, which folder is joined) goes
/// on reading the same two numbers.
///
/// ⚠️It is a SPAN, not a set: a row sitting between two selected ones travels
/// with them. That is the honest reading of a block move — the rows keep their
/// relative order — and it can only happen when the selection has a hole in it
/// (a filtered-out row), because a span is otherwise contiguous by
/// construction. It carries what it carries alone: a base in the span brings
/// its whole group, a folder its subtree. ↩️A base between two selected rows
/// went without the rows of its group past the span's end, which were left
/// riding it from afar (2027-01-01).
({int start, int endExclusive})? layerDragRun(
  List<Layer> stack,
  LayerId movingId, {
  Set<LayerId> alsoMoving = const {},
}) {
  final own = _ownDragRun(stack, movingId);
  if (own == null || alsoMoving.length <= 1 || !alsoMoving.contains(movingId)) {
    return own;
  }
  var run = _spanning([for (final id in alsoMoving) ?_ownDragRun(stack, id)]);
  while (true) {
    final whole = _spanning([
      for (var at = run.start; at < run.endExclusive; at += 1)
        _carriedFrom(stack, at),
    ]);
    if (whole == run) {
      return run;
    }
    run = whole;
  }
}

/// The one slice from the first of [runs] to the last.
({int start, int endExclusive}) _spanning(
  List<({int start, int endExclusive})> runs,
) => (
  start: runs.map((run) => run.start).reduce(math.min),
  endExclusive: runs.map((run) => run.endExclusive).reduce(math.max),
);

/// The row selection a drag of [movingId] carries, as it lands in the
/// place of a row of [landing] kind: only the rows that stand in that place
/// — one section, and in the camera section one rank ([_inOnePlace]) — and
/// the hand's row, or where it stands in another place, the row of those
/// nearest it in [stack]. Null where none stands there. A drag that carries
/// no selection ([layerDragRun]) is handed back as it is: where ONE row may
/// land is [_leavesSection]'s question.
///
/// 🗣️a-selection-across-sections-makes-an-empty-folder-Q1 (유저
/// 2026-11-23): 「줄마다 제 칸을 지킨다 — 디렉션 · 카메라 줄은 그림 폴더에
/// 안 든다」 — rows picked from the direction row down to a drawing row
/// made a folder holding nothing, and dragged onto a drawing folder they
/// moved only where the hand held a drawing row (검증 11-23 19:17). The
/// rows of another place stay where they stand, and which row the hand
/// holds says nothing. A5-4 is why a direction row has no place among the
/// drawing rows.
({LayerId movingId, Set<LayerId> alsoMoving})? selectionLandingIn(
  List<Layer> stack,
  LayerId movingId,
  Set<LayerId> alsoMoving,
  LayerKind landing,
) {
  if (alsoMoving.length <= 1 || !alsoMoving.contains(movingId)) {
    return (movingId: movingId, alsoMoving: alsoMoving);
  }
  final staying = <LayerId>{};
  int? handAt;
  for (var at = 0; at < stack.length; at += 1) {
    final row = stack[at];
    if (row.id == movingId) {
      handAt = at;
    }
    if (alsoMoving.contains(row.id) && _kindsInOnePlace(row.kind, landing)) {
      staying.add(row.id);
    }
  }
  if (handAt == null || staying.isEmpty) {
    return null;
  }
  if (staying.contains(movingId)) {
    return (movingId: movingId, alsoMoving: staying);
  }
  final from = handAt;
  int distance(LayerId id) =>
      (stack.indexWhere((row) => row.id == id) - from).abs();
  final nearest = staying.reduce(
    (a, b) => distance(b) < distance(a) ? b : a,
  );
  return (movingId: nearest, alsoMoving: staying);
}

/// What ONE row carries, before a selection has its say.
({int start, int endExclusive})? _ownDragRun(
  List<Layer> stack,
  LayerId movingId,
) {
  final index = stack.indexWhere((layer) => layer.id == movingId);
  return index < 0 ? null : _carriedFrom(stack, index);
}

/// The stack slice the row at [index] carries — [_ownDragRun] for a row
/// already found. A gap asks it too ([modelInsertionForSlot]): what a row
/// carries is what a line beside it has to clear.
({int start, int endExclusive}) _carriedFrom(List<Layer> stack, int index) {
  final moving = stack[index];
  if (moving.kind.groupsLayers) {
    final members = stack.subtreeMembersOf(moving.id);
    if (members.isEmpty) {
      return (start: index, endExclusive: index + 1);
    }
    final first = stack.indexWhere((layer) => layer.id == members.first.id);
    // The folder row sits directly above its members, so the run ends at
    // the folder itself.
    return (start: first, endExclusive: index + 1);
  }
  if (moving.attachedToLayerId == null &&
      stack.any((other) => other.attachedToLayerId == moving.id)) {
    return (
      start: attachedGroupStartIndex(moving.id, stack),
      endExclusive: attachedGroupEndIndex(moving.id, stack),
    );
  }
  return (start: index, endExclusive: index + 1);
}

/// The MODEL insertion index a display caret [slot] names.
///
/// [slot] is a gap in [displayRows]: 0 is before the first row, `length` is
/// after the last. Returns null when neither neighbour is a row of [stack]
/// (the caret is off in another owner's rows — the track's SE list, which
/// no cut-layer drag can reach), and when the one that is stands across
/// such rows from where the seat is ([_gapBordersItsSeat]).
int? modelInsertionForSlot({
  required List<Layer> stack,
  required List<Layer> displayRows,
  required int slot,
}) {
  final modelIndex = <LayerId, int>{
    for (var i = 0; i < stack.length; i += 1) stack[i].id: i,
  };
  int? indexOfDisplay(int at) => at < 0 || at >= displayRows.length
      ? null
      : modelIndex[displayRows[at].id];

  final before = indexOfDisplay(slot - 1);
  final after = indexOfDisplay(slot);
  if (before != null && after != null) {
    // 🚨F-312 (유저 2026-10-06): 「접혀있을땐 사이에 두는게 안되고 어태치에
    // 넣는거밖에 안됨」 — and F-31 before it (2026-08-24): 「보이는것중에서만
    // 이동하도록」.
    //
    // Adjacent ON SCREEN is not adjacent in the stack: a folded folder's
    // members and a folded base's riders sit between the two rows with no
    // row of their own. ⛔This answered `upper` alone — the seat directly
    // under the upper row — and under a folded group that seat is INSIDE it
    // (a folder sits above its members, a base above its below riders), so
    // the line between two rows dropped the run into a group nobody could
    // see. A gap is a move (유저 2026-08-09); joining is said ON the row.
    //
    // So the seat is under everything the upper row CARRIES. When the lower
    // row is itself one of those — an open folder's first member, a base's
    // nearest rider — nothing is hidden between them and `upper` stands.
    final upper = before > after ? before : after;
    final lower = before > after ? after : before;
    final under = _carriedFrom(stack, upper).start;
    return under > lower ? under : upper;
  }
  final only = before ?? after;
  if (only == null) {
    return null;
  }
  // An END slot: which end depends on which way this surface runs, and the
  // two lists say it without being asked.
  //
  // 🚨A5-3 (유저 2026-08-22) — **ASK THE ROWS OF THIS STACK, NOT THE ENDS OF
  // THE LIST.**
  //
  // > 「타임라인패널에서, **se레이어가 2개 있을경우 se행끼리 순서바꾸기가
  // > 안됐음** … 레이어 2개일땐 그냥 안되고 **3개일땐 2번째 레이어가
  // > 드래그가 안 되고 1번 3번은 됨.** 뭔가 이상한 규칙이 있는듯」
  //
  // ⛔This used to read `displayRows.first` and `displayRows.last`, which
  // works only when the surface shows THIS stack and nothing else. The
  // storyboard's rail does (it hands in the track's SE rows alone), so it
  // was right there and wrong on the timeline, whose display list is the
  // whole composed film — camera rows, then SE rows, then drawing rows.
  // The track's SE block sits in the MIDDLE, so both ends fell outside
  // `modelIndex`, `reversed` was forced to false, and the end-slot
  // arithmetic came out one seat short.
  //
  // 📐What that produced is exactly what the user counted: with two SE rows
  // every reachable landing collapsed onto 1 and the "already there" guard
  // refused both; with three the reachable set was {1, 2}, so the outer two
  // could still find a landing and the MIDDLE one could not.
  //
  // ★The rows of [stack] the display actually shows are the ones that know
  // which way it runs. When the ends already belong to the stack this picks
  // the same two rows, so every surface that was right stays right.
  int? firstModel;
  int? lastModel;
  for (final row in displayRows) {
    final at = modelIndex[row.id];
    if (at == null) {
      continue;
    }
    firstModel ??= at;
    lastModel = at;
  }
  final reversed =
      firstModel != null && lastModel != null && firstModel > lastModel;
  final atListEnd = before != null;
  // Past the end row is past what it carries, on whichever side that is
  // (F-312): a folded base at the foot of the rail has its below riders
  // under it, and the last line of the list is under those.
  final carried = _carriedFrom(stack, only);
  final seat = reversed == atListEnd ? carried.start : carried.endExclusive;
  return _gapBordersItsSeat(stack, seat, displayRows, slot) ? seat : null;
}

/// Whether the gap [slot] of [displayRows] lies against a row standing where
/// the seat [insertAt] of [stack] is ([_inOnePlace]) — the seat's place read
/// off the row below it, as a landing's is (`_Lift.below`).
///
/// 🗣️F-372 ② (검증 2026-10-23): a picture held on the rail's line between
/// the cut's Direction row and the track's SE rows raised the caret, and
/// let go there it became the top row of ACTION — under the SE rows.
/// Another owner's rows stand between this stack's rows on screen and
/// nowhere in [stack], so the line over them and the line under them named
/// ONE seat; the row is drawn on one side only, and the other line promised
/// a place it does not go. The track's transition row splits the camera
/// section the same way.
bool _gapBordersItsSeat(
  List<Layer> stack,
  int insertAt,
  List<Layer> displayRows,
  int slot,
) {
  final seated = insertAt > 0 ? stack[insertAt - 1] : stack[insertAt];
  return [
    if (slot > 0) displayRows[slot - 1],
    if (slot < displayRows.length) displayRows[slot],
  ].any((row) => _inOnePlace(row, seated));
}

/// Where a NEW row lands for the caret gap [slot] of [displayRows] — the
/// model index, or null where no new row may go.
///
/// The answers a moved row gets, asked for a row that is not in the stack
/// yet: the gap must name a place in [stack] ([modelInsertionForSlot]); it
/// must sit in the DRAWING section, read off the row below as a landing's
/// section is (`_Lift.below`) — a picture row let go between camera rows
/// would re-bucket into its own section, so the line would promise a place
/// it does not land; and it must not split an attach group
/// ([newRowPlacement] would carry the row past the group, and the line has
/// to be where the row goes).
///
/// A stack with no drawing row still has its drawing section: the one gap
/// where it stands ([_emptyDrawingSectionSlot]) takes the row, at the foot
/// of ACTION — under every row the stack has, as a cut's conte row is born
/// ([conteRowPlacement]).
/// 🗣️F-372 (유저 2026-10-17): 「액션란에 레이어 하나도 없을때 해당 빈공간에
/// 끌면 … 이미지 그립한거 드롭해도 아무 반응없음. 해당영역에 넣는거
/// 가능하게」 — every gap had a non-drawing row on both sides, so none of
/// them could take the row.
///
/// [stack] is the cut's as it stands, and so is the index: it is what the
/// row is inserted into. The answer is found in the list ([_newRowSeat]) and
/// read back into [stack], over the same row (F-538).
int? newRowInsertionForSlot({
  required List<Layer> stack,
  required List<Layer> displayRows,
  required int slot,
}) {
  final listed = sectionedLayerOrder(stack);
  final seat = _newRowSeat(listed, displayRows, slot);
  if (seat == null || seat == 0) {
    return seat;
  }
  return stack.indexWhere((layer) => layer.id == listed[seat - 1].id) + 1;
}

/// [newRowInsertionForSlot] in [stack] as the surfaces list it.
int? _newRowSeat(List<Layer> stack, List<Layer> displayRows, int slot) {
  if (!stack.any(_standsInTheDrawingSection)) {
    return slot == _emptyDrawingSectionSlot(displayRows)
        ? newRowPlacement(stack, 0).index
        : null;
  }
  final insertAt = modelInsertionForSlot(
    stack: stack,
    displayRows: displayRows,
    slot: slot,
  );
  if (insertAt == null) {
    return null;
  }
  final neighbour = insertAt > 0 ? stack[insertAt - 1] : stack.first;
  if (!_standsInTheDrawingSection(neighbour)) {
    return null;
  }
  return newRowPlacement(stack, insertAt).index == insertAt ? insertAt : null;
}

bool _standsInTheDrawingSection(Layer layer) =>
    timelineSectionForLayerKind(layer.kind) == TimelineSection.drawing;

/// The gap of [displayRows] where a drawing section with no row stands:
/// at the start of the raw order, which the drawing section opens — the
/// END of a list drawn reversed (the rail: camera on top, ACTION at the
/// foot), the START of one drawn as the model runs (the sheet: ACTION at
/// the left).
///
/// Which way the list runs is read off the rows at its two ends, as the
/// file's header says the direction is read: the sections keep one raw
/// order ([sectionedLayerOrder]), so the end that stands later in it is the
/// end the drawing section is not at. ⚠️The ENDS, unlike
/// [modelInsertionForSlot]'s rows of the stack: a track's rows are no rows
/// of the cut's stack, and with no drawing row they may be all the list
/// has. Null where both ends stand in the same place of that order — one
/// section, which cannot say which way it runs — and where there is no row
/// to stand by.
int? _emptyDrawingSectionSlot(List<Layer> displayRows) {
  if (displayRows.isEmpty) {
    return null;
  }
  final first = displayRows.first;
  final last = displayRows.last;
  if (_standsLaterInRawOrder(first, last)) {
    return displayRows.length;
  }
  return _standsLaterInRawOrder(last, first) ? 0 : null;
}

/// Whether [a] stands strictly later than [b] in the raw order — asked of
/// [sectionedLayerOrder], the order's one definition, which keeps two rows
/// of the same place in the order it is handed them.
bool _standsLaterInRawOrder(Layer a, Layer b) =>
    identical(sectionedLayerOrder([a, b]).first, b);

/// R5 #15: the plan for dropping [movingId] ON the row [targetId] rather
/// than in a gap between rows.
///
/// A caret lives between rows, and there are two intents it cannot express.
/// The inside of an EMPTY folder is one — with no members, "inside it" and
/// "outside, below it" are the same gap, which is why #14's empty folder
/// arrived with no door. The first attach rider on a base is the other: a
/// base with no riders has no inside either.
///
/// Both are the same gesture — you put the thing ON the thing — and the
/// answers come from what the target IS: a folder swallows, a drawing row
/// takes a rider, and an attach row takes the run into the group it rides
/// (F-312, [_joinRidersGroup]). Everything after that is
/// [resolveLayerDrop]'s, so the two paths cannot disagree about what is
/// legal.
LayerDropPlan? resolveLayerDropOnRow({
  required List<Layer> stack,
  required LayerId movingId,
  required LayerId targetId,

  /// ㊵: the row selection this drag carries, when [movingId] is in it.
  Set<LayerId> alsoMoving = const {},
}) {
  if (movingId == targetId) {
    return null;
  }
  final targetIndex = stack.indexWhere((layer) => layer.id == targetId);
  if (targetIndex < 0) {
    return null;
  }
  // What lands is what stands in the target's place ([selectionLandingIn]):
  // the rest of the selection is no part of the run, nor of what the target
  // could stand inside. Asked BEFORE the run is: the run of every row picked
  // may hold the target, and a drop onto what the run holds is refused.
  final kept = selectionLandingIn(
    stack,
    movingId,
    alsoMoving,
    stack[targetIndex].kind,
  );
  return kept == null
      ? null
      : _dropOnRowAt(stack, kept.movingId, targetIndex, kept.alsoMoving);
}

/// [resolveLayerDropOnRow] for the run [movingId] carries with
/// [alsoMoving], all of it standing in the place of the row at
/// [targetIndex].
LayerDropPlan? _dropOnRowAt(
  List<Layer> stack,
  LayerId movingId,
  int targetIndex,
  Set<LayerId> alsoMoving,
) {
  final run = layerDragRun(stack, movingId, alsoMoving: alsoMoving);
  if (run == null) {
    return null;
  }
  // Onto something the run carries — a folder onto one of its own members —
  // is a no-op, and would be a cycle if it were not.
  if (targetIndex >= run.start && targetIndex < run.endExclusive) {
    return null;
  }
  final target = stack[targetIndex];
  if (target.kind.groupsLayers) {
    // The TOP of the folder's members, which is the gap directly under the
    // folder row (the folder invariant puts the row above its members).
    return resolveLayerDrop(
      stack: stack,
      movingId: movingId,
      insertAt: targetIndex,
      forceJoinFolderId: target.id,
      alsoMoving: alsoMoving,
    );
  }
  if (isAttachedLayer(target)) {
    return _joinRidersGroup(stack, movingId, targetIndex, alsoMoving);
  }
  // ⑤ (user, 2026-08-12): 「어태치 장착 면은 두 행의 상대 위치가 정한다.
  // 아래에서 위로 붙이면 아래쪽 어태치여야 하는데 지금은 무조건 위쪽
  // 어태치가 된다」.
  //
  // A rider's side is a fact about the PICTURE — which of the two composites
  // over the other — so it has to be the side the row was already on. It was
  // written here as a constant `above`, which meant carrying a row up onto
  // its new base silently flipped it over that base.
  //
  // The stack position follows the same answer rather than being decided
  // separately: a below rider sits under its base, an above one over it, so
  // one comparison settles both and they cannot disagree.
  final fromBelow = run.start < targetIndex;
  return resolveLayerDrop(
    stack: stack,
    movingId: movingId,
    insertAt: fromBelow ? targetIndex : targetIndex + 1,
    // A group is in its base's folder: under the lowest row of a folder is
    // the folder's edge, which [_joinedFolderId] reads as out of it.
    forceJoinFolderId: target.folderId,
    forceMountBaseId: target.id,
    forceMountPlacement: fromBelow
        ? AttachedPlacement.below
        : AttachedPlacement.above,
    alsoMoving: alsoMoving,
  );
}

/// The plan for dropping [movingId]'s run ON the attach row at [riderIndex]:
/// it joins that row's group.
///
/// F-312 (유저 2026-10-06): 「어태치쪽에 가까우면 어태치, 아니면 사이 … 위아래
/// 어태치레이어가 있는 곳의, 기준레이어의 사이에 두고싶은건데 … 펼쳐져있으면
/// 사이에 넣는거밖에 안되고 **어태치의 마지막/위어태치 이렇게 두는게 안됨**」.
///
/// The gaps strictly inside a group already attach ([_slotInsideGroup]), so
/// the one seat no caret reaches is the group's OUTER EDGE — that gap is
/// also the first gap outside, and to a run that is not in the group it
/// means 「사이」. Between two groups it has to keep meaning that, or there
/// is no way left to put a row between them. So the edge is said the way a
/// first rider is: ON the row. Near the line is between, on the attach row
/// is attach.
///
/// The run lands on the row's OUTER side, away from the base — on the edge
/// row that is the group's new last row, where a row added from the menu
/// goes too ([newAttachedRowIndex]), and on any other it is the gap a caret
/// names anyway.
///
/// ⛔Not the side the run came from (⑤, the rule next door). That one
/// answers which side of the base's PICTURE a rider takes; here the row
/// under the pointer already says it, and a run arriving from the base's
/// side could never become the last.
///
/// Null when the run already rides that base. There is nothing to join, so
/// where it sits is the gap's question, and F-31② splits the edge for it.
/// ⛔Mounting it again would also re-decide its timing mode — a mount picks
/// synced or free afresh — for a row that only moved.
LayerDropPlan? _joinRidersGroup(
  List<Layer> stack,
  LayerId movingId,
  int riderIndex,
  Set<LayerId> alsoMoving,
) {
  final rider = stack[riderIndex];
  final baseId = rider.attachedToLayerId;
  final baseIndex = stack.indexWhere((layer) => layer.id == baseId);
  final moving = stack.byId(movingId)!;
  final rides = attachGroupBaseOf(moving, stack);
  // A dangling link names no group to join.
  if (baseIndex < 0 || rides == baseId) {
    return null;
  }
  final above = riderIndex > baseIndex;
  return resolveLayerDrop(
    stack: stack,
    movingId: movingId,
    insertAt: above ? riderIndex + 1 : riderIndex,
    forceJoinFolderId: rider.folderId,
    forceMountBaseId: baseId,
    forceMountPlacement: above
        ? AttachedPlacement.above
        : AttachedPlacement.below,
    alsoMoving: alsoMoving,
    // The pointer is in the row it dropped on, which is not the run's own
    // group: a run that rides another base lets go of it here rather than
    // being read as still touching it at the edge.
    pointer: PointerInRow(rider.id),
  );
}

/// Where a row drag's pointer stands, which splits a boundary caret in half
/// (F-31②, [_pointerHalf]).
///
/// 🗣️F-393 (검증 2026-11-16): three answers, not a nullable id. "Past the
/// rows" and "no pointer to offer" were one null, so a row carried past the
/// end of the list stayed in the group it was let go of.
sealed class RowPointer {
  const RowPointer();
}

/// In the rows of [layerId]: its own row, or a lane twirled down under it.
///
/// The row need not be one the drop's stack holds: a track's SE row and
/// the transition row are on the rail and in no cut.
final class PointerInRow extends RowPointer {
  const PointerInRow(this.layerId);

  final LayerId layerId;
}

/// Past either end of the rail, over no row at all.
final class PointerPastTheRows extends RowPointer {
  const PointerPastTheRows();
}

/// The plan for dropping [movingId]'s run at [insertAt] in [stack], or null
/// when the landing is refused.
///
/// Refused: a slot inside the run's own span, a landing in another SECTION
/// (the display re-buckets by kind, so it would spring back), anything
/// [folderStructureProblem] rejects — and a landing that leaves the stack
/// exactly as it found it, which is no landing at all (④, see [_lands]).
LayerDropPlan? resolveLayerDrop({
  required List<Layer> stack,
  required LayerId movingId,
  required int insertAt,

  /// R5 #15: the folder the run joins, overriding the gap's own answer.
  /// Only [resolveLayerDropOnRow] passes it — it is how "inside this
  /// folder" gets said at all when the folder has no members to sit among,
  /// and that a rider is in the folder of the row it was let go on.
  LayerId? forceJoinFolderId,

  /// R5 #15: the base the run mounts on, for the same reason — a base with
  /// no riders yet has no inside for a caret to land in.
  LayerId? forceMountBaseId,

  /// ⑤: which side of that base's picture the rider takes. Only
  /// [resolveLayerDropOnRow] passes it, and it reads the answer off the two
  /// rows' relative position — a gap says its own side ([_slotInsideGroup]),
  /// but a drop ON a row has no gap to ask.
  AttachedPlacement forceMountPlacement = AttachedPlacement.above,

  /// ㊵: the row selection this drag carries, when [movingId] is in it.
  Set<LayerId> alsoMoving = const {},

  /// F-31②: where the POINTER stands, which splits a boundary caret in
  /// half — see [_pointerHalf]. Null from every caller that has no pointer
  /// (the menu moves, the tests), and each membership's own rule stands:
  /// the closed interval for a group, the row below for a folder.
  RowPointer? pointer,
}) {
  final lift = _liftIfLanding(
    stack,
    movingId,
    insertAt,
    alsoMoving: alsoMoving,
    pointer: pointer,
  );
  if (lift == null) return null;
  final joinedFolderId = forceJoinFolderId ?? _joinedFolderId(lift);
  final folderIds = _folderChanges(lift, joinedFolderId);
  final attach = _attachPlan(
    lift,
    forceMountBaseId: forceMountBaseId,
    forceMountPlacement: forceMountPlacement,
  );
  if (attach == null) return null;
  final placed = _placed(lift, folderIds, attach);
  // ④, said by what the landing CHANGES ([_lands]): the stack as it was is
  // no landing — whichever gap was asked, and whether a row was named.
  if (listEquals(placed, stack)) return null;
  // Validated WITH the attach change applied: dropping a plain row among a
  // 공정 organizer's members is legal precisely because it becomes one of
  // that base's attach rows, and the validator has to see that to agree.
  if (folderStructureProblem(placed) != null) return null;
  return LayerDropPlan(
    order: [for (final layer in placed) layer.id],
    movedIds: lift.carriedIds,
    folderIds: folderIds,
    joinedFolderId: joinedFolderId,
    attach: attach,
  );
}

/// The run lifted out of the stack, against the rest: everything a landing
/// is judged against.
class _Lift {
  const _Lift({
    required this.stack,
    required this.moving,
    required this.carried,
    required this.carriedIds,
    required this.rest,
    required this.restInsertAt,
    required this.pointer,
  });

  factory _Lift.of(
    List<Layer> stack,
    LayerId movingId,
    ({int start, int endExclusive}) run,
    int insertAt,
    RowPointer? pointer,
  ) {
    final carried = stack.sublist(run.start, run.endExclusive);
    return _Lift(
      stack: stack,
      moving: stack.byId(movingId)!,
      carried: carried,
      carriedIds: {for (final layer in carried) layer.id},
      rest: [
        for (var i = 0; i < stack.length; i += 1)
          if (i < run.start || i >= run.endExclusive) stack[i],
      ],
      // The insertion point, restated against the list the run was lifted
      // out of: everything above the run slid down by its length.
      restInsertAt: insertAt <= run.start
          ? insertAt
          : insertAt - carried.length,
      pointer: pointer,
    );
  }

  final List<Layer> stack;
  final Layer moving;
  final List<Layer> carried;
  final Set<LayerId> carriedIds;
  final List<Layer> rest;
  final int restInsertAt;
  final RowPointer? pointer;

  /// SECTIONS: the row below the slot decides which one we are in (the
  /// bottom of the stack is the first section by construction).
  Layer? get below => restInsertAt > 0 ? rest[restInsertAt - 1] : null;
  Layer? get above => restInsertAt < rest.length ? rest[restInsertAt] : null;
}

/// The lift, or null when the slot is no landing for this run or would
/// take it out of its section.
_Lift? _liftIfLanding(
  List<Layer> stack,
  LayerId movingId,
  int insertAt, {
  required Set<LayerId> alsoMoving,
  required RowPointer? pointer,
}) {
  final whole = layerDragRun(stack, movingId, alsoMoving: alsoMoving);
  if (whole == null || !_lands(whole, insertAt, stackLength: stack.length)) {
    return null;
  }
  // The place the gap stands in, asked with all the selection carries
  // lifted: the rows of another place stay ([selectionLandingIn]).
  final asked = _Lift.of(stack, movingId, whole, insertAt, pointer);
  final landing = asked.below ?? asked.above;
  final kept = landing == null
      ? (movingId: movingId, alsoMoving: alsoMoving)
      : selectionLandingIn(stack, movingId, alsoMoving, landing.kind);
  if (kept == null) {
    return null;
  }
  final run = layerDragRun(
    stack,
    kept.movingId,
    alsoMoving: kept.alsoMoving,
  )!;
  final lift = _Lift.of(stack, kept.movingId, run, insertAt, pointer);
  return _leavesSection(lift) ? null : lift;
}

/// Whether [insertAt] is a slot [run] can be put down in at all: on the
/// stack, and not inside the run itself.
///
/// ④ (user, 2026-08-12): 「드래그 시작 시 자기 행 위에 뜨는 강조선 삭제 —
/// 위치가 실제로 바뀌는 상황에서만 뜬다」. A run lifted out and put back in
/// its own place used to resolve to a plan whose order was the order it
/// started with, so the caret was drawn the instant a drag began —
/// announcing a move nobody had made yet.
///
/// ↩️That was said HERE, by POSITION: a run owns the gaps at both its ends,
/// and both were refused before anything was asked of them (with an
/// exemption for a drop ON a row, whose intent — ride this base, go inside
/// this folder — is real where the row already sits). F-312 (user,
/// 2026-10-08): 「가장 바깥에 있는 어태치레이어는 그게 적용안됨. 적용되도록하고
/// 다른 곳에서도 법 다른거있으면 통일」 — the outermost attach row's own
/// outer gap is where it is LET GO (the half F-31② gives the row past the
/// boundary), and a position test refused that as the no-op it looks like;
/// so did a folder's bottom member's. ④ is said by what a landing CHANGES
/// now ([resolveLayerDrop]): the stack as it was is no landing, a row let go
/// where it stands is one — on a gap or on a row alike.
bool _lands(
  ({int start, int endExclusive}) run,
  int insertAt, {
  required int stackLength,
}) =>
    insertAt >= 0 &&
    insertAt <= stackLength &&
    (insertAt <= run.start || insertAt >= run.endExclusive);

/// 🚨A5-4: the RANK travels with the section. Inside the camera section the
/// three kinds have a fixed order (camera on top, then transition, then
/// direction), so 「디렉션 = 디렉션끼리만」 is the same sentence as "may not
/// cross a section", one level down.
///
/// ⚠️This is also what made the move IRREVERSIBLE. The section is read off
/// the row BELOW the slot, so one gap answers differently depending on
/// which side is asked — a Direction row could climb past the camera and
/// then find the single gap that would put it back refused, because that
/// gap's `below` is a drawing row. Comparing the rank refuses the climb
/// itself, and the pair stops being asymmetric because neither direction
/// is legal.
bool _leavesSection(_Lift lift) {
  final neighbour = lift.below ?? lift.above;
  if (neighbour == null) return false;
  return !_inOnePlace(neighbour, lift.moving);
}

/// Whether two rows stand in one place of the order: one section, and in
/// the camera section one rank — the place a landing may not leave (A5-4),
/// and the place a line must lie against ([_gapBordersItsSeat]).
bool _inOnePlace(Layer a, Layer b) => _kindsInOnePlace(a.kind, b.kind);

/// [_inOnePlace], of the rows' kinds — what a place is made of.
bool _kindsInOnePlace(LayerKind a, LayerKind b) =>
    timelineSectionForLayerKind(a) == timelineSectionForLayerKind(b) &&
    timelineCameraSectionRank(a) == timelineCameraSectionRank(b);

/// MEMBERSHIP: the folder the slot sits inside is the folder of the row
/// BELOW it — a member names its own folder, and a folder row (whose run
/// has just ended) names its parent. One formula covers both, and the ends:
/// nothing below means top level.
///
/// …except on the BOUNDARY of the folder the run already sits in, which is
/// split in half by where the pointer stands, as a group's boundary is
/// ([_pointerHalf]). F-312 (user, 2026-10-08): 「뺴기랑 어태치내에서
/// 젤밑으로 두기 이렇게 나뉘어있는데 … 다른 곳에서도 법 다른거있으면 통일」 —
/// a folder's bottom edge said 「out」 to its own members whatever the
/// pointer was over, so the bottom of the folder could not be reached from
/// inside it at all. With the pointer still in the folder's rows the member
/// stays in; past them it goes out. Rows from outside keep the formula — a
/// line beside a folder is beside it, and the folder ROW is the way in.
///
/// ⚠️An EMPTY folder cannot be entered this way, and no formula could:
/// with no members, "inside it" and "outside, below it" are the SAME slot.
/// Landing in one takes an explicit intent — the caret hovering the folder
/// ROW — which is the drag's business, not the order's.
LayerId? _joinedFolderId(_Lift lift) {
  final own = lift.moving.folderId;
  if (own != null && !lift.carriedIds.contains(own)) {
    bool inFolder(Layer row) =>
        row.id == own || lift.rest.isInsideFolder(row.folderId, own);
    final sides = _sidesOfSlot(lift.rest, lift.restInsertAt, inFolder);
    if (_pointerHalf(lift, sides, inFolder) ?? false) {
      return own;
    }
  }
  return lift.below?.folderId;
}

/// Rows whose parent travels WITH them keep pointing at it; only the run's
/// own top-level rows change hands.
Map<LayerId, LayerId?> _folderChanges(_Lift lift, LayerId? joinedFolderId) => {
  for (final layer in lift.carried)
    if (_changesFolder(lift, layer, joinedFolderId)) layer.id: joinedFolderId,
};

bool _changesFolder(_Lift lift, Layer layer, LayerId? joinedFolderId) {
  final parent = layer.folderId;
  final parentTravels = parent != null && lift.carriedIds.contains(parent);
  return !parentTravels && parent != joinedFolderId;
}

typedef _Mount = ({
  LayerId layerId,
  LayerId baseId,
  AttachedPlacement placement,
});
typedef _Target = ({LayerId baseId, AttachedPlacement placement});

/// ATTACH (P3): the run's OWN group first — a row already inside one keeps
/// its base while the landing still KEEPS the group (F-31②: at the
/// boundary that is the half the pointer is in), which is what makes
/// re-ordering within a group an ordinary move. An ORGANIZER folder answers
/// its base here too, so a 공정 folder can be repositioned inside its group.
///
/// ⚠️Passing the pointer here changes no OUTCOME today, and that is a
/// proof rather than an oversight: a slot that touches this group cannot
/// be strictly inside another one (the neighbour that puts it in this
/// group is not in that one), so [_slotInsideGroup] is null either way
/// and the run detaches instead of mounting. It is asked with the pointer
/// anyway because it is the same question as the detach test, and two
/// spellings of one question is how they drift apart.
///
/// Then the group the slot is strictly INSIDE, which can only be another
/// one (a slot touching this run's own group answered above). R5 #15:
/// dropping ON a drawing row names the base outright. It reads the same as
/// landing inside an existing group — the checks in [_mountsOn] are the
/// ones that matter — but it reaches the case a gap cannot: a base whose
/// group is still empty.
LayerAttachDrop? _attachPlan(
  _Lift lift, {
  required LayerId? forceMountBaseId,
  required AttachedPlacement forceMountPlacement,
}) {
  final moving = lift.moving;
  final ownBase = attachGroupBaseOf(moving, lift.stack);
  final keepsOwnGroup = ownBase != null && _slotKeepsGroup(lift, ownBase);
  final inside = keepsOwnGroup
      ? null
      : _slotInsideGroup(lift.rest, lift.restInsertAt, ownBase: ownBase);
  final staying = _joiningWithTheirs(lift);
  final joining = [
    if (inside != null)
      (target: inside, rows: _ofNoneOf(inside.baseId, lift, lift.carried))
    else if (forceMountBaseId != null)
      // Let go ON the base, what rides it already is asked with the rest: a
      // conte's may not be let go on it ([ridesTheConte]), and the gap under
      // the pointer takes it.
      (
        target: (baseId: forceMountBaseId, placement: forceMountPlacement),
        rows: lift.carried,
      )
    else
      ...staying,
  ];
  final mounts = <_Mount>[];
  for (final (:target, :rows) in joining) {
    final mounted = _mountsOn(lift, target, rows);
    if (mounted == null) return null;
    mounts.addAll(mounted);
  }
  final detachIds = _detachIds(lift, mounts);
  // A row riding the conte is never let go (I-73-one-head-Q1,
  // [ridesTheConte]): a landing that would take one off it — out on its
  // own, or onto another base — is no landing.
  final leaving = {...detachIds, for (final mount in mounts) mount.layerId};
  if (lift.carried.any(
    (layer) => leaving.contains(layer.id) && ridesTheConte(layer, lift.stack),
  )) {
    return null;
  }
  return LayerAttachDrop(
    mounts: mounts,
    sideChanges: [
      for (final (:target, rows: _) in staying)
        for (final change in _sideChanges(lift, target))
          if (mounts.every((mount) => mount.layerId != change.layerId)) change,
    ],
    detachIds: detachIds,
  );
}

/// Of a run put down where rows it carries stay in the group they ride, the
/// rows that ride that base from then on: all of it between two rows of the
/// group, and at the group's edge those as far out as the last that rides —
/// a group is one run (R26 #36), and every carried row rides, whoever holds
/// the run ([_ridersOf]).
///
/// ↩️The held row's group alone was asked, and the rows carried with it into
/// the group rode nothing there: they stood in the midst of it, or between
/// it and the one that had held them (2027-01-01).
List<({_Target target, List<Layer> rows})> _joiningWithTheirs(_Lift lift) => [
  for (final baseId in {for (final row in lift.carried) ?row.attachedToLayerId})
    if (!lift.carriedIds.contains(baseId) && _slotKeepsGroup(lift, baseId))
      if (_slotSideOfBase(lift.rest, lift.restInsertAt, baseId)
          case final side?)
        (
          target: (baseId: baseId, placement: side),
          rows: _ofNoneOf(baseId, lift, _rowsAsFarAsTheirs(lift, baseId)),
        ),
];

/// Those of [rows] that are not of [baseId]'s group yet. One that is only
/// moves: a mount picks synced or free afresh ([_joinRidersGroup]).
List<Layer> _ofNoneOf(LayerId baseId, _Lift lift, List<Layer> rows) => [
  for (final row in rows)
    if (attachGroupBaseOf(row, lift.stack) != baseId) row,
];

List<Layer> _rowsAsFarAsTheirs(_Lift lift, LayerId baseId) {
  final sides = _sidesOfSlot(
    lift.rest,
    lift.restInsertAt,
    (row) => _groupBaseOfRow(lift.rest, row, ownBase: baseId) == baseId,
  );
  bool rides(Layer row) => row.attachedToLayerId == baseId;
  return lift.carried.sublist(
    sides.below ? 0 : lift.carried.indexWhere(rides),
    sides.above ? null : lift.carried.lastIndexWhere(rides) + 1,
  );
}

/// Staying in the group still has a DIRECTION: crossing the base's picture
/// turns an above row into a below one (the same rule an organizer folder
/// reads off the stack). Nothing else about the attachment moves.
///
/// Every carried row that rides the base turns — the selection carried
/// with the held row included ([LayerAttachDrop.sideChanges], F-322), and
/// what a folder holds, whether it rides itself or not. ↩️The held row had
/// to ride: of a folder that files the base's rows and rides nothing itself
/// (the conte's structure gives a cut such) the rows went under the base
/// and said over it (01-01, 1.0.1 too).
List<({LayerId layerId, AttachedPlacement placement})> _sideChanges(
  _Lift lift,
  _Target target,
) => [
  for (final layer in lift.carried)
    if (layer.attachedToLayerId == target.baseId &&
        layer.attachedPlacement != target.placement)
      (layerId: layer.id, placement: target.placement),
];

/// ⑦ (user, 2026-08-12): 「폴더도 드래그 드롭으로 어태치 장착 가능(동일
/// 규칙). 불가능한 경우는 「어태치 폴더 안에 폴더」 구조뿐이고 그때는
/// 안내문을 낸다」.
///
/// A folder with something in it does not become a rider — an organizer
/// folder IS its members riding one base ([attachOrganizerBaseOf]) — so a
/// folder run mounts the rows it carries and the folder follows by
/// derivation. That is why this is a LIST of riders rather than "the moved
/// row".
///
/// ↩️**AND AN EMPTY ONE DOES** (F-139, 유저 2026-09-18). It has no leaf to
/// carry the relation, so the folder row carries it — see [_mountsOn].
/// ⛔That was never an exception anyone asked for: ⑦ said 「동일 규칙」 and
/// named exactly one impossible shape, which was lifted in 2026-08-29.
///
/// 🪦⑦ used to exclude one more shape here — a folder carrying a folder,
/// because «an organizer folder is FLAT». That ban lived in the model
/// (`attachOrganizerBaseOf` read DIRECT members, so a nested folder made
/// an organizer impure) and 유저 2026-08-29 lifted it: nothing about
/// drawing required it, and plain folders already nest. The walk reads
/// the subtree's leaves now, so a carried folder is just structure and
/// its leaves are the riders.
/// 🚨★★★**EMPTY IS NOT A REFUSAL, AND THAT IS F-139.** Empty is 「there is
/// nothing INSIDE to ride」, which only a folder can say. 「This run cannot
/// ride at all」 — a run that brings a group of its own, which would make
/// the relation chain — is [_mountsOn]'s `carriesAttaches`, a question of
/// its own. They were one answer (`const <Layer>[]` for both) and the
/// caller read it as a refusal, so an empty folder could not be attached.
/// 유저 2026-09-18: 「폴더에 내용물이 있으면 … 드래그드롭으로 어태치
/// 장착되는데 **아무것도 없으면 안되. 규칙 다른거 두지않도록**」.
///
/// ★EVERY carried row rides, whoever holds the run — a plain row, a
/// folder, a selection of them (F-436②, 유저 2026-10-21: 「여러 레이어
/// 드래그로 한 레이어에 어태치장착 가능. 지금은 한 레이어만 드래그해야
/// 장착가능」). ↩️A plain row rode only when it travelled alone, so a
/// selection was refused outright — the selection's size deciding the law
/// (CLAUDE.md 절대명령 2), which nobody asked for: the arm predates the
/// selection carry (㊵) and meant 「a base that brings its riders」, which
/// `carriesAttaches` already refuses.
List<Layer> _ridersOf(List<Layer> carried) =>
    carried.where((layer) => !layer.kind.groupsLayers).toList();

/// The mounts of [rows], of the slice, onto [target], or null when they
/// cannot join that group — letting them land there anyway would split a
/// group that is unsplittable (R26 #36). The edges of the group are still
/// open, so "next to it" stays reachable.
///
/// ⛔What did NOT change with ⑦'s lift: every leaf must still be an attach
/// of the SAME base — 「a레이어 어태치 안에 있는 모든거는 a에 대한
/// 어태치여야해」. [canMountLayerOnBase] is where each rider answers for
/// itself. No chaining: a row that carries attaches of its own is a base,
/// and a base inside another group would make the relation chain.
List<_Mount>? _mountsOn(_Lift lift, _Target target, List<Layer> rows) {
  final base = lift.stack.byId(target.baseId)!;
  final riders = _ridersOf(rows);
  final carriesAttaches = lift.stack.any(
    (other) => rows.any((row) => row.id == other.attachedToLayerId),
  );
  if (carriesAttaches) {
    return null;
  }
  if (riders.isEmpty) {
    // An EMPTY folder (F-139). There is no leaf to carry the relation, so
    // the folder ROW carries it — which is not a new way to be attached:
    // `attachGroupBaseOf` reads a row's own `attachedToLayerId` BEFORE it
    // derives one from leaves, and this is the case that field is for on a
    // folder. The moment a row lands inside, the derivation agrees with it.
    //
    // ⛔It is not put through [canMountLayerOnBase]: that predicate asks
    // 「may this DRAWING row ride that base」 (「on the riding side the same
    // drawing-kind rule applies」), and a folder is not riding as a picture
    // — it is naming its group. Forcing it through would mean loosening a
    // drawing rule to admit something that was never a drawing.
    if (rows.isNotEmpty && !canCarryAttachedLayers(base)) {
      return null;
    }
    return [
      for (final folder in rows)
        if (rows.every((other) => other.id != folder.folderId))
          (
            layerId: folder.id,
            baseId: target.baseId,
            placement: target.placement,
          ),
    ];
  }
  if (riders.any((row) => !canMountLayerOnBase(row: row, base: base))) {
    return null;
  }
  return [
    for (final row in riders)
      (layerId: row.id, baseId: target.baseId, placement: target.placement),
  ];
}

/// DETACH is the same question asked of every attach row that TRAVELS: its
/// base did not come along, and the landing no longer touches its group
/// (user 2026-08-07: dragging an attach row out detaches it rather than
/// refusing the drag). One rule covers the row the pointer held and the
/// rows carried inside an organizer folder.
Set<LayerId> _detachIds(_Lift lift, List<_Mount> mounts) {
  final mountedIds = {for (final mount in mounts) mount.layerId};
  return {
    for (final layer in lift.carried)
      if (layer.attachedToLayerId != null &&
          !lift.carriedIds.contains(layer.attachedToLayerId) &&
          !mountedIds.contains(layer.id) &&
          !_slotKeepsGroup(lift, layer.attachedToLayerId!))
        layer.id,
  };
}

/// The stack with the run put down in its slot, each carried row settled.
List<Layer> _placed(
  _Lift lift,
  Map<LayerId, LayerId?> folderIds,
  LayerAttachDrop attach,
) {
  final mountById = {for (final mount in attach.mounts) mount.layerId: mount};
  return [
    ...lift.rest.sublist(0, lift.restInsertAt),
    for (final layer in lift.carried)
      _settled(layer, folderIds, attach, mountById[layer.id]),
    ...lift.rest.sublist(lift.restInsertAt),
  ];
}

Layer _settled(
  Layer layer,
  Map<LayerId, LayerId?> folderIds,
  LayerAttachDrop attach,
  _Mount? mount,
) {
  var next = folderIds.containsKey(layer.id)
      ? layer.copyWith(folderId: folderIds[layer.id])
      : layer;
  final turned = attach.sideChanges
      .where((change) => change.layerId == layer.id)
      .firstOrNull;
  if (mount != null) {
    next = next.copyWith(
      attachedToLayerId: mount.baseId,
      attachedPlacement: mount.placement,
    );
  } else if (turned != null) {
    next = next.copyWith(attachedPlacement: turned.placement);
  } else if (attach.detachIds.contains(layer.id)) {
    next = next.copyWith(attachedToLayerId: null);
  }
  return next;
}

/// Where a row has to LAND for a MENU detach — the placement half of "어태치
/// 해제", or null when clearing the pointer is the whole edit.
///
/// A detached row left INSIDE its old group's run would cut that run in two:
/// the group span is derived by CONTIGUITY, so every attach row past the
/// detached one would silently fall out of its own group (its `addAttach`
/// insertions, its unlink slice, its drag run all read the shorter span).
/// The row therefore steps just past the group's outer edge on the side it
/// was already on — the shortest move that keeps the run whole.
///
/// The 공정 ORGANIZER folder is the second reason to move: its identity is
/// "nothing but one base's attach rows", so a detached row left inside one
/// makes the folder quietly stop being an organizer, bringing back the fx
/// lanes and the arrow it exists to suppress.
///
/// Null when neither applies — the outermost row on its side, in no
/// organizer. Then nothing has to move, and nothing does.
int? detachLandingIndex(List<Layer> stack, LayerId layerId) {
  final index = stack.indexWhere((layer) => layer.id == layerId);
  if (index < 0) {
    return null;
  }
  final baseId = stack[index].attachedToLayerId;
  final baseIndex = baseId == null
      ? -1
      : stack.indexWhere((layer) => layer.id == baseId);
  if (baseId == null || baseIndex < 0) {
    return null; // Not attached, or a dangling link: no group to step out of.
  }
  final organizer = stack.folderById(stack[index].folderId);
  final inOrganizer =
      organizer != null && attachOrganizerBaseOf(organizer, stack) == baseId;
  if (index > baseIndex) {
    final groupEnd = attachedGroupEndIndex(baseId, stack);
    return !inOrganizer && index == groupEnd - 1 ? null : groupEnd;
  }
  final groupStart = attachedGroupStartIndex(baseId, stack);
  return !inOrganizer && index == groupStart ? null : groupStart;
}

/// The attach group [row] belongs to, named by its base — what a slot's
/// neighbours answer with.
///
/// [ownBase] is the base of the row being DRAGGED: while its only attach row
/// is off the list, the base row would otherwise stop reading as a base and
/// a lone attach row could not be moved from above its base to below it.
///
/// A folder whose only row is off the list is the group's still where it
/// stands among the rows of it ([attachGroupAround]), as the landing keeps
/// it. ↩️It was no one's: a row let go ON the folder it is in was let go of
/// its base there, in the midst of the group (2027-01-02, 1.0.1 too).
LayerId? _groupBaseOfRow(List<Layer> stack, Layer row, {LayerId? ownBase}) {
  final group = attachGroupBaseOf(row, stack);
  if (group != null) {
    return group;
  }
  if (row.id == ownBase ||
      stack.any((other) => other.attachedToLayerId == row.id)) {
    return row.id;
  }
  return row.kind.groupsLayers ? attachGroupAround(row, stack)?.base : null;
}

/// The group the slot at [insertAt] sits STRICTLY INSIDE — both neighbours
/// in the same group — with the side of the base it lands on.
///
/// Strictly inside is what MAKES an attach, and the strictness is the whole
/// safety of it: the slots at a group's two outer edges stay ordinary moves,
/// so a row can always be placed next to a group without joining it, and
/// passing above or below one commits nothing. (Joining AT an edge is said
/// ON the edge row — F-312, [_joinRidersGroup].) The price is that a base with
/// no attach rows yet has no inner slot at all — mounting the FIRST one is
/// the Layer menu's job ("위/아래 레이어에 장착"), the same way an empty
/// folder cannot be entered by stepping.
({LayerId baseId, AttachedPlacement placement})? _slotInsideGroup(
  List<Layer> rest,
  int insertAt, {
  LayerId? ownBase,
}) {
  if (insertAt <= 0 || insertAt >= rest.length) {
    return null;
  }
  final below = _groupBaseOfRow(rest, rest[insertAt - 1], ownBase: ownBase);
  final above = _groupBaseOfRow(rest, rest[insertAt], ownBase: ownBase);
  if (below == null || below != above) {
    return null;
  }
  final baseIndex = rest.indexWhere((layer) => layer.id == below);
  if (baseIndex < 0) {
    return null;
  }
  // Above or below the BASE's picture, read off the stack the way an
  // organizer folder's arrow already reads it.
  return (
    baseId: below,
    placement: insertAt > baseIndex
        ? AttachedPlacement.above
        : AttachedPlacement.below,
  );
}

/// Which side of [baseId]'s picture the slot at [insertAt] lands on, or null
/// when that base is not in [rest] to be measured against.
AttachedPlacement? _slotSideOfBase(
  List<Layer> rest,
  int insertAt,
  LayerId baseId,
) {
  final baseIndex = rest.indexWhere((layer) => layer.id == baseId);
  if (baseIndex < 0) {
    return null;
  }
  return insertAt > baseIndex
      ? AttachedPlacement.above
      : AttachedPlacement.below;
}

typedef _Sides = ({bool below, bool above});

/// Which of the slot's two neighbours are [inGroup]'s.
///
/// One walk, because every question a slot gets asked about a group is some
/// reading of this pair: TOUCHES is either side, strictly INSIDE is both,
/// and the boundary that F-31② splits in half is exactly one.
_Sides _sidesOfSlot(
  List<Layer> rest,
  int insertAt,
  bool Function(Layer row) inGroup,
) => (
  below: insertAt > 0 && inGroup(rest[insertAt - 1]),
  above: insertAt < rest.length && inGroup(rest[insertAt]),
);

/// Which half of a BOUNDARY the pointer stands in: true for the group's own
/// rows, false for the rows past them — or null where there is no half to
/// stand in (the slot is not on the boundary, or no pointer was handed),
/// and each membership's own rule answers.
///
/// 🚨ONE reading for every membership a run can keep across a boundary:
/// the attach group ([_slotKeepsGroup]) and the folder ([_joinedFolderId]).
/// F-312 (user, 2026-10-08) asked for exactly that — 「다른 곳에서도 법
/// 다른거있으면 통일」 — after a folder's edge turned out not to split at all.
///
/// The half is not new geometry: the gap has a row on either side of it,
/// and the one the pointer is IN is the answer. Inside the group's rows —
/// a base, a folder's own row — keeps; the row past them lets go.
///
/// 🗣️F-393 (검증 2026-11-16): past them is every row that is not the
/// group's — a row the stack does not hold too — and no row at all, past
/// the rail's end. ↩️A row missing from the rest was read as one the drag
/// carries, and past the end as no pointer: a row at the top of its
/// section, under a track's SE row, and one at the end of the list stayed
/// in the group (or folder) they were let go of.
bool? _pointerHalf(
  _Lift lift,
  _Sides sides,
  bool Function(Layer row) inGroup,
) {
  if (sides.below == sides.above) {
    return null;
  }
  return switch (lift.pointer) {
    null => null,
    PointerPastTheRows() => false,
    PointerInRow(:final layerId) => _rowIsOnTheInside(lift, layerId, inGroup),
  };
}

/// Whether [rowId], the row the pointer stands in, is on the group's side
/// of a boundary ([_pointerHalf]).
bool _rowIsOnTheInside(
  _Lift lift,
  LayerId rowId,
  bool Function(Layer row) inGroup,
) {
  // The pointer is over a row this drag CARRIES: it moved with the run, so
  // it says nothing about which side of the boundary the run came to rest.
  if (lift.carriedIds.contains(rowId)) {
    return true;
  }
  for (final row in lift.rest) {
    if (row.id == rowId) {
      return inGroup(row);
    }
  }
  // A row the stack does not hold is in none of its groups.
  return false;
}

/// Whether a run landing at [insertAt] KEEPS its membership of [baseId]'s
/// group — the touch test, split in half at the boundary by where the
/// pointer stands.
///
/// F-31② (user, 2026-08-29): 「어태치 경계에 커서 가면 가로선 생기는 거,
/// 그걸 커서 위치에 따라 영역을 반으로 나눠서 어태치 안쪽이면 어태치 유지한
/// 채로 외곽에 두는 로직, 바깥쪽이면 어태치 해제하는 로직」.
///
/// The boundary gap is one caret with two meanings: it is both the group's
/// outer edge and the first slot outside. The predicate this replaces
/// (`_slotTouchesGroup`) answered the closed interval — the edge always
/// kept the row, on the reasoning that a row already in the group keeps
/// its membership at the edges while a row from outside has to be put
/// clearly INSIDE before it joins. That made the second meaning
/// unsayable, and leaving a group meant travelling one row further than
/// the picture suggested.
///
/// 🚨ONE function, asked by BOTH sites. "Does the run keep its own group"
/// and "does this attach row detach" are the same question, and they were
/// on their way to answering it differently — a closed interval here and a
/// split boundary there. `_slotTouchesGroup` was this with a null pointer,
/// so it is this with a null pointer.
///
/// The lift's pointer is null when the drag has no pointer to offer (a
/// menu move, a test), and then the old closed interval stands: no
/// information is not a reason to detach.
bool _slotKeepsGroup(_Lift lift, LayerId baseId) {
  bool inGroup(Layer row) =>
      _groupBaseOfRow(lift.rest, row, ownBase: baseId) == baseId;
  final sides = _sidesOfSlot(lift.rest, lift.restInsertAt, inGroup);
  return (sides.below || sides.above) &&
      (_pointerHalf(lift, sides, inGroup) ?? true);
}

/// The gap [steps] away from the item at [index].
///
/// An item occupies the gaps [index] and `index + 1` and NEITHER is a move,
/// so a step down has to clear the second one. That asymmetry is the whole
/// reason this is a named function: stated inline as `index + steps` it
/// reads correct and silently refuses every downward drag.
int slotForSteps(int index, int steps, int count) {
  final slot = steps > 0 ? index + 1 + steps : index + steps;
  return slot.clamp(0, count);
}

/// The rail rows that are fx GROUP headers of [layerId], in display order,
/// with the row index each sits at.
///
/// The chain's slots are counted in THESE while the pointer's travel is
/// counted in rail rows, and the two differ exactly when a chain is twirled
/// open — which is when someone is most likely to be re-ordering it.
List<({int rowIndex, EffectId effectId})> effectHeaderRowsOf(
  List<TimelineDisplayRow?> rows,
  LayerId layerId,
) => [
  for (final (index, row) in rows.indexed)
    if (row != null && row.layer.id == layerId)
      if (effectHeadedBy(row.lane) case final effectId?)
        (rowIndex: index, effectId: effectId),
];

/// The effect [lane] is the group header of: none for a parameter's lane, a
/// group that is no effect, or no lane at all.
EffectId? effectHeadedBy(PropertyLaneRow? lane) {
  final parsed = lane != null && lane.isGroupHeader
      ? parseEffectLaneId(lane.laneId)
      : null;
  return parsed?.parameterId == null ? parsed?.effectId : null;
}

/// The rail rows that are LAYER rows, in display order, with the row index
/// each sits at — the layer list a caret can actually land in.
///
/// 🚨F-31 (유저 2026-08-24: 「보이는것중에서만 이동하도록」). This is
/// [effectHeaderRowsOf]'s problem one list up, and it bites harder: travel
/// is counted in rail ROWS while a slot indexes the LAYER list, and those
/// two lists part company in BOTH directions. A collapsed folder or attach
/// group contributes layers and no rows; a twirled-open layer contributes
/// rows and no layers. Adding rail-row travel to a layer index therefore
/// ran the caret ahead of the cursor as soon as either happened — and past
/// a folded group the caret's slot named a gap no visible row draws, so the
/// line went missing entirely.
///
/// Handing THIS list to the drop policy is also what makes the landing
/// right: with only visible rows in it, the gap after a folded folder has
/// the next VISIBLE row on its far side, and [modelInsertionForSlot] seats
/// a line between two visible rows clear of whatever is folded between
/// them — after the folder's members instead of among them. (↩️F-312: the
/// second half was promised here before it was true. The seat it named was
/// the top of the folded group.)
List<({int rowIndex, Layer layer})> layerRowsOf(List<TimelineDisplayRow> rows) {
  final layers = <({int rowIndex, Layer layer})>[];
  for (var index = 0; index < rows.length; index += 1) {
    final row = rows[index];
    if (!row.isLane) {
      layers.add((rowIndex: index, layer: row.layer));
    }
  }
  return layers;
}

/// WHERE gap [slot] sits in the drawn row list — the first row of the unit
/// it stands before, or the end of the list for the gap after the last.
///
/// 🚨A layer's UNIT is its own row and its lanes, and a gap stands between
/// units, never inside one. The rail opens a layer's lanes after its row
/// and the sheet before it (R9 #23: 「further from the layer means applied
/// later」, read the same both ways), so on the sheet a unit begins at its
/// first lane. ↩️It stood at the layer's own row, which is the rail's case
/// alone: on the sheet a file's caret and silhouette stood between a
/// layer's lanes and its column (10-25).
///
/// 🚨Named because THREE things need it and they must not drift: the caret
/// measures its distance from this edge ([nearestLayerGap]), the silhouette
/// row is inserted AT it ([rowsWithSilhouette]), and the line a row draws
/// stands at its unit's ends ([linesBeyondRow]) — read off the same walk
/// ([displayRowUnitAt]). Written twice, a line and a row that are supposed
/// to mark the same gap would eventually mark different ones.
///
/// ⚠️This sentence was FALSE for one round (2026-09-12, caught by the audit):
/// the function was added and the caret left holding its own copy of the
/// same ternary, so the comment described an extraction that had not
/// happened. Naming a thing is not the same act as making everyone use it.
int displayIndexForGap(List<TimelineDisplayRow> rows, int slot) {
  final layers = layerRowsOf(rows);
  return slot < layers.length
      ? displayRowUnitAt(rows, layers[slot].rowIndex).first
      : rows.length;
}

/// The run of rows the row at [at] stands for among [count] rows — itself
/// and the rows on either side of it [owns] claims — as its first and
/// last.
///
/// 🚨ONE walk for every rail's units — a row and the lanes it heads
/// ([ownsTheLane]), the storyboard's V row and its track group. The
/// timeline's and the storyboard's open lanes AFTER the row that heads them
/// and the sheet BEFORE it (R9 #23), and which way is read off the rows,
/// never stated.
({int first, int last}) rowUnitAround(
  int at,
  int count,
  bool Function(int index) owns,
) {
  var first = at;
  while (first > 0 && owns(first - 1)) {
    first -= 1;
  }
  var last = at;
  while (last + 1 < count && owns(last + 1)) {
    last += 1;
  }
  return (first: first, last: last);
}

/// Whether [address] is a lane the row at [head] stands for: every lane of
/// a layer row's layer, and an fx chain header's own parameters.
bool ownsTheLane(TimelineRowAddress head, TimelineRowAddress? address) {
  if (address is! LaneRowAddress) {
    return false;
  }
  return switch (head) {
    LayerRowAddress(:final layerId) => address.layerId == layerId,
    LaneRowAddress(:final layerId, :final laneId) =>
      address.layerId == layerId &&
          switch (parseEffectLaneId(laneId)) {
            (:final effectId, parameterId: null) =>
              parseEffectLaneId(laneBearing(address.laneId))?.effectId ==
                  effectId,
            _ => false,
          },
    _ => false,
  };
}

/// The run [rows] draws for the row at [at] ([rowUnitAround]).
({int first, int last}) displayRowUnitAt(
  List<TimelineDisplayRow> rows,
  int at,
) {
  final head = rows[at].address;
  return rowUnitAround(
    at,
    rows.length,
    (index) => ownsTheLane(head, rows[index].address),
  );
}

/// Where a row's two lines stand: [lead] before it, to where its unit begins,
/// and [trail] after it, to where the unit ends — both none while its lanes
/// are shut — and [start] and [end], where those two stand along the rail,
/// whose rows end at [rail].
///
/// [rail] is what a line's word stands inside (F-393 ②): past the rail's
/// rows a word is drawn on nothing, and is cut off there.
typedef RowLinesBeyond = ({
  double lead,
  double trail,
  double start,
  double end,
  double rail,
});

/// How far past the row at [at] its two lines stand where [edges] lay the
/// rows, its [unit] being what it stands for.
///
/// 🚨The row draws the lines, so it must be told how far its unit reaches.
/// A line drawn at the row's own edge stood between the row and its lanes:
/// under the rail's last row and its chain's last header while the drop
/// landed past their lanes, and inside every unit with lanes open on the
/// sheet (10-25).
RowLinesBeyond linesBeyondRow(
  TimelineRowEdges edges,
  int at,
  ({int first, int last}) unit,
) => (
  lead: edges.startOf(at) - edges.startOf(unit.first),
  trail: edges.startOf(unit.last + 1) - edges.endOf(at),
  start: edges.startOf(unit.first),
  end: edges.startOf(unit.last + 1),
  rail: edges.total,
);

/// The rows the files held over the layer area would make, top first, and
/// the gap they stand in — what [rowsWithSilhouette] draws.
///
/// ⚠️[rows] compares as the list it is, not by what is in it. A slice is
/// read again only when the preview it comes from changed — and that
/// preview's own `==` reads its rows whole.
typedef LayerAreaSilhouette = ({int slot, List<Layer> rows});

/// The [LayerAreaSilhouette] [preview] stands, or null: a file over a ROW
/// stands none, and no other drag does.
///
/// 🚨What the grids draw ([rowsWithSilhouette]) AND what they are built
/// again for, and only then (`TimelinePanel`). They do not listen to the
/// preview channel — it steps per pointer move — so a silhouette nothing
/// rebuilt them for was never drawn: the caret stood in its gap and the row
/// did not (10-25, found writing the test of the edges it is drawn on).
LayerAreaSilhouette? layerAreaSilhouetteOf(TimelineDragPreview? preview) =>
    switch (preview) {
      MediaPlacementPreview(
        silhouetteSlot: final slot?,
        silhouetteRows: final rows,
      )
          when rows.isNotEmpty =>
        (slot: slot, rows: rows),
      _ => null,
    };

/// [rows] with the silhouette [preview] stands ([layerAreaSilhouetteOf]) in
/// its gap, or [rows] unchanged when it stands none.
///
/// 🚨★★★**DRAWN, NEVER COUNTED.** This runs AFTER the list the entrance
/// measures against has been taken, so the gap under the pointer is counted
/// on the rows WITHOUT this one. Count it and every row below shifts by one
/// under a still pointer, so the gap it came from stops being the gap it is
/// over and the caret jumps a row per pixel — the cost the decision named
/// (유저 2026-09-12, Q2: 「끄는 동안 행이 오르내린다」).
List<TimelineDisplayRow> rowsWithSilhouette(
  List<TimelineDisplayRow> rows,
  TimelineDragPreview? preview,
) {
  final silhouette = layerAreaSilhouetteOf(preview);
  if (silhouette == null) {
    return rows;
  }
  final at = displayIndexForGap(rows, silhouette.slot);
  return [
    ...rows.take(at),
    for (final row in silhouette.rows)
      TimelineDisplayRow.layer(row, layerIndex: silhouette.slot),
    ...rows.skip(at),
  ];
}

/// The gap among the LAYER rows on screen nearest a pointer standing
/// [along] the strip [edges] lay them on — the caret a drag that holds no
/// row raises (a file from the pool).
///
/// 유저 2026-08-12 ④: the line is where the cursor is — the nearest
/// boundary between layer rows: between their UNITS ([displayIndexForGap]).
/// ↩️This said 「Lanes only ever trail the layer they belong to」, the
/// rail's case alone (10-25).
int nearestLayerGap(
  List<TimelineDisplayRow> rows,
  double along,
  TimelineRowEdges edges,
) {
  // ⚠️[displayIndexForGap] walks the rows again per slot, so this is n² in
  // the rows ON SCREEN — a windowed rail, tens of them. Paid on purpose:
  // the alternative is this loop keeping its own copy of where a gap sits,
  // which is exactly the drift the named function exists to stop.
  final slots = layerRowsOf(rows).length;
  var nearest = 0;
  var nearestDistance = double.infinity;
  for (var slot = 0; slot <= slots; slot += 1) {
    final edge = edges.startOf(displayIndexForGap(rows, slot));
    final distance = (along - edge).abs();
    if (distance < nearestDistance) {
      nearest = slot;
      nearestDistance = distance;
    }
  }
  return nearest;
}

/// One dragged row's view of the rail: the layer rows on screen, where the
/// row sits among them, and the two answers a travel needs.
///
/// It exists so the rail and the x-sheet ask the same object rather than
/// each doing the same arithmetic — the arithmetic they were each doing is
/// what F-31 is (see [layerRowsOf]), and one of them getting fixed alone is
/// how it would come back.
class LayerRowCaret {
  LayerRowCaret._(this._drawn, this.rows, this.slot);

  /// Null when [movingId] has no row in this pass — the held row pinned
  /// outside the window, which has nothing to count from.
  static LayerRowCaret? of(List<TimelineDisplayRow> rows, LayerId movingId) {
    final onScreen = layerRowsOf(rows);
    final slot = onScreen.indexWhere((row) => row.layer.id == movingId);
    return slot < 0 ? null : LayerRowCaret._(rows, onScreen, slot);
  }

  /// Every rail row, lanes included — what the pointer stands in.
  final List<TimelineDisplayRow> _drawn;

  final List<({int rowIndex, Layer layer})> rows;

  /// The dragged row's index among [layers] — its own gap, and the caret's
  /// `slotBefore`.
  final int slot;

  /// The layers a drop may land between: the ones with a row on screen.
  List<Layer> get layers => [for (final row in rows) row.layer];

  /// Whether the row draws the line PAST it: the rail's last, or the last
  /// before a row that draws none — a row that takes no drop (the camera's,
  /// the transitions') draws no line, so the seat at a section's far end
  /// before one is its last row's to draw.
  ///
  /// 🗣️F-423 (유저 2026-10-20) on the sheet: its drawing columns can end at
  /// the camera's, and a drawing column carried onto them landed at that
  /// end with no line drawn anywhere.
  bool get drawsTheGapAfter =>
      slot == rows.length - 1 || !rows[slot + 1].layer.kind.reordersInCut;

  /// The gap a travel of [rowSteps] RAIL rows lands on.
  ///
  /// A travel that passes no layer row is the row's own place, and its two
  /// gaps are told apart by [inRow] — the rail row the pointer stands in,
  /// counted from the row's top: past the row's own rows (its lanes too) it
  /// is the gap BELOW them. Both gaps are one seat to the drop, and neither
  /// used to be a landing; F-312's letting go where the row stands is one,
  /// and its line belongs on the side the pointer went, not always on top.
  int slotFor(int rowSteps, {int inRow = 0}) {
    final steps = rowStepsBetween(
      [for (final row in rows) row.rowIndex],
      rows[slot].rowIndex,
      rowSteps,
    );
    if (steps == 0 && inRow >= _ownRowCount) {
      return slot + 1;
    }
    return slotForSteps(slot, steps, rows.length);
  }

  /// How many rail rows the dragged row stands in from its own on: itself
  /// and the lanes twirled open after it, to where its unit ends
  /// ([displayRowUnitAt]) — on the sheet, which opens them before it,
  /// itself alone. ↩️It counted up to the next LAYER row, which on the sheet
  /// took the next layer's lanes for this one's (10-25).
  int get _ownRowCount =>
      displayRowUnitAt(_drawn, rows[slot].rowIndex).last +
      1 -
      rows[slot].rowIndex;

  /// The layer the ON-ROW band names, or null when the band is over a rail
  /// row that is not a layer row (a lane) — a lane holds no drop.
  Layer? onRowLayer(int? onRow) {
    if (onRow == null) {
      return null;
    }
    final targetRow = rows[slot].rowIndex + onRow;
    for (final row in rows) {
      if (row.rowIndex == targetRow) {
        return row.layer;
      }
    }
    return null;
  }

  /// Where the pointer stands: in a layer's rows — its own row or a lane
  /// twirled down under it — or past either end of the rail.
  ///
  /// The half of a boundary (F-31②) is read off THIS, not [onRowLayer]: a
  /// lane holds no drop, but it is still its layer's. Read as no row at
  /// all, the pointer over a row's own lanes let a folder's bottom member
  /// out of the folder where it stood, and over a neighbour's lanes it kept
  /// a row in a group it had left.
  ///
  /// 🗣️F-393 (검증 2026-11-16): past the ends is a place of its own, not
  /// "no pointer" — read as none, a row carried past the end of the list
  /// stayed in the group it was let go of.
  ///
  /// Over a row listed alone it stands wherever it goes: that list has no
  /// ends to carry it past, and what the row is in is not shown to be let go
  /// of — the layer panel's one row (유저 2027-01-02, 「지금 레이어 보기」)
  /// left its group so, carried anywhere at all.
  RowPointer pointerAt(int inRow) {
    final at = rows[slot].rowIndex + (rows.length == 1 ? 0 : inRow);
    return at >= 0 && at < _drawn.length
        ? PointerInRow(_drawn[at].layer.id)
        : const PointerPastTheRows();
  }
}

/// How many ENTRIES of [rowIndices] a travel of [rowSteps] rail rows from
/// [fromRowIndex] passes.
///
/// One walk for both lists that need it — the fx chain's headers and the
/// layer rows — because they are the same question asked of different rows,
/// and the layer half only ever got it wrong by not asking.
int rowStepsBetween(List<int> rowIndices, int fromRowIndex, int rowSteps) {
  final targetRow = fromRowIndex + rowSteps;
  var steps = 0;
  for (final rowIndex in rowIndices) {
    if (rowSteps > 0 && rowIndex > fromRowIndex && rowIndex <= targetRow) {
      steps += 1;
    } else if (rowSteps < 0 &&
        rowIndex < fromRowIndex &&
        rowIndex >= targetRow) {
      steps -= 1;
    }
  }
  return steps;
}

/// Where a caret stands among the fx headers a rail draws of ONE chain.
///
/// [headers] are those, in the rail's order: an effect in a folded folder has
/// none. [turned] is whether that order is the chain's the other way round,
/// as the sheet's is, and [slot] the gap of them the caret is in. The pointer
/// is in the rows of [under], and squarely on the header of the folder
/// [onto] — null where it is in no effect's, and on none.
typedef EffectCaret = ({
  List<EffectId> headers,
  bool turned,
  int slot,
  EffectId? under,
  EffectId? onto,
});

/// What letting a header drag go would make of a chain, and the folder it
/// was dropped ON — null where it goes into a gap.
typedef EffectDropPlan = ({List<LayerEffect> chain, EffectId? onto});

/// The chain a header drag drops on, after it — or null when the drop leaves
/// it as it is.
///
/// [moving] are the effects the drag carries, in the order they are to stand:
/// [chain]'s own among them leave their places, and one of another row's
/// arrives. 🗣️유저 2026-12-29: 「여러개 선택하고 이동하면 선택된것들이아니라
/// 한 fx만 움직여지네?」
///
/// They go into the folder dropped ON, first of what it holds, or into the
/// one their gap is in ([_folderOfEffectGap]) — a layer's two ways into its
/// folders, as an effect's folder is the layers' own (🗣️the-fx-system-grows-
/// with-its-users-Q3, 유저 2026-12-29: 「레이어 추가버튼의 폴더 그대로
/// 사용하면 될거같은데」).
///
/// The Transform group is in no list here: it is not a chain member, it is
/// where the chain ends, so nothing can be dropped past it.
EffectDropPlan? resolveEffectDrop({
  required List<LayerEffect> chain,
  required List<LayerEffect> moving,
  required EffectCaret at,
}) {
  final (:headers, :turned, :slot, :under, :onto) = at;
  final shown = turned ? [...headers.reversed] : headers;
  final gap = turned ? shown.length - slot : slot;
  final ids = [for (final effect in chain) effect.id];
  // Headers that stand otherwise than the chain does: refuse rather than
  // guess what the slot was counted in.
  if (moving.isEmpty ||
      gap < 0 ||
      gap > shown.length ||
      !listEquals(shown, [...ids.where(shown.contains)])) {
    return null;
  }
  if (onto != null) {
    final taken = _effectsLanded(
      chain,
      moving,
      at: ids.indexOf(onto) + 1,
      folderId: onto,
    );
    // One the folder has first already goes nowhere, over either half of
    // its header, as a layer over its folder's row does. ↩️It fell to the
    // gap over the upper half, which is out of the folder.
    return taken == null ? null : (chain: taken, onto: onto);
  }
  final below = gap < shown.length ? ids.indexOf(shown[gap]) : ids.length;
  final landed = _effectsLanded(
    chain,
    moving,
    // Right before the header under the gap, and so past what a folded
    // folder over it holds.
    at: below,
    folderId: _folderOfEffectGap(
      chain,
      above: gap > 0 ? chain[ids.indexOf(shown[gap - 1])] : null,
      below: below < chain.length ? chain[below] : null,
      under: under,
    ),
  );
  return landed == null ? null : (chain: landed, onto: null);
}

/// [chain] with [moving] at [at], in the folder [folderId] — those held by a
/// folder that moves with them stay in it. Null where that is [chain] as it
/// is, or a folder inside itself.
List<LayerEffect>? _effectsLanded(
  List<LayerEffect> chain,
  List<LayerEffect> moving, {
  required int at,
  required EffectId? folderId,
}) {
  final carried = {for (final effect in moving) effect.id};
  if (chain
      .ancestryOf(folderId)
      .any((folder) => carried.contains(folder.id))) {
    return null;
  }
  bool stays(LayerEffect effect) => !carried.contains(effect.id);
  final next = effectsInTheirOrder([
    ...chain.take(at).where(stays),
    for (final effect in moving)
      if (carried.contains(effect.folderId))
        effect
      else
        effect.copyWith(folderId: folderId),
    ...chain.skip(at).where(stays),
  ]);
  return listEquals(next, chain) ? null : next;
}

/// The folder the gap between [above] and [below] is in.
///
/// The gap past a folder's last effect is both the last place in it and the
/// first one after it, so the half of it the pointer stands in says which:
/// in it over the rows of what it holds ([under]), out of it past them —
/// F-31②'s halves ([_pointerHalf]), which part a layer's folders so.
EffectId? _folderOfEffectGap(
  List<LayerEffect> chain, {
  required LayerEffect? above,
  required LayerEffect? below,
  required EffectId? under,
}) {
  final after = below?.folderId;
  final before = above?.id == after ? after : above?.folderId;
  if (before == after || under == null) {
    return after;
  }
  final stoodIn = chain
      .where((effect) => effect.id == under)
      .firstOrNull
      ?.folderId;
  return chain.ancestryOf(stoodIn).any((folder) => folder.id == before)
      ? before
      : after;
}

/// The SE rows' plan: a flat permutation of the track's list. They carry no
/// folders and cannot interleave with a cut's rows (the display list
/// appends them), so the whole answer is an order.
List<LayerId>? resolveTrackSeDrop({
  required List<Layer> seLayers,
  required List<Layer> displayRows,
  required LayerId movingId,
  required int slot,
}) {
  final from = seLayers.indexWhere((layer) => layer.id == movingId);
  if (from < 0) {
    return null;
  }
  final insertAt = modelInsertionForSlot(
    stack: seLayers,
    displayRows: displayRows,
    slot: slot,
  );
  if (insertAt == null || (insertAt >= from && insertAt <= from + 1)) {
    return null;
  }
  final rest = [...seLayers]..removeAt(from);
  rest.insert(insertAt > from ? insertAt - 1 : insertAt, seLayers[from]);
  return [for (final layer in rest) layer.id];
}
