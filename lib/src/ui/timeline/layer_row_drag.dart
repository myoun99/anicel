/// Dragging a rail ROW to move it — the gesture half of the row-order
/// round, riding the policy P2a put down.
///
/// The rail row itself is the handle (user, 2026-08-07): no new column, and
/// the pen/touch split the timeline's edit gestures already use decides the
/// conflict — the rail scrolls along the SAME axis the drag runs, so
/// something has to. Pen and mouse move the row; a finger scrolls, unless
/// the input policy has been flipped to make touch edit like the pen.
///
/// Long-press is not an option here and never was: it does not fire at all
/// inside a scroll view (measured, R10).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import '../../models/layer_kind.dart';

import '../../models/layer.dart';
import '../../services/import/import_layer_spot.dart' show DroppedFiles;
import '../../models/layer_effect.dart' show EffectFolderQueries, EffectId;
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track_conte_row.dart' show trackIdOfConteRow;
import '../../models/track_id.dart';
import '../../models/track_transform_lane_carrier.dart'
    show trackIdOfTransformLaneCarrier;
import '../input/shift_press.dart';
import '../input/timeline_edit_pan.dart';
import '../theme/app_theme.dart' show AppShapes;
import '../widgets/drag_chip.dart';
import '../widgets/drag_chip_overlay.dart';
import '../widgets/drawn_icons.dart';
import '../widgets/followed.dart';
import 'axis_turn.dart'
    show extentAcross, offsetAlong, partAcross, sizeAlong, stripAcross;
import 'layer_drop_policy.dart';
import 'layer_label_controls.dart'
    show layerKindIcon, layerSectionLabelSlotWidth;
import 'memo_token.dart' show ByIdentity;
import 'number_lane.dart' show laneBearing;
import 'property_lane_model.dart';
import 'effect_lane_policy.dart' show effectGroupLaneId, parseEffectLaneId;
import 'held_row_pin.dart';
import 'row_control_surface.dart';
import 'still_row.dart';
import 'timeline_edge_auto_pan.dart' show edgeAutoPanApply;
import 'timeline_row_freeze.dart' show frozenRowsTravelFix;
import 'timeline_row_edges.dart';
import 'timeline_section_runs.dart'
    show timelineRowDeltaAt, timelineRowsAt;

/// WHAT a row drag is moving. Two kinds share the gesture, the caret and
/// the device policy; what differs is the list they are re-ordering, and
/// that difference belongs here rather than in two copies of the widget.
sealed class LayerRowDragSubject {
  const LayerRowDragSubject();

  /// Whether a caret raised for [other] belongs on rows of THIS subject's
  /// kind — one layer stack for layer rows, one layer's chain for effects
  /// (a Blur dragged on layer A must raise no caret on layer B).
  bool sharesLaneWith(LayerRowDragSubject other);

  /// Whether this is the row [rowId] names — the row an ON-ROW drop lights
  /// ([LayerRowDragState.onRowTarget]).
  bool namesRow(LayerId rowId) => false;
}

/// A rail ROW: the layer stack's own order.
final class LayerRowSubject extends LayerRowDragSubject {
  const LayerRowSubject(this.layerId);

  final LayerId layerId;

  /// A file over the layer area raises a new row's caret in this lane too.
  /// A storyboard S row's ([TrackSeRowSubject]) is a lane of its own
  /// track's, never this one.
  @override
  bool sharesLaneWith(LayerRowDragSubject other) =>
      (other is LayerRowSubject && other is! TrackSeRowSubject) ||
      other is MediaPlacementSubject ||
      other is MatteLinkSubject;

  @override
  bool namesRow(LayerId rowId) => rowId == layerId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerRowSubject && other.layerId == layerId;

  @override
  int get hashCode => Object.hash(LayerRowSubject, layerId);
}

/// An S row of the STORYBOARD rail: a [LayerRowSubject] to the session —
/// its drag, plan and commit are an SE row's wherever it is held — and a
/// caret lane of its own TRACK on the rail.
///
/// 🚨F-336 (유저 10-10: 「다양한 각도에서 근본/구조적으로 드래그 가로줄관련
/// 해결」): the storyboard lays one list of S rows per track, each counted
/// from 0, and a plain [LayerRowSubject] shares its lane with every layer
/// row — so a caret at the top of one track's S rows was drawn at the top
/// of every other track's, and on the timeline's first row too. The
/// timeline lays its S rows in the one list its layers are in, and keeps
/// the plain subject.
final class TrackSeRowSubject extends LayerRowSubject {
  const TrackSeRowSubject(this.trackId, super.layerId);

  final TrackId trackId;

  @override
  bool sharesLaneWith(LayerRowDragSubject other) =>
      other is TrackSeRowSubject && other.trackId == trackId;
}

/// A FILE from the pool over the layer area — not a row (유저 2026-09-11:
/// 「레이어 영역(가로선) → 새 레이어」). The caret it raises is a new row's,
/// so it shares the layer stack's lane; nothing lifts, because no row on
/// the rail is what the pointer holds.
final class MediaPlacementSubject extends LayerRowDragSubject {
  const MediaPlacementSubject();

  @override
  bool sharesLaneWith(LayerRowDragSubject other) => other is LayerRowSubject;

  @override
  bool operator ==(Object other) => other is MediaPlacementSubject;

  @override
  int get hashCode => (MediaPlacementSubject).hashCode;
}

/// A row's MATTE drawn out of its button onto the row it is to be shown
/// through (`LayerMatteButton`) — not a row, as a file is not: it lights
/// the one it is over ([LayerRowDragState.onRowTarget]) and lifts none.
final class MatteLinkSubject extends LayerRowDragSubject {
  const MatteLinkSubject();

  @override
  bool sharesLaneWith(LayerRowDragSubject other) => other is LayerRowSubject;

  @override
  bool operator ==(Object other) => other is MatteLinkSubject;

  @override
  int get hashCode => (MatteLinkSubject).hashCode;
}

/// A storyboard V ROW: the project's track order (R5 #9).
///
/// Its own kind rather than a [LayerRowSubject] over a carrier layer,
/// because the two must answer `sharesLaneWith` differently — a track
/// dragged on the storyboard must raise no caret among the SE rows one row
/// below it, and a carrier layer would have looked exactly like one.
///
/// The user's decision (2026-08-09): the track list IS the composite order,
/// so this drag moves the picture, not only the row.
final class TrackRowSubject extends LayerRowDragSubject {
  const TrackRowSubject(this.trackId);

  final TrackId trackId;

  @override
  bool sharesLaneWith(LayerRowDragSubject other) => other is TrackRowSubject;

  /// By its lane carrier, which holds the row's fx: an effect dropped ON it.
  @override
  bool namesRow(LayerId rowId) =>
      trackIdOfTransformLaneCarrier(rowId) == trackId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackRowSubject && other.trackId == trackId;

  @override
  int get hashCode => Object.hash(TrackRowSubject, trackId);
}

/// A storyboard CONTE row (I-73): one seat of its track's conte group, on
/// the track's axis.
///
/// 🗣️F-322 (유저 2026-10-09): 「선택범위 드래그로 어태치 조정」 · 「드래그로
/// 어태치 순서이동이라던가 … 다 되도록」. Its drag re-orders the group as the
/// timeline's drag of that seat's row does — in one cut, and the structure
/// law carries it to every cut of the track (`LayerRowDrag`).
///
/// Its own kind, as the V row's is: a caret raised for a seat belongs on its
/// own track's conte rows, and a [LayerRowSubject] — a layer row's — would
/// raise it among those too.
final class ConteSeatRowSubject extends LayerRowDragSubject {
  const ConteSeatRowSubject(this.rowId);

  /// The row's address ([trackConteRowId]).
  final LayerId rowId;

  @override
  bool sharesLaneWith(LayerRowDragSubject other) =>
      other is ConteSeatRowSubject &&
      trackIdOfConteRow(other.rowId) == trackIdOfConteRow(rowId);

  /// By its address: a drop ON a conte row lights the rail's row, never
  /// the one cut's layer the drag is planned on (I-99).
  @override
  bool namesRow(LayerId rowId) => rowId == this.rowId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConteSeatRowSubject && other.rowId == rowId;

  @override
  int get hashCode => Object.hash(ConteSeatRowSubject, rowId);
}

/// An fx GROUP HEADER: one layer's effect chain. The Transform group is
/// never a subject — it is not a chain member, it is where the chain ends.
final class EffectRowSubject extends LayerRowDragSubject {
  const EffectRowSubject(this.layerId, this.effectId);

  final LayerId layerId;
  final EffectId effectId;

  @override
  bool sharesLaneWith(LayerRowDragSubject other) =>
      other is EffectRowSubject && other.layerId == layerId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EffectRowSubject &&
          other.layerId == layerId &&
          other.effectId == effectId;

  @override
  int get hashCode => Object.hash(EffectRowSubject, layerId, effectId);
}

/// ANY lane row, as a SELECTION anchor — a transform lane, an fx parameter,
/// an effect header being spanned rather than re-ordered.
///
/// 🚨B4-3 (유저): 「행의 **다른 fx끼리 넘어서 선택범위가 불가능.** 그 너머의
/// 다른 행 선택해야 그때서야 가능. **이런 다른규칙 삭제좀하자고.**」
///
/// ⚠️It answers [sharesLaneWith] false for everything, and that is the whole
/// difference: this subject can be selected FROM and never re-ordered, so it
/// must raise no caret anywhere. [EffectRowSubject] stays for the rows that
/// really do move a chain — being re-orderable is a capability some lanes
/// have, not a second kind of row.
final class LaneRowSubject extends LayerRowDragSubject {
  const LaneRowSubject(this.layerId, this.laneId);

  final LayerId layerId;
  final String laneId;

  @override
  bool sharesLaneWith(LayerRowDragSubject other) => false;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LaneRowSubject &&
          other.layerId == layerId &&
          other.laneId == laneId;

  @override
  int get hashCode => Object.hash(LaneRowSubject, layerId, laneId);
}

/// A row of a list whose rows only SELECT, as a selection anchor, named by
/// its [key] — swept as a rail row is and never re-ordered, so, as a
/// [LaneRowSubject], it raises no caret anywhere.
///
/// 🗣️H91 (유저 2026-11-26): 「고르기는 레이어 패널의 선택 로직을 그대로」 —
/// the drag that sweeps the import window's file rows is the rail's own
/// ([LayerRowDragTarget.selectOnly]); and the media pool's files and
/// folders (F-702: 「우리 타임라인이랑 똑같이」). ↩️It was the import
/// window's alone, named by a path.
final class KeyRowSubject extends LayerRowDragSubject {
  const KeyRowSubject(this.key);

  final Object key;

  @override
  bool sharesLaneWith(LayerRowDragSubject other) => false;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is KeyRowSubject && other.key == key;

  @override
  int get hashCode => Object.hash(KeyRowSubject, key);
}

/// T5: what a row drag's subject is CALLED in the selection's own words.
///
/// The two vocabularies existed side by side — the drag names a subject, the
/// selection names an address — and the seam between them was where 「이 종류는
/// 선택 못 함」 hid. Naming every subject makes the question disappear rather
/// than answering it per kind.
///
/// An fx header's address is its GROUP LANE, which is what the rail already
/// draws it as; nothing new is invented here.
///
/// ⚠️It lives BESIDE the subjects rather than on a rail, because both rails
/// have to give the same answer. It sat as a private method of the timeline's
/// host, which is why the storyboard's rail could not offer row selection at
/// all: the hooks that need it are optional, and a surface with no way to
/// name its subjects passed null for all of them and silently skipped the
/// select-first step (A5-3②).
TimelineRowAddress timelineRowAddressOfDragSubject(
  LayerRowDragSubject subject,
) => switch (subject) {
  LayerRowSubject(:final layerId) => LayerRowAddress(layerId),
  EffectRowSubject(:final layerId, :final effectId) => LaneRowAddress(
    layerId,
    effectGroupLaneId(effectId),
  ),
  TrackRowSubject(:final trackId) => TrackRowAddress(trackId),
  ConteSeatRowSubject(:final rowId) => LayerRowAddress(rowId),
  // B4-3: a lane anchors a selection at its OWN address. The fx header case
  // above lands on the same kind of address — it is reached through the
  // subject that can also re-order a chain.
  LaneRowSubject(:final layerId, :final laneId) => LaneRowAddress(
    layerId,
    laneId,
  ),
  // A file is not a row: no surface asks a selection about one.
  MediaPlacementSubject() => throw StateError('a pool file is not a row'),
  MatteLinkSubject() => throw StateError('a matte is not a row'),
  // A list's rows go by their keys, not by addresses.
  KeyRowSubject() => throw StateError('a list row is no rail row'),
};

/// A row drag in flight, as the rails draw it.
class LayerRowDragState {
  const LayerRowDragState({
    required this.subject,
    required this.caretSlot,
    required this.legal,
    this.joinLabel,
    this.onRowTarget,
    this.onHeader,
    LayerRowDragSubject? among,
  }) : among = among ?? subject;

  /// What the pointer holds (whatever else travels with it is the policy's
  /// business, not the caret's).
  final LayerRowDragSubject subject;

  /// A row of the list the caret stands in, whose rows alone draw it: what is
  /// held, unless an effect is over another row's chain.
  final LayerRowDragSubject among;

  /// Where the caret sits, as a gap in the surface's LAYER row list: 0 is
  /// before the first, `length` after the last.
  final int caretSlot;

  /// Whether releasing here would move anything. An illegal landing draws
  /// no caret rather than a red one — the row simply stays put.
  final bool legal;

  /// What the drop would additionally DO, for the caret to say out loud:
  /// the folder the row would join. Null when the drop only re-orders.
  ///
  /// A structural change has to be visible before the release, not
  /// discovered after it.
  final String? joinLabel;

  /// R5 #15: the row the pointer is ON, when it is over a row's middle
  /// rather than near a boundary. Non-null replaces the caret entirely —
  /// the drop is "into this row" and the row lights instead, because a line
  /// between two rows cannot mean "inside one of them". Named as the rail
  /// names the row ([LayerRowDragSubject.namesRow]) — a conte row by its
  /// address.
  final LayerId? onRowTarget;

  /// The header of the fx folder the drop goes into, lit as [onRowTarget]'s
  /// row is.
  final EffectRowSubject? onHeader;

  /// Whether the drop goes into a row, and so into no gap between two.
  bool get goesIntoARow => onRowTarget != null || onHeader != null;
}

/// What a rail needs to run a row drag. Null anywhere leaves the rows
/// display-only, which is what a passive host wants.
class TimelineRowDragHooks {
  const TimelineRowDragHooks({
    required this.drag,
    required this.onBegin,
    required this.onUpdate,
    required this.onRowTarget,
    this.onTrackUpdate,
    required this.onEffectUpdate,
    required this.onEnd,
    required this.onCancel,
    this.isInRowSelection,
    this.onSelectBegin,
    this.onShiftSelectBegin,
    this.onSelectEnd,
    this.onPlacementHover,
    this.onPlacementLeave,
    this.acceptsPlacement,
    this.rowsActedOnBy,
  });

  /// The hooks of a surface whose rows only SELECT — each a
  /// [LayerRowDragTarget.selectOnly] — so no move begins there: nothing in
  /// flight to show and nothing to commit, and a move hook asked anyway
  /// fails loud ([_noMove]). 🗣️H91: the import window's file rows
  /// (「고르기는 레이어 패널의 선택 로직을 그대로」).
  TimelineRowDragHooks.selectOnly({
    required this.isInRowSelection,
    required this.onSelectBegin,
    this.onShiftSelectBegin,
    required this.onSelectEnd,
  }) : drag = _noRowDrag,
       onBegin = _moveNothing,
       onUpdate = _caretNowhere,
       onRowTarget = _onNoRow,
       onTrackUpdate = null,
       onEffectUpdate = _chainNowhere,
       onEnd = _endNothing,
       onCancel = _endNothing,
       onPlacementHover = null,
       onPlacementLeave = null,
       acceptsPlacement = null,
       rowsActedOnBy = null;

  static final ValueListenable<LayerRowDragState?> _noRowDrag =
      ValueNotifier<LayerRowDragState?>(null);

  /// A move asked of a surface whose rows cannot begin one — every row a
  /// [LayerRowDragTarget.selectOnly], whose shape takes no destination. It
  /// says what was asked rather than dropping it without a word.
  static Never _noMove(String asked) =>
      throw StateError('a select-only surface moves no row: $asked');
  static void _moveNothing(LayerRowDragSubject subject) =>
      _noMove('begin $subject');
  static void _caretNowhere(
    List<Layer> displayLayers,
    int slot, {
    RowPointer? pointer,
  }) => _noMove('a caret at $slot, the pointer $pointer');
  static void _onNoRow(List<Layer> displayLayers, int slot, LayerId id) =>
      _noMove('a drop on $id');
  static void _chainNowhere(LayerId id, EffectCaret at, {LayerId? onRow}) =>
      _noMove('a chain slot ${at.slot}, on $onRow');
  static void _endNothing() => _noMove('an end');

  final ValueListenable<LayerRowDragState?> drag;

  final void Function(LayerRowDragSubject subject) onBegin;

  /// The caret moved to a slot of the LAYER row list. [displayLayers] is
  /// the list the SURFACE renders, so the session can map the slot onto the
  /// model without guessing which way this rail runs.
  ///
  /// F-31②: [pointer] is where the pointer stands — in a row (a lane names
  /// its layer) or past the rail's rows — or null from a surface with no
  /// rail rows to name. The gap alone cannot say which side of a group's
  /// boundary the drag came to rest on; this is the half that can.
  final void Function(
    List<Layer> displayLayers,
    int slot, {
    RowPointer? pointer,
  })
  onUpdate;

  /// R5 #15: the pointer is ON [targetId] rather than between rows — the
  /// intent a caret has no gap to express (an empty folder's inside).
  ///
  /// [slot] travels with it as the FALLBACK, and it has to: a row whose
  /// middle means nothing (an ordinary drawing row cannot swallow anything)
  /// must still re-order, and only the model knows which rows those are.
  /// Sending both keeps that judgement in one place instead of teaching
  /// every rail what a folder is.
  final void Function(List<Layer> displayLayers, int slot, LayerId targetId)
  onRowTarget;

  /// R5 #9: the caret moved to a slot of the TRACK list. No display list
  /// travels with it — the storyboard renders tracks top-down in the
  /// project's own order, so the slot needs no translation.
  ///
  /// Null on every hook set that has no tracks to re-order, which is every
  /// surface except the storyboard.
  final void Function(int slot)? onTrackUpdate;

  /// The caret moved to [at] in [layerId]'s effect CHAIN. [onRow] names the
  /// row the pointer is on, as this rail names it, where the drop goes into
  /// the row itself.
  final void Function(LayerId layerId, EffectCaret at, {LayerId? onRow})
  onEffectUpdate;

  /// ⑨ (user, 2026-08-12): 「첫 드래그가 선택(1개/여러 개), 그 다음이 드래그.
  /// 타임라인 프레임과 **완전히 같은 순서**」.
  ///
  /// Whether a press on [subject] is already INSIDE the row selection. True
  /// makes this drag the MOVE, exactly as a pan starting inside a cell
  /// selection moves it; false makes it a fresh row SELECT.
  ///
  /// NULL is a third answer and it is load-bearing: "this subject does not
  /// take part in row selection at all". An fx HEADER is the case — its
  /// drag re-orders a chain, and reading `false` there would have turned
  /// every chain drag into a selection of nothing. A null hook says the
  /// same thing for a whole rail (no row selection here), so both the
  /// per-subject and the per-surface answer are one field.
  final bool? Function(LayerRowDragSubject subject)? isInRowSelection;

  /// ⑨: the select drag's anchor, at the press.
  ///
  /// Its UPDATE is not here but on the widget
  /// ([LayerRowDragTarget.onSelectCrossed]), for the same reason the caret's
  /// is: the span is a slice of what the RAIL draws, so the host closes over
  /// its own row list rather than every rail teaching this widget its order.
  final void Function(LayerRowDragSubject subject)? onSelectBegin;

  /// The select's anchor where a SHIFT press begins it ([aPressHoldsShift]):
  /// the row the rail stands on, the travel still counted from [subject]
  /// (🗣️I-182, `RowSpanSelection.beginFrom`). A Shift press selects
  /// inside the selection too — it never moves. Its update and release are
  /// the select's own. Null: Shift changes nothing on this rail.
  final void Function(LayerRowDragSubject subject)? onShiftSelectBegin;

  /// ⑨: the select drag's release. The span STAYS — this only closes the
  /// anchor, so the next press decides afresh whether it is inside.
  final VoidCallback? onSelectEnd;

  final VoidCallback onEnd;
  final VoidCallback onCancel;

  /// A file from the pool standing over the layer area at the gap [slot]
  /// of [displayLayers] — the caret the new row a drop makes would take
  /// (「레이어 영역(가로선) → 새 레이어」). Null on surfaces the pool cannot
  /// drop on.
  final void Function(List<Layer> displayLayers, int slot, DroppedFiles dropped)?
  onPlacementHover;

  /// That file left the layer area, or was let go on it.
  final VoidCallback? onPlacementLeave;

  /// Whether that file can land at that gap — the drop's own answer, which
  /// the drag's chip wears (「불가능 = 칩의 금지 표시」). Null is yes.
  final bool Function(List<Layer> displayLayers, int slot, DroppedFiles dropped)?
  acceptsPlacement;

  /// I-39: the LAYER rows a press on [pressed] picks up — the whole row
  /// selection when the pressed row is in it, that row alone when it is not.
  /// The session's own rule (`RowSelection.rowsActedOnBy`), the one the
  /// move runs, asked here so the chips at the pointer name exactly what
  /// travels. Null: the pressed row carries itself alone.
  final Set<LayerId> Function(LayerId pressed)? rowsActedOnBy;
}

/// [subject] as the keys of the caret and the swallow a row draws for it
/// spell it.
String _keyOf(LayerRowDragSubject subject) => switch (subject) {
  LayerRowSubject(:final layerId) => layerId.value,
  EffectRowSubject(:final effectId) => effectId.value,
  TrackRowSubject(:final trackId) => trackId.value,
  ConteSeatRowSubject(:final rowId) => rowId.value,
  // B4-3: a select-only lane never raises either of these — the key exists
  // so the switch stays exhaustive, not because a caret or a swallow can be
  // drawn for one.
  LaneRowSubject(:final layerId, :final laneId) => '${layerId.value}:$laneId',
  // A file is never a row's subject — here for the same reason.
  MediaPlacementSubject() => 'placement',
  MatteLinkSubject() => 'matte',
  // Select-only, as a lane is.
  KeyRowSubject(:final key) => '$key',
};

/// The caret's thickness and colour, shared by every rail that draws one.
const double layerRowCaretThickness = 2;

/// How far past the layer area's start a drop's word stands, on a line and on
/// a row alike (F-436①).
const double _dropWordInset = 6;

/// One rail row, made draggable and able to show the caret on its own
/// edges.
///
/// The caret rides HERE rather than in an overlay of its own because the
/// rail's rows are the only thing that knows where a row boundary is —
/// windowed, virtualized and (on the storyboard) unequal in height. An
/// overlay would have to re-derive that geometry, and re-derived geometry
/// is the defect this rail keeps paying for (R9 #22, R9 #25).
///
/// [child] is passed through untouched, so a memoized row stays memoized:
/// only this thin wrapper rebuilds while a drag is in flight.
class LayerRowDragTarget extends StatefulWidget {
  const LayerRowDragTarget({
    super.key,
    required this.subject,
    required this.slotBefore,
    required this.rowExtent,
    required this.axis,
    required this.hooks,
    required this.onCrossed,
    this.onSelectCrossed,
    this.selectRowDeltaAt,
    this.pointerRowsAt,
    required this.child,
    this.drawsTheGapAfter = false,
    this.linesBeyond,
    this.grabOffsetWithinRun = 0,
    this.onGripTaken,
    this.onGripReleased,
    this.grip,
  }) : canReorder = true,
       selectRowDeltaAtPoint = null;

  /// 🚨★★★A row that CANNOT BE REORDERED can still be SELECTED.
  ///
  /// 유저 F-16: 「다른 레이어에서 선택범위 시작해서 카메라나 트랜지션레이어로
  /// 선택범위 작동가능한데 **카메라나 트랜지션레이어에서 선택범위 시작하려하면
  /// 작동안함**」 — and the law they pinned when the ban was made: 「막으라고
  /// 한 것은 **드래그 이동뿐**」.
  ///
  /// ⛔Both rails used to answer this by mounting **no target at all**
  /// (`if (!kind.reordersInCut) return child;`), and the target
  /// carries BOTH halves of the drag — so 「이동 불가」 silently answered
  /// 「선택 불가」 too. **한 플래그가 두 질문에 답한 것이다.**
  ///
  /// This constructor takes only what SELECTING needs: no caret, no slot,
  /// no `onCrossed`. A select-only row therefore cannot be handed a move
  /// destination by accident — the invariant is in the shape.
  ///
  /// 🚨The GRIP is what selecting needs too ([onGripTaken]): a select drag
  /// is held by its row as a move is ([HeldRowPin] — 「move or select」).
  /// 🔬This constructor took none, so a window sliding past a camera's or
  /// a transition's row let the select drag that started there go
  /// (a-select-drag-from-an-unmovable-row-keeps-its-grip, 10-24).
  const LayerRowDragTarget.selectOnly({
    super.key,
    required this.subject,
    required this.rowExtent,
    required this.axis,
    required this.hooks,
    required this.onSelectCrossed,
    this.selectRowDeltaAt,
    this.selectRowDeltaAtPoint,
    required this.child,
    this.grip,
    this.onGripTaken,
    this.onGripReleased,
  }) : canReorder = false,
       grabOffsetWithinRun = 0,
       slotBefore = null,
       drawsTheGapAfter = false,
       linesBeyond = null,
       onCrossed = _neverCrosses,
       pointerRowsAt = null;

  static void _neverCrosses(int steps, int? onRow, int inRow) {}

  /// Whether this row may be MOVED. False rows still select.
  final bool canReorder;

  /// What this row would move if it were grabbed.
  final LayerRowDragSubject subject;

  /// The caret slot on this row's LEADING edge; the trailing edge is
  /// [slotBefore] + 1. Stated as a slot rather than an index because a
  /// caret lives between rows, not on one.
  ///
  /// Null on a [LayerRowDragTarget.selectOnly] row, which stands in no list
  /// a caret walks. 🚨F-336 (유저 10-10: 「s행의 제일 밑 레이어를 드래그로 s행
  /// 제일 위로 이동하려하면 카메라섹션의 가로줄이 생김」): it said 0, so every
  /// caret at the top of ANY list of its lane was drawn on it too — the
  /// storyboard's camera and transition rows drew the S rows' top line.
  final int? slotBefore;

  /// This row's extent along the rail (its height on the timeline, its
  /// width on the sheet) — the drag counts rows in these, never in an
  /// assumed pitch.
  final double rowExtent;

  /// How much of [rowExtent] lies BEFORE this widget's own box.
  ///
  /// Zero everywhere the handle IS the run — every timeline rail row. The
  /// storyboard's V row is the exception and the reason this exists: its
  /// pitch is the whole track GROUP (S rows, the transition row, open
  /// lanes) while the widget the pointer grabs is the V label row sitting
  /// near that group's end. Measured, 2026-08-12: a press in the V row's
  /// middle reported 32 of a 154px run — a fifth of the way in, when the
  /// pointer was really four fifths down.
  ///
  /// It did not matter while the caret was a count of TRAVEL. Since ④ the
  /// caret is where the pointer IS, so the two boxes have to be the same
  /// box or the answer is off by most of a row.
  final double grabOffsetWithinRun;

  /// The rail's own direction.
  final Axis axis;

  final TimelineRowDragHooks? hooks;

  /// Reports the pointer's travel in ROWS. The surface turns that into a
  /// slot and tells the session — because the surface is what knows how its
  /// rows map onto the list being re-ordered. A layer row is one row per
  /// slot; an fx header may have its members twirled open between it and
  /// the next header, so counting rows here and slots there is the only
  /// arrangement that stays honest on both.
  ///
  /// [onRow] (R5 #15) is the row the pointer is INSIDE — its offset in rows
  /// from this one — when it sits in a row's middle band rather than near a
  /// boundary. Null means the pointer is near a boundary, which is a gap
  /// and therefore a caret. The two travel together so a surface cannot
  /// draw one answer and commit the other.
  final void Function(int crossedRows, int? onRow, int inRow) onCrossed;

  /// ⑨: the SELECT drag's travel, in whole rows from the pressed row.
  ///
  /// Beside [onCrossed] rather than inside the hooks for the same reason
  /// that one is: the host closes over the row list it drew, so this widget
  /// never has to know which way its rail runs.
  final void Function(int rowDelta)? onSelectCrossed;

  /// Where a SELECT drag has reached, in rows from this one, asked with the
  /// pointer's distance from this widget's top — for a rail whose rows are
  /// not all one height. Null counts it in [rowExtent], which every row of
  /// a timeline rail is.
  ///
  /// 🗣️F-322 (유저 2026-10-09): 「콘티패널 … 레이어의 선택범위 작동안하고
  /// … 타임라인이랑 완벽통일」. The storyboard's rail stacks a camera row,
  /// S rows, a V row as tall as its splitter left it, conte rows and lanes,
  /// and a span counted in the pressed row's own height ran past or fell
  /// short of the row under the pointer.
  final int Function(double offset)? selectRowDeltaAt;

  /// Where a SELECT drag has reached, in rows from this one, asked with the
  /// pointer's place on the screen — for rows that do not stand in one
  /// line. Before [selectRowDeltaAt] when given.
  ///
  /// 🗣️F-702 (유저 2026-12-12): 「드래그해서 여러개 선택 … 리스트보기 ·
  /// 아이콘보기 둘 다」 — the pool's icon view lays its files in a grid,
  /// counted in reading order, and a reach along one axis cannot say which
  /// box of a row the pointer is in.
  final int Function(Offset globalPosition)? selectRowDeltaAtPoint;

  /// Where the pointer stands, in rows from this row's start — fractional,
  /// asked with its distance from this widget's start — for a rail whose
  /// rows are not all one height. Null counts it in [rowExtent].
  ///
  /// 🚨I-89 ③: a header graph stands taller than its lanes, and the room
  /// it adds is no row. Counted in one row height, a layer dragged past it
  /// took the room for rows and its caret ran ahead of the pointer — the
  /// very thing ④ (유저 2026-08-12) pinned: 「커서가 A 아래에 가야 A 아래로
  /// 간다」.
  final double Function(double offset)? pointerRowsAt;

  /// Whether this row shows the trailing caret — the line past it. Only
  /// the row the next one does not draw it for may, or two adjacent rows
  /// would both draw the same gap ([LayerRowCaret.drawsTheGapAfter]).
  final bool drawsTheGapAfter;

  /// How far past this row each of its two lines stands — before it, to
  /// where its unit begins, and after it, to where the unit ends
  /// ([linesBeyondRow]): the lanes a rail opens after a row or before it
  /// are the row's, and no gap is drawn inside them. Asked as a line is
  /// drawn, so a twirl since this row was kept is in it. Null draws both
  /// at the row's own edges.
  final RowLinesBeyond? Function()? linesBeyond;

  /// A5 (2026-08-17): the press landed here and its recognizer lives in
  /// this row's State — a host that windows its rows listens so it can
  /// keep this ONE row built while the window slides past it ("a press
  /// that lands on a control belongs to that control", the T30 law, needs
  /// the control to outlive the scroll). Fired at gesture begin; the
  /// release/cancel/unmount all fire [onGripReleased]. Hosts that build
  /// every row (storyboard, x-sheet headers) simply don't listen.
  final VoidCallback? onGripTaken;

  /// The other half of [onGripTaken].
  final VoidCallback? onGripReleased;

  /// I-39: what this row carries once it is picked up, as the chips at the
  /// pointer name it ([DragChip]) — asked at the PRESS, because the row
  /// selection can change after the row was built. A picked-up row is one
  /// that moves, or one held inside the selection that cannot move (F-16-Q1:
  /// it lifts and shows it all the same). Null: nothing is named, and no
  /// chip hangs — a select drag carries nothing.
  final List<DragChipItem> Function()? grip;

  final Widget child;

  /// ★The target IS the stateful drag, not a widget building one.
  /// ↩️It built a `_LayerRowDragBody` handed every field of its own — an
  /// element more on every rail row, paid on every panel reopen (card
  /// frame-panels-build-in-one-frame, 2026-10-25).
  @override
  State<LayerRowDragTarget> createState() => _LayerRowDragTargetState();
}

/// The row the pointer sits in, [at] rows from a row's leading edge, and
/// whether it is in that row's MIDDLE — the rail's rows', and the media
/// pool's lines' and boxes' (🗣️F-702 ④, 「레이어처럼 똑같은 법으로」).
///
/// This and the caret's gap are the SAME measurement read at two
/// resolutions, and since ④ they cannot disagree: inside a boundary band
/// the nearest gap IS that boundary (`within < 0.3` rounds to this row's
/// own edge, `> 0.7` to the next one), and in the middle band the on-row
/// drop answers instead so the gap is never consulted. They used to
/// disagree — travel said "one place down" while the pointer was still in
/// the middle band — and which one you got depended on which path ran.
///
/// 🚨★★★TWO ANSWERS, NOT ONE. The middle band is the ON-ROW drop; the
/// quarters at each end belong to the boundary, so a caret stays reachable
/// everywhere without aiming. But a caret at a boundary still needs to know
/// WHICH SIDE the pointer sits on — 유저 2026-08-29 (F-31②): 「어태치 경계
/// 에 커서 가면 가로선 생기는 거, 그걸 커서 위치에 따라 영역을 반으로
/// 나눠서 **어태치 안쪽이면** 어태치 유지한 채로 외곽에 두는 로직,
/// **바깥쪽이면** 어태치 해제하는 로직」.
///
/// The row the pointer is IN is that answer: standing in the group's last
/// row means the inside half, standing in the row past it means the
/// outside half. So [inRow] is reported at every position, and [onRow] is
/// the narrower claim.
({int? onRow, int inRow}) rowBandUnder(double at) {
  final row = at.floor();
  final within = at - row;
  return (onRow: within >= 0.3 && within <= 0.7 ? row : null, inRow: row);
}

/// How a row a drop goes into is lit — the rail's swallow, and the pool's
/// folder line or box (F-702 ④).
BoxDecoration layerRowSwallowDecoration(ColorScheme colorScheme) =>
    BoxDecoration(
      color: colorScheme.primary.withValues(alpha: 0.16),
      border: Border.all(
        color: colorScheme.primary,
        width: layerRowCaretThickness,
      ),
    );

class _LayerRowDragTargetState extends State<LayerRowDragTarget> {
  /// The rail that draws this row's lines over its rows ([RailRowLines]).
  _RailRowLinesState? _railLines;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _railLines = followed(
      _railLines,
      _RailRowLinesScope.maybeOf(context),
      leaves: (lines) => lines._rows.remove(this),
      joins: (lines) => lines._rows.add(this),
    );
  }

  /// The hooks a drag on this row speaks to. A row without them builds no
  /// detector ([build]), so no drag begins where they are null.
  TimelineRowDragHooks get _hooks => widget.hooks!;

  double _travelled = 0;

  /// What of [_travelled] the edge pan scrolled under the pointer.
  double _panned = 0;

  /// I-39: the chips at the pointer while this row is picked up — null the
  /// rest of the time, and always while a drag SELECTS (nothing travels).
  DragChipOverlay? _chips;

  void _pickUp(Offset globalPosition) {
    final items = widget.grip?.call();
    if (items == null || items.isEmpty) {
      return;
    }
    _chips = DragChipOverlay.show(
      context,
      items: items,
      globalPosition: globalPosition,
    );
  }

  void _putDown() {
    _chips?.remove();
    _chips = null;
  }

  /// Where inside this row the press landed, as a fraction of its extent.
  ///
  /// R5 #15 needs it: travel alone says how far the pointer went, not where
  /// it IS, and "inside a row's middle" is a question about where it is.
  /// Grabbing a row near its bottom edge and moving half a row lands the
  /// pointer in the NEXT row, which travel-from-the-grab cannot tell you.
  double _grabFraction = 0.5;

  /// True while this press landed on a CONTROL and so starts nothing.
  bool _onControl = false;

  /// Where the press landed along the rail, from this widget's top — what a
  /// select drag's travel is added to when the rail resolves its rows
  /// itself ([LayerRowDragTarget.selectRowDeltaAt]).
  double _pressOffset = 0;

  void _begin(
    Offset localPosition, {
    required Offset globalPosition,
    required PointerDeviceKind? kind,
  }) {
    // 🚨H1 (유저 2026-08-21): 「버튼쪽 탭다운해서 움직이면 선택범위
    // 작동해버리는데 … 버튼쪽 클릭하면 선택범위 작동 안 하도록. 그 외 부분.
    // 레이어이름영역이나 그 외 버튼 요소가 아닌 부분만 작동하도록」.
    //
    // The recognizer has to cover the WHOLE row — the name area and the
    // blank between controls are what you grab a row by, and neither is a
    // widget of its own — so the exclusion is asked at the PRESS instead
    // of carved out of the gesture's box. [RowControlSurface] is the mark
    // the rail's shared slot builder puts on every slot that holds
    // something; an empty slot is reserved space, not a button, and stays
    // grabbable.
    //
    // ⛔Decided ONCE here, like which drag this is: a gesture that changed
    // its mind halfway would be a row that starts moving because the
    // finger drifted off a button.
    _onControl = RowControlSurface.covers(context, globalPosition);
    if (_onControl) {
      return;
    }
    _travelled = 0;
    _panned = 0;
    final extent = widget.rowExtent;
    final main = partAcross(widget.axis, localPosition);
    _pressOffset = main;
    // Measured in the RUN, not in the grabbed widget — see
    // [LayerRowDragTarget.grabOffsetWithinRun]. The two are the same box
    // everywhere except the storyboard's V row.
    _grabFraction = extent > 0
        ? ((widget.grabOffsetWithinRun + main) / extent).clamp(0.0, 1.0)
        : 0.5;
    widget.onGripTaken?.call();
    // ⑨: which of the two drags this is, decided ONCE at the press and not
    // re-asked — the same reason the cells decide it at the press too
    // (their range gesture's `isInSelection`). A drag that changed its mind halfway
    // would be a row moving because the selection happened to grow under it.
    final inSelection = _hooks.isInRowSelection?.call(widget.subject);
    // 🗣️I-182: a Shift press selects from the row you stand on, wherever it
    // lands — the selection's own rows too (a move would lift them).
    final shiftBegin = _hooks.onShiftSelectBegin;
    if (shiftBegin != null &&
        inSelection != null &&
        kind != null &&
        aPressHoldsShift(kind)) {
      _selecting = true;
      shiftBegin(widget.subject);
      return;
    }
    // 🚨A row that cannot be reordered ALWAYS takes the select half — the
    // ban is on moving, not on selecting (F-16). ⛔Without this the two
    // questions ride one flag again, just one layer down.
    // ↩️「ALWAYS」 until F-16-Q1: inside the selection it lifts (below).
    //
    // 🗣️F-16-Q1 = visual. 유저: 「추가로 드래그로직도 작동은 하도록. 어차피
    // 결과적으로 이동될곳 없어서 이동은 안되지만 통일감 내고싶음」 — so a row
    // that cannot be reordered takes the SAME fork as every other row: pressed
    // INSIDE the selection it is picked up and shows it, and on release it
    // settles where it was. No caret, no crossing, no move verb — the
    // select-only shape still cannot be handed a destination.
    if (!widget.canReorder && inSelection == true) {
      setState(() => _lifting = true);
      _pickUp(globalPosition);
      return;
    }
    _selecting = !widget.canReorder || inSelection == false;
    if (_selecting) {
      _hooks.onSelectBegin?.call(widget.subject);
      return;
    }
    _moving = true;
    _hooks.onBegin(widget.subject);
    widget.onCrossed(0, null, 0);
    _pickUp(globalPosition);
  }

  /// ⑨: true while this drag is growing the row SELECTION rather than
  /// moving rows.
  bool _selecting = false;

  /// F-16: true while an UNMOVABLE row is held inside the row selection —
  /// picked up and showing it, going nowhere. The row's own state: no move
  /// verb starts, so there is nothing to commit or cancel when it lets go.
  bool _lifting = false;

  /// True while this drag is MOVING rows — the flag [dispose] reads to know
  /// an open session verb would otherwise leak. Cleared before the hooks
  /// fire so the backstop cannot double-commit.
  bool _moving = false;

  /// The release, whichever drag this was. Cancel takes the same path: a
  /// select has nothing to roll back (the span it drew IS the result), and
  /// the move's own cancel is the hooks'.
  void _end({bool cancelled = false}) {
    // H1: a press that landed on a control started nothing, so there is no
    // grip to release and no verb to commit or cancel.
    if (_onControl) {
      _onControl = false;
      return;
    }
    widget.onGripReleased?.call();
    _putDown();
    if (_lifting) {
      setState(() => _lifting = false);
      return;
    }
    if (_selecting) {
      _selecting = false;
      _hooks.onSelectEnd?.call();
      return;
    }
    if (!_moving) {
      return;
    }
    _moving = false;
    if (cancelled) {
      _hooks.onCancel();
      return;
    }
    _hooks.onEnd();
  }

  @override
  void dispose() {
    _railLines?._rows.remove(this);
    _putDown();
    // A mid-drag unmount lands the operation AFTER the frame rather than
    // leaking an open session verb (R12-③ — the same backstop the range
    // gesture, the comma grip and the edit chrome already carry; this was
    // the ONE drag widget in the family missing it). Reached when the row
    // itself disappears mid-drag (layer deleted, panel torn down) — the
    // window sliding past the row no longer unmounts it, the host pins it.
    if (_selecting || _moving) {
      final hooks = _hooks;
      final selecting = _selecting;
      _selecting = false;
      _moving = false;
      widget.onGripReleased?.call();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (selecting) {
          hooks.onSelectEnd?.call();
        } else {
          hooks.onEnd();
        }
      });
    }
    super.dispose();
  }

  /// The row the pointer sits in and how far through it, measured from this
  /// row's leading edge ([rowBandUnder]).
  ({int? onRow, int inRow}) _bandUnderPointer(double at) => rowBandUnder(at);

  /// Scrolls the rail when the pointer reaches its edge, and folds what it
  /// scrolled back into the travel (user, 2026-08-09: the caret used to
  /// walk off the visible rows and land on a layer nobody could see).
  ///
  /// The content moving under a stationary pointer is the same thing as the
  /// pointer moving over stationary content — so the applied delta has to
  /// join [_travelled], or the caret would freeze the moment the rail began
  /// to scroll under it.
  ///
  /// Per POINTER MOVE, no timer: the ruler drag's edge pan is built the same
  /// way, and one convention beats two. Holding still at the edge therefore
  /// holds still; it is the reaching that scrolls.
  ///
  /// The apply tail is the shared [edgeAutoPanApply] (D42) — the rows
  /// stack ACROSS the timeline's axis, so the scrollable this drag pans is
  /// the perpendicular one.
  double _autoPanEdge(DragUpdateDetails details) => edgeAutoPanApply(
    context: context,
    update: details,
    axis: flipAxis(widget.axis),
  );

  void _update(DragUpdateDetails details) {
    // H1: the press was a control's. Nothing began, so nothing moves —
    // and in particular the auto-pan below must not run, or dragging a
    // slider near the rail's edge would scroll the rail under it.
    if (_onControl) {
      return;
    }
    _chips?.moveTo(details.globalPosition);
    final delta = details.delta;
    _travelled += partAcross(widget.axis, delta);
    final panned = _autoPanEdge(details);
    _travelled += panned;
    _panned += panned;
    if (widget.rowExtent <= 0) {
      return;
    }
    // Where the pointer stands from this row's top, on the row a section
    // pin's freeze shows under it (F-689, [frozenRowsTravelFix]).
    final reach =
        _pressOffset +
        _travelled +
        frozenRowsTravelFix(
          context,
          global: details.globalPosition,
          scrolled: _panned,
        );
    // ④ (user, 2026-08-12): 「드롭은 커서 위치에 정확히 맞는다 — 아래 A / 위
    // B에서 B를 잡고 살짝 내리면 A 아래에 강조선이 떠서는 안 된다. 커서가 A
    // 아래에 가야 A 아래로 간다」.
    //
    // The caret is the gap the POINTER is nearest, not a count of travel.
    // Travel alone cannot answer it: half a row of travel used to commit a
    // step, so nudging a row down claimed the gap under its neighbour while
    // the pointer was still inside its own row.
    //
    // `at` is the pointer in ROWS from the dragged row's top edge, so the
    // gap it is nearest is simply its round. A row owns TWO of those gaps —
    // 0 above it and 1 below it — and neither is a move, which is the
    // asymmetry [slotForSteps] documents; it is absorbed here instead of
    // being carried in the caller's arithmetic.
    final at =
        widget.pointerRowsAt?.call(reach) ??
        _grabFraction + _travelled / widget.rowExtent;
    if (_selecting) {
      widget.onSelectCrossed?.call(
        _rowsSelectedAt(details.globalPosition, reach: reach, at: at),
      );
      return;
    }
    final nearestGap = at.round();
    final steps = nearestGap > 1
        ? nearestGap - 1
        : (nearestGap < 0 ? nearestGap : 0);
    final band = _bandUnderPointer(at);
    widget.onCrossed(steps, band.onRow, band.inRow);
  }

  /// ⑨: the whole rows a SELECT has entered, the pointer at
  /// [globalPosition] — its span ends ON a row, where a move's caret ends
  /// BETWEEN two. Same travel, two readings, which is why this is not the
  /// caret's `steps`. [at] is the pointer in rows from this row's top; a
  /// surface that lays its rows its own way says it of the point
  /// ([LayerRowDragTarget.selectRowDeltaAtPoint]) or of the [reach]
  /// ([LayerRowDragTarget.selectRowDeltaAt]).
  int _rowsSelectedAt(
    Offset globalPosition, {
    required double reach,
    required double at,
  }) => switch ((widget.selectRowDeltaAtPoint, widget.selectRowDeltaAt)) {
    (final placeAt?, _) => placeAt(globalPosition),
    (null, final rowAt?) => rowAt(reach),
    (null, null) => at.floor(),
  };

  @override
  Widget build(BuildContext context) {
    final hooks = widget.hooks;
    if (hooks == null) {
      return widget.child;
    }
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<LayerRowDragState?>(
      valueListenable: hooks.drag,
      builder: (context, drag, child) {
        final showing = _showing(drag);
        // R5 #15: an ON-ROW drop has no caret — the row itself is the
        // landing, so the row lights and the gaps stay quiet.
        final onRow = showing != null && showing.goesIntoARow;
        final leading = _railLines == null && _drawsLineBefore(showing);
        final trailing = _railLines == null && _drawsLineAfter(showing);
        final lifted = drag?.subject == widget.subject || _lifting;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // The lifted row fades: the caret says where it is going, and
            // the row saying "not here any more" is the other half.
            Opacity(opacity: lifted ? 0.45 : 1, child: child),
            if (onRow) _swallowHighlight(colorScheme, showing.joinLabel),
            if (leading)
              _caret(colorScheme, atStart: true, label: showing?.joinLabel),
            if (trailing)
              _caret(colorScheme, atStart: false, label: showing?.joinLabel),
          ],
        );
      },
      child: _gestures(child: _shiftScoped(widget.child)),
    );
  }

  /// [child] with this row's Shift press around it ([ShiftPressScope]):
  /// wherever the row's pick lands, a Shift press there selects from the row
  /// the rail stands on to this one (🗣️I-182) rather than standing here.
  /// Only on a rail that takes one, for a row that takes part in its
  /// selection.
  Widget _shiftScoped(Widget child) =>
      _hooks.onShiftSelectBegin == null ||
          _hooks.isInRowSelection?.call(widget.subject) == null
      ? child
      : ShiftPressScope(onShiftPress: _shiftPress, child: child);

  /// A Shift press that did not drag: the select it would have begun, over
  /// no travel, released.
  void _shiftPress() {
    _hooks.onShiftSelectBegin?.call(widget.subject);
    widget.onSelectCrossed?.call(0);
    _hooks.onSelectEnd?.call();
  }

  /// [drag] as this row shows it.
  ///
  /// A caret belongs on the rows of the ONE list the drop lands in
  /// ([LayerRowDragState.among]): a Blur over layer B's chain raises nothing
  /// on layer A's, and nothing on the layer stack either.
  LayerRowDragState? _showing(LayerRowDragState? drag) =>
      drag != null &&
          drag.legal &&
          switch (drag) {
            LayerRowDragState(:final onRowTarget?) => widget.subject.namesRow(
              onRowTarget,
            ),
            LayerRowDragState(:final onHeader?) => widget.subject == onHeader,
            _ => widget.subject.sharesLaneWith(drag.among),
          }
      ? drag
      : null;

  /// Whether the line [showing] draws is the one before this row.
  bool _drawsLineBefore(LayerRowDragState? showing) =>
      showing != null &&
      !showing.goesIntoARow &&
      showing.caretSlot == widget.slotBefore;

  /// Whether the line [showing] draws is the one past this row.
  bool _drawsLineAfter(LayerRowDragState? showing) {
    final slot = widget.slotBefore;
    return showing != null &&
        !showing.goesIntoARow &&
        widget.drawsTheGapAfter &&
        slot != null &&
        showing.caretSlot == slot + 1;
  }

  /// The lines at this row's two edges as its rail draws them over the
  /// rows — none where [drag] draws none here, or where the rail's rows no
  /// longer hold this one (it says where its lines stand no more).
  Iterable<Widget> _linesOverRows(
    LayerRowDragState? drag,
    ColorScheme colorScheme,
  ) sync* {
    final showing = _showing(drag);
    final beyond = widget.linesBeyond?.call();
    if (showing == null || beyond == null) {
      return;
    }
    if (_drawsLineBefore(showing)) {
      yield _caret(
        colorScheme,
        atStart: true,
        label: showing.joinLabel,
        overRowsAt: beyond.start,
      );
    }
    if (_drawsLineAfter(showing)) {
      yield _caret(
        colorScheme,
        atStart: false,
        label: showing.joinLabel,
        overRowsAt: beyond.end,
      );
    }
  }

  // The rail SCROLLS along the same axis this drag runs, so the device
  // policy is what separates them: pen and mouse move rows, a finger
  // scrolls (UI-R22 #6) — the edit pans' one set-up ([TimelineEditPan]).
  Widget _gestures({required Widget child}) => TimelineEditPan(
    debugOwner: this,
    onStart: (details) => _begin(
      details.localPosition,
      globalPosition: details.globalPosition,
      kind: details.kind,
    ),
    onUpdate: _update,
    // ⑨: a SELECT drag ends its own way. Falling through to the move's end
    // would run the DROP COMMIT for a gesture that never proposed a drop.
    onEnd: _end,
    onCancel: () => _end(cancelled: true),
    child: child,
  );

  /// Where the row's LAYER AREA starts: what a drop draws on a row is drawn
  /// from here.
  ///
  /// 🗣️F-423② (유저 2026-10-20): 「ㅁㅁ 밖으로 안으로 등 가로선에 메시지도
  /// 액션섹션에 잘려서 다 안보임. 가로선 안에 다 보이도록」. A rail row
  /// lends its leading slot to the section zone, which is painted OVER the
  /// rows' run (`SectionBandZone`) — so a notice hung 6px into the row went
  /// under the 액션 band. The selection band starts past the zone for the
  /// same reason (A2, 「레이어 영역만 칠하도록」). The sheet's columns
  /// reserve no slot: their band is a strip of its own.
  double get _layerAreaStart =>
      widget.axis == Axis.horizontal ? layerSectionLabelSlotWidth : 0;

  /// The row that would SWALLOW the drop: an outline around the whole row
  /// rather than a line beside it (R5 #15).
  ///
  /// A caret answers "between which two", and this drop's answer is "inside
  /// this one" — so the shape has to change with the meaning, or a release
  /// over a folder would look exactly like a release under it. The label
  /// rides along for the same reason it rides the caret: what the drop does
  /// beyond moving has to be readable BEFORE the release.
  Widget _swallowHighlight(ColorScheme colorScheme, String? label) {
    return Positioned.fill(
      left: _layerAreaStart,
      key: ValueKey<String>(
        'timeline-row-swallow-${_keyOf(widget.subject)}',
      ),
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: layerRowSwallowDecoration(colorScheme),
          child: label == null
              ? null
              : Stack(
                  clipBehavior: Clip.none,
                  children: [_dropWord(colorScheme, label)],
                ),
        ),
      ),
    );
  }

  /// The word a drop says before the release — whose attach, out of the
  /// folder — in ONE place for a line and for a row: [_dropWordInset] past
  /// where the row's layer area starts, centred across, and inside the
  /// rail's rows where [room] says how far they run ([_DropWordPlace]).
  /// Placed, not laid out, so it never votes on the size of what it stands
  /// on (F-31①).
  ///
  /// 🗣️F-436① (유저 2026-10-21): 「어태치 장착 텍스트가 블렌드쪽에 뜨는데,
  /// 그게아니라 C에 어태치 라는 텍스트가 뜨는 위치처럼 왼쪽에 통일해서.
  /// 가로선 텍스트 위치는 이 위치로 통일」. ↩️A row's word stood at its far
  /// end, by the blend column, and the line's at its start — the same badge
  /// written twice.
  Widget _dropWord(
    ColorScheme colorScheme,
    String label, {
    _RoomAround? room,
  }) {
    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _DropWordPlace(axis: widget.axis, room: room),
        child: DecoratedBox(
          // The app's own corner, not a circular one: a badge is a small
          // control, and `app_shapes_coverage_test` is what keeps that from
          // being decided per widget.
          decoration: ShapeDecoration(
            color: colorScheme.primary,
            shape: AppShapes.control(14),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10,
                height: 1.1,
                color: colorScheme.onPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// How far the rail's rows run on either side of the line [beyond] puts
  /// before the row ([atStart]) or after it; null where the rail says
  /// nothing of its rows.
  static _RoomAround? _roomAround(
    RowLinesBeyond? beyond, {
    required bool atStart,
  }) {
    if (beyond == null) {
      return null;
    }
    final line = atStart ? beyond.start : beyond.end;
    return (before: line, after: beyond.rail - line);
  }

  Widget _caret(
    ColorScheme colorScheme, {
    required bool atStart,
    String? label,
    double? overRowsAt,
  }) {
    final barSize = sizeAlong(
      widget.axis,
      along: double.infinity,
      across: layerRowCaretThickness,
    );
    final bar = Container(
      width: barSize.width,
      height: barSize.height,
      color: colorScheme.primary,
    );
    final beyond = widget.linesBeyond?.call();
    final content = label == null
        ? bar
        : Stack(
            clipBehavior: Clip.none,
            children: [
              bar,
              // The drop does something structural, so it says so BEFORE
              // the release.
              //
              // 🚨F-31① (유저 2026-08-28): 「가로선이 이상한 위치에 있다는
              // 거야 … 레이어영역의 중앙 위쪽? 에 그려져서 레이어랑 겹쳐」.
              //
              // It has to be POSITIONED, and that is the whole fix: a Stack
              // takes its size from its non-positioned children, so a badge
              // laid out beside the bar made the Stack badge-tall and the
              // 2px bar — aligned to the CENTRE of it — dropped half a
              // badge into the row it was supposed to sit on top of. The
              // line moved only when the drop had something to announce,
              // which is exactly the attach drags the report came from.
              //
              // Placed over the bar's box ([_DropWordPlace]), it hangs off
              // the line under `Clip.none` and can no longer vote on where
              // the line is.
              _dropWord(
                colorScheme,
                label,
                room: _roomAround(beyond, atStart: atStart),
              ),
            ],
          );
    final past = (atStart ? beyond?.lead : beyond?.trail) ?? 0;
    return stripAcross(
      widget.axis,
      key: ValueKey<String>(
        'timeline-row-caret-${atStart ? 'before' : 'after'}-'
        '${_keyOf(widget.subject)}',
      ),
      across: (overRowsAt ?? -past) - layerRowCaretThickness / 2,
      fromEnd: overRowsAt == null && !atStart,
      alongStart: _layerAreaStart,
      child: content,
    );
  }
}

/// How far a rail's rows run before a line and after it, from the line.
typedef _RoomAround = ({double before, double after});

/// Where a drop's word stands on what it is drawn on: [_dropWordInset]
/// along, centred across — and, where [room] says how far the rail's rows
/// run from its centre, never past them.
///
/// 🚨F-393 ② (검증 2026-11-16, 서피스): the rider at the end of the list,
/// carried past it, drew its line at the rail's last edge and its word
/// 「アタッチを解除」 centred across it — the half past the rows was cut off
/// where the rail ends (its stack clips there; the view past the rows is
/// another box). The law it broke is the user's (F-423②, 10-20): 「가로선
/// 안에 다 보이도록」. Every rail's line and a row's swallow say their word
/// here, so both ends of all three rails stand inside at once.
class _DropWordPlace extends SingleChildLayoutDelegate {
  const _DropWordPlace({required this.axis, required this.room});

  final Axis axis;

  /// How far the rail's rows run on either side of the centre of what the
  /// word is drawn on — null for a row's own box, which is inside them.
  final _RoomAround? room;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      const BoxConstraints();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final extent = extentAcross(axis, size);
    final word = extentAcross(axis, childSize);
    final centred = (extent - word) / 2;
    final room = this.room;
    // Moved no further than it must; against the rail's start where the
    // rail is shorter than the word.
    final across = room == null
        ? centred
        : math.max(
            extent / 2 - room.before,
            math.min(centred, extent / 2 + room.after - word),
          );
    return offsetAlong(axis, along: _dropWordInset, across: across);
  }

  @override
  bool shouldRelayout(_DropWordPlace oldDelegate) =>
      axis != oldDelegate.axis || room != oldDelegate.room;
}

/// A rail's [child] rows and, over them, the lines a carry draws at a row's
/// edges.
///
/// 🔬sheet-gap-stands-inside-open-lanes (11-01, 서피스 검증: 맨 아래 레이어의
/// 레인을 펼치고 그 뒤로 끌면 가로선이 어디에도 없다 — 착지는 맞다). Rows
/// paint in order, and a row drew this line in its own stack, so past the
/// lanes after it the line stood in the tree and reached no pixel of 437:
/// the rows after it painted over it. Measured by what reaches the screen
/// (`a_line_past_the_lanes_shows_test`); a test of where the line stands
/// had passed the whole time.
///
/// 🚨The row still says whether there is a line and where, for every kind
/// of row a rail carries; only the painting moves here, after every row.
///
/// ↩️The line BEFORE a row stayed in that row's stack — its bar paints
/// after what it stands beside — and the sheet had none of this. But the
/// WORD a line says hangs across it (F-393 ②, 검증 2026-11-16), and the
/// sheet's columns are narrower than a word: the columns after it painted
/// over 60% of 「アタッチを解除」. Both lines are painted here, on the
/// sheet's header strip as on the two rails.
///
/// 🔬F-393 ① (검증 2026-11-17, 서피스): over ALL of a rail, not only its
/// rows. The carried row is a selected one, and the selection's band —
/// painted after the rows — ran its edge, the line's own colour, through
/// the middle of 「アタッチを解除」 where the line stands at that row's top.
/// A rail wears this around everything it stacks, and the lines take no
/// pointer: what stands under them (the rows, a file's place entrance)
/// keeps its own.
class RailRowLines extends StatefulWidget {
  const RailRowLines({super.key, required this.drag, required this.child});

  /// What the rows' carry shows; null on a rail no row of which is carried.
  final ValueListenable<LayerRowDragState?>? drag;

  final Widget child;

  @override
  State<RailRowLines> createState() => _RailRowLinesState();
}

class _RailRowLinesState extends State<RailRowLines> {
  final Set<_LayerRowDragTargetState> _rows = {};

  @override
  Widget build(BuildContext context) {
    final drag = widget.drag;
    return _RailRowLinesScope(
      lines: this,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (drag != null)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<LayerRowDragState?>(
                  valueListenable: drag,
                  builder: (context, carried, _) {
                    final colorScheme = Theme.of(context).colorScheme;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final row in _rows)
                          ...row._linesOverRows(carried, colorScheme),
                      ],
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RailRowLinesScope extends InheritedWidget {
  const _RailRowLinesScope({required this.lines, required super.child});

  final _RailRowLinesState lines;

  static _RailRowLinesState? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_RailRowLinesScope>()
      ?.lines;

  @override
  bool updateShouldNotify(_RailRowLinesScope oldWidget) =>
      !identical(lines, oldWidget.lines);
}

/// 🚨★★★재배치 불가 행의 답 — **두 레일이 같은 코드를 부른다.**
///
/// 유저 A5-4: 「카메라·트랜지션 = **드래그 불가**」. 유저 F-16: 「그런데
/// **카메라나 트랜지션레이어에서 선택범위 시작하려하면 작동안함** … 막으라고
/// 한 것은 **드래그 이동뿐**」.
///
/// ⛔두 레일이 각자 `if (!kind.reordersInCut) return child;` 를
/// 적고 있었고, 그 한 줄이 **이동 불가로 선택 불가까지** 답했다. x시트는
/// 가로 레일의 그 모양을 **베껴서** 같은 버그를 갖고 있었다 — 사본이라
/// 한쪽만 고치면 갈라진다.
///
/// 반환값 셋의 뜻:
/// • `null` — 이 행은 **움직일 수 있다**. 호출자가 평소의 이동 타깃을 만든다
/// • `child` — 선택 훅이 없는 표면이라 붙일 것이 없다
/// • 그 외 — **선택 전용** 타깃
Widget? unmovableRowSelectTarget({
  required LayerKind kind,
  required LayerId layerId,
  required double rowExtent,
  int Function(double offset)? selectRowDeltaAt,
  required Axis axis,
  required TimelineRowDragHooks? hooks,
  required void Function(int rowDelta) onSelectCrossed,
  List<DragChipItem> Function()? grip,
  VoidCallback? onGripTaken,
  VoidCallback? onGripReleased,
  required Widget child,
}) {
  if (kind.reordersInCut) {
    return null;
  }
  if (hooks == null || hooks.onSelectBegin == null) {
    return child;
  }
  return LayerRowDragTarget.selectOnly(
    subject: LayerRowSubject(layerId),
    rowExtent: rowExtent,
    selectRowDeltaAt: selectRowDeltaAt,
    axis: axis,
    hooks: hooks,
    onSelectCrossed: onSelectCrossed,
    grip: grip,
    onGripTaken: onGripTaken,
    onGripReleased: onGripReleased,
    child: child,
  );
}

/// I-39: the chips a picked-up LAYER row hangs at the pointer — one for
/// every row [pressed] carries ([TimelineRowDragHooks.rowsActedOnBy]), each
/// named as the rail names it (its kind's glyph, its name), in the order
/// [rows] draws them. The rail and the sheet ask this, and so does the
/// storyboard's S rows: one answer to 「what is in my hand」 for every rail.
List<DragChipItem> layerRowDragChips({
  required List<TimelineDisplayRow> rows,
  required LayerId pressed,
  required TimelineRowDragHooks? hooks,
}) {
  final carried = hooks?.rowsActedOnBy?.call(pressed) ?? {pressed};
  return [
    for (final (:layer, rowIndex: _) in layerRowsOf(rows))
      if (carried.contains(layer.id))
        (icon: Icon(layerKindIcon(layer.kind)), label: layer.name),
  ];
}

/// I-39: the chips a picked-up fx HEADER hangs at the pointer — one for each
/// effect that travels with [pressed], under the glyph the add-effect menu
/// names effects with and the name its header shows. [headers] are the
/// rail's, in the order it draws them.
List<DragChipItem> effectRowDragChips({
  required Iterable<({EffectRowSubject subject, String label})> headers,
  required EffectRowSubject pressed,
  required TimelineRowDragHooks hooks,
}) {
  bool chosen(LayerRowDragSubject subject) =>
      hooks.isInRowSelection?.call(subject) ?? false;
  final together = chosen(pressed);
  return [
    for (final (:subject, :label) in headers)
      if (subject == pressed || together && chosen(subject))
        (icon: const Icon(DrawnIcons.effects), label: label),
  ];
}

/// The fx group headers [rows] draw — none for a row that wears no layer —
/// each as the subject its drag names.
Iterable<({EffectRowSubject subject, String label})> effectHeadersIn(
  Iterable<TimelineDisplayRow?> rows,
) => [
  for (final row in rows.nonNulls)
    if (row.lane case final lane?)
      if (effectHeadedBy(lane) case final effectId?)
        (subject: EffectRowSubject(row.layer.id, effectId), label: lane.label),
];

/// Where a drag from the fx header at row `from` of `rows` would put what it
/// carries: the chain of the row the pointer is in, [inRow] rows from there,
/// and its gap — or that row itself ([onRow]), whose chain shows no gap to
/// aim at, or which is another row stood on squarely ([over]).
///
/// The gap is the one the caret counts everywhere ([steps] rows crossed): the
/// chain's headers drawn before it. Within the pressed chain that is what
/// crossing its headers alone always said. No row crossed is the pressed
/// row's own place, and the row the pointer is in tells its two gaps apart,
/// as a layer's are ([LayerRowCaret.slotFor]).
///
/// Which way the rail runs the chain is read off where its layer's row
/// stands: before its headers, or — on the sheet — past them. ⛔Not off the
/// headers' own order, which one header alone does not say.
({LayerId row, EffectCaret at, bool onRow})? effectDropUnder(
  ({List<TimelineDisplayRow?> rows, int from}) held, {
  required int steps,
  required int? over,
  required int inRow,
}) {
  final (:rows, :from) = held;
  if (from < 0 || from >= rows.length) {
    return null;
  }
  final under = rows[(from + inRow).clamp(0, rows.length - 1)];
  if (under == null) {
    return null;
  }
  final headers = effectHeaderRowsOf(rows, under.layer.id);
  final another = under.layer.id != rows[from]?.layer.id;
  if (headers.isEmpty || another && !under.isLane && over != null) {
    final chain = [for (final effect in under.layer.effects) effect.id];
    return (
      row: under.layer.id,
      at: (
        headers: chain,
        turned: false,
        slot: chain.length,
        under: null,
        onto: null,
      ),
      onRow: true,
    );
  }
  final past = steps > 0 || steps == 0 && inRow > 0;
  final gap = from + (past ? steps + 1 : steps);
  final itsRow = rows.indexWhere(
    (row) => row != null && !row.isLane && row.layer.id == under.layer.id,
  );
  final stoodOn = over == null ? null : effectHeadedBy(under.lane);
  return (
    row: under.layer.id,
    at: (
      headers: [for (final header in headers) header.effectId],
      turned: itsRow > headers.first.rowIndex,
      slot: headers.where((header) => header.rowIndex < gap).length,
      under: parseEffectLaneId(
        laneBearing(under.lane?.laneId ?? ''),
      )?.effectId,
      onto: under.layer.effects.folderById(stoodOn)?.id,
    ),
    onRow: false,
  );
}

/// An fx header's [LayerRowDragTarget.onCrossed]: [hooks] hear where what it
/// carries would land ([effectDropUnder]) among the rows [held] answers with
/// at the event — the rail keeps a target across builds that moved no row
/// (F-244).
void Function(int steps, int? over, int inRow) effectRowCrossing(
  TimelineRowDragHooks hooks,
  ({List<TimelineDisplayRow?> rows, int from}) Function() held,
) => (steps, over, inRow) {
  final landed = effectDropUnder(
    held(),
    steps: steps,
    over: over,
    inRow: inRow,
  );
  if (landed != null) {
    hooks.onEffectUpdate(
      landed.row,
      landed.at,
      onRow: landed.onRow ? landed.row : null,
    );
  }
};

/// A layer row's drag wrapper: the movable row's [LayerRowDragTarget], the
/// unmovable row's select-only target ([unmovableRowSelectTarget]), or the
/// target with no hooks when the host wired none: it renders the bare child
/// itself, and the rows stay countable by it (the rail always kept it).
///
/// 🚨ONE function for the rail and the sheet. The sheet used to copy the
/// rail's shape and drift behind it — A5-4 / F-16 (「카메라·트랜지션 =
/// 드래그 불가, 그런데 선택은 된다」) and F-31 (the caret counts the rows
/// the grid DREW, never `widget.layers`) were each fixed on the rail first
/// and found missing on the sheet later. The audit's clone scan
/// (2026-09-03) found the pair; this is the one that stays.
///
/// [dragRows] is a getter: the caret LINE a row paints reads the rows drawn
/// at build time; the crossing and the selection closures, the rows drawn
/// at EVENT time.
///
/// 🚨B4-3 (유저, 몇 번째인지 세지 않겠다고 했다) — **EVERY ROW JOINS A
/// SELECTION.**
///
/// > 「행의 **다른 fx끼리 넘어서 선택범위가 불가능.** 그 너머의 다른 행
/// > 선택해야 그때서야 가능. **이런 다른규칙 삭제좀하자고.**」
///
/// ⛔The span resolver never had a rule about lanes — it is a plain slice
/// of the drawn row list. What was missing is WIRING: a lane row that is
/// not an fx chain header got no drag target at all, and the one that IS
/// a header was given `onCrossed` and never `onSelectCrossed`, which is
/// the only thing that grows a selection during a drag. So a span
/// anchored on a lane simply never updated, and a span anchored anywhere
/// else could not stop on one.
///
/// ★A lane row cannot be RE-ORDERED unless it heads a chain, but every
/// row can be SELECTED. Those are two questions, and only the first one
/// ever needed an answer here — which is why a LANE row goes down its own
/// branch below rather than being refused a wrapper.
///
/// The sheet lists the stack RAW where the rail reverses it, and the
/// chain the other way round from the rail — neither is stated here.
/// Both are inferred by the policy from the lists themselves.
///
/// [selectRowDeltaAt] is how far a sweep has come where the list holds more
/// than these rows — the layer panel's, with a cel's lines among them.
Widget layerRowDragWrapper({
  required TimelineDisplayRow row,
  required List<TimelineDisplayRow> Function() dragRows,
  required double rowExtent,
  required TimelineRowEdges Function() dragEdges,
  required Axis axis,
  required TimelineRowDragHooks? hooks,
  required void Function(List<TimelineDisplayRow> rows, int rowDelta)?
  onRowSelectionSpan,
  HeldRowPin? pin,
  int Function(double offset)? selectRowDeltaAt,
  required Widget child,
}) {
  // The row is a still region of its own, inside every branch's target:
  // the caret a target draws hangs across the row's boundary.
  final content = stillRow(child);
  // The held row is PINNED in the row window while its grip is taken (the
  // window would otherwise unmount it mid-drag). Derived ONCE from the
  // row's address, whichever branch below takes the grip.
  final address = row.address;
  final onGripTaken = pin == null ? null : () => pin.take(address);
  final onGripReleased = pin == null ? null : () => pin.release(address);
  final reach = _rowReach(address, dragRows, dragEdges, selectRowDeltaAt);
  List<DragChipItem> grip() => layerRowDragChips(
    rows: dragRows(),
    pressed: row.layer.id,
    hooks: hooks,
  );
  final lane = row.lane;
  if (lane != null) {
    return hooks == null
        ? content
        : _laneRowDragTarget(
            (row: row, lane: lane),
            hooks,
            (
              axis: axis,
              rowExtent: rowExtent,
              reach: reach,
              dragRows: dragRows,
              onRowSelectionSpan: onRowSelectionSpan,
              onGripTaken: onGripTaken,
              onGripReleased: onGripReleased,
            ),
            child: content,
          );
  }
  final unmovable = unmovableRowSelectTarget(
    kind: row.layer.kind,
    layerId: row.layer.id,
    rowExtent: rowExtent,
    selectRowDeltaAt: reach.selectRowDeltaAt,
    axis: axis,
    hooks: hooks,
    onSelectCrossed: (rowDelta) => onRowSelectionSpan?.call(dragRows(), rowDelta),
    grip: grip,
    onGripTaken: onGripTaken,
    onGripReleased: onGripReleased,
    child: content,
  );
  if (unmovable != null) {
    return unmovable;
  }
  final caret = LayerRowCaret.of(dragRows(), row.layer.id);
  if (caret == null) {
    return content;
  }
  return LayerRowDragTarget(
    subject: LayerRowSubject(row.layer.id),
    slotBefore: caret.slot,
    rowExtent: rowExtent,
    selectRowDeltaAt: reach.selectRowDeltaAt,
    pointerRowsAt: reach.pointerRowsAt,
    axis: axis,
    hooks: hooks,
    onGripTaken: onGripTaken,
    onGripReleased: onGripReleased,
    grip: grip,
    drawsTheGapAfter: caret.drawsTheGapAfter,
    linesBeyond: reach.linesBeyond,
    onCrossed: hooks == null
        ? (_, _, _) {}
        : (steps, onRow, inRow) {
      // The rows as drawn NOW (F-244): the rail keeps this wrapper across
      // builds that moved no row, so the rows it was built over may carry
      // older layers than the ones the drag lands among.
      final drawn = LayerRowCaret.of(dragRows(), row.layer.id) ?? caret;
      final slot = drawn.slotFor(steps, inRow: inRow);
      final target = drawn.onRowLayer(onRow);
      if (target != null) {
        hooks.onRowTarget(drawn.layers, slot, target.id);
        return;
      }
      hooks.onUpdate(
        drawn.layers,
        slot,
        pointer: drawn.pointerAt(inRow),
      );
    },
    onSelectCrossed: hooks?.onSelectBegin == null
        ? null
        : (rowDelta) => onRowSelectionSpan?.call(dragRows(), rowDelta),
    child: content,
  );
}

/// How far a drag from the row at [address] has reached, read off where the
/// rows of [dragRows] sit ([dragEdges]) at the EVENT — the pointer in rows
/// ([LayerRowDragTarget.pointerRowsAt]) and a select span's head
/// ([LayerRowDragTarget.selectRowDeltaAt]) — and how far its lines stand
/// past it as they are drawn ([LayerRowDragTarget.linesBeyond]).
///
/// The rows as drawn NOW, all three: the rail keeps a wrapper across builds
/// that moved no row (F-244), so its lanes may have twirled since.
_RowReach _rowReach(
  TimelineRowAddress address,
  List<TimelineDisplayRow> Function() dragRows,
  TimelineRowEdges Function() dragEdges,
  int Function(double offset)? selectRowDeltaAt,
) => (
  pointerRowsAt: (offset) =>
      timelineRowsAt(dragRows(), dragEdges(), address, offset),
  selectRowDeltaAt:
      selectRowDeltaAt ??
      (offset) => timelineRowDeltaAt(dragRows(), dragEdges(), address, offset),
  linesBeyond: () {
    final rows = dragRows();
    final index = rows.indexWhere((row) => row.address == address);
    return index < 0
        ? null
        : linesBeyondRow(dragEdges(), index, displayRowUnitAt(rows, index));
  },
);

typedef _RowReach = ({
  double Function(double offset) pointerRowsAt,
  int Function(double offset) selectRowDeltaAt,
  RowLinesBeyond? Function() linesBeyond,
});

/// What [layerRowDragWrapper] builds a row's wrapper FROM — equal while the
/// wrapper it would build is the same one, so a rail that keeps its rows'
/// widgets keys them on this too (F-244).
///
/// The caret LINE is what a build paints (the slot at the row's leading
/// edge, and whether the row is the last); the crossing reads the rows at
/// the event and needs no key. [drawnRows] is what the wrapper's
/// `dragRows` getter reads while this build draws.
typedef LayerRowDragInputs = ({
  ByIdentity<TimelineRowDragHooks?> hooks,
  void Function(List<TimelineDisplayRow> rows, int rowDelta)?
  onRowSelectionSpan,
  int? caretSlot,
  bool? caretDrawsTheGapAfter,
});

/// See [LayerRowDragInputs].
LayerRowDragInputs layerRowDragInputs({
  required TimelineDisplayRow row,
  required List<TimelineDisplayRow> drawnRows,
  required TimelineRowDragHooks? hooks,
  required void Function(List<TimelineDisplayRow> rows, int rowDelta)?
  onRowSelectionSpan,
}) {
  final caret = LayerRowCaret.of(drawnRows, row.layer.id);
  return (
    hooks: ByIdentity(hooks),
    onRowSelectionSpan: onRowSelectionSpan,
    caretSlot: caret?.slot,
    caretDrawsTheGapAfter: caret?.drawsTheGapAfter,
  );
}

/// A lane row that can join a SELECTION but cannot be RE-ORDERED.
///
/// 🚨B4-3 (유저): 「행의 **다른 fx끼리 넘어서 선택범위가 불가능.** 그 너머의
/// 다른 행 선택해야 그때서야 가능. **이런 다른규칙 삭제좀하자고.**」
///
/// ⛔TWO QUESTIONS, ONE ANSWER EACH. A lane row cannot be re-ordered unless
/// it heads an fx chain, but EVERY row can be selected — and the drag
/// target that says the first must still answer the second, or a span
/// anchored on a lane never updates and a span anchored elsewhere cannot
/// stop on one. [LayerRowDragTarget.onCrossed] is deliberately empty here:
/// this target exists for the select half alone.
///
/// ⚠️Both grids build it — the horizontal rail and the vertical sheet — so
/// the axis and the row extent are the caller's; everything else is the
/// law. Written per grid, one of them had `onCrossed` and no
/// `onSelectCrossed`, which is exactly the bug B4-3 named.
Widget _laneSelectOnlyDragTarget(
  ({TimelineDisplayRow row, String laneId}) lane,
  TimelineRowDragHooks hooks,
  ({
    Axis axis,
    double rowExtent,
    _RowReach reach,
    void Function(int rowDelta)? onSelectCrossed,
    // The A5 grip, as the row-drag wrapper's: a select drag is held by its
    // row as a move is ([HeldRowPin]).
    VoidCallback? onGripTaken,
    VoidCallback? onGripReleased,
  })
  wiring, {
  required Widget child,
}) {
  final onSelectCrossed = wiring.onSelectCrossed;
  if (hooks.onSelectBegin == null || onSelectCrossed == null) {
    return child;
  }
  return LayerRowDragTarget(
    subject: LaneRowSubject(lane.row.layer.id, lane.laneId),
    slotBefore: lane.row.layerIndex,
    rowExtent: wiring.rowExtent,
    selectRowDeltaAt: wiring.reach.selectRowDeltaAt,
    pointerRowsAt: wiring.reach.pointerRowsAt,
    axis: wiring.axis,
    hooks: hooks,
    drawsTheGapAfter: false,
    onCrossed: (_, _, _) {},
    onSelectCrossed: onSelectCrossed,
    onGripTaken: wiring.onGripTaken,
    onGripReleased: wiring.onGripReleased,
    child: child,
  );
}

/// A LANE row's drag wrapper: the fx chain header's re-order target, or —
/// for every other lane row, and for a header the chain cannot place — the
/// select-only target above.
///
/// 🚨ONE function for the rail and the sheet, like the two targets above it
/// (the audit's clone scan, round 8, the grids' second-largest pair). Each
/// grid had spelled the whole thing: the same four gates (a group header,
/// an effect lane id, no parameter id, a slot that is still in the chain),
/// the same subject, the same tail after the crossing — and each
/// had to remember the select-only fallback afterwards. Both answers live
/// here now, so a caller cannot take one and forget the other.
///
/// ⛔The Transform group header is never a chain member: it is where the
/// chain ends. That is [parseEffectLaneId] answering null, not a rule of
/// this function's own — so it falls to select-only like any parameter
/// lane.
///
/// ★A lane row cannot be RE-ORDERED unless it heads a chain, but every row
/// can be SELECTED. Those are two questions, and only the first one ever
/// needed an answer here (B4-3).
///
/// A header's drag lands in whichever row's chain the pointer is over
/// ([effectDropUnder]). ↩️It stayed in its own (R5 #15: 「an effect holds
/// nothing」, so the on-row band was ignored) until 유저 2026-12-29 asked for
/// the chosen effects to go where they are dropped.
Widget _laneRowDragTarget(
  ({TimelineDisplayRow row, PropertyLaneRow lane}) subject,
  TimelineRowDragHooks hooks,
  ({
    Axis axis,
    double rowExtent,
    _RowReach reach,
    List<TimelineDisplayRow> Function() dragRows,
    void Function(List<TimelineDisplayRow> rows, int rowDelta)?
    onRowSelectionSpan,
    // The A5 grip: the rail PINS the held row in its window (the window
    // would otherwise unmount it mid-drag) and the sheet has nothing to
    // pin, so this is the caller's answer and not a rule of this function.
    VoidCallback? onGripTaken,
    VoidCallback? onGripReleased,
  })
  wiring, {
  required Widget child,
}) {
  final row = subject.row;
  final span = wiring.onRowSelectionSpan;
  // ONE derivation of the select half for both branches below.
  final onSelectCrossed = span == null
      ? null
      : (int rowDelta) => span(wiring.dragRows(), rowDelta);
  Widget selectOnly() => _laneSelectOnlyDragTarget(
    (row: row, laneId: subject.lane.laneId),
    hooks,
    (
      axis: wiring.axis,
      rowExtent: wiring.rowExtent,
      reach: wiring.reach,
      onSelectCrossed: onSelectCrossed,
      onGripTaken: wiring.onGripTaken,
      onGripReleased: wiring.onGripReleased,
    ),
    child: child,
  );

  final effectId = effectHeadedBy(subject.lane);
  if (effectId == null) {
    return selectOnly();
  }
  final headers = effectHeaderRowsOf(wiring.dragRows(), row.layer.id);
  final slot = headers.indexWhere((header) => header.effectId == effectId);
  if (slot < 0) {
    return selectOnly();
  }
  return LayerRowDragTarget(
    subject: EffectRowSubject(row.layer.id, effectId),
    slotBefore: slot,
    rowExtent: wiring.rowExtent,
    selectRowDeltaAt: wiring.reach.selectRowDeltaAt,
    pointerRowsAt: wiring.reach.pointerRowsAt,
    axis: wiring.axis,
    hooks: hooks,
    onGripTaken: wiring.onGripTaken,
    onGripReleased: wiring.onGripReleased,
    grip: () => effectRowDragChips(
      headers: effectHeadersIn(wiring.dragRows()),
      pressed: EffectRowSubject(row.layer.id, effectId),
      hooks: hooks,
    ),
    drawsTheGapAfter: slot == headers.length - 1,
    linesBeyond: wiring.reach.linesBeyond,
    onCrossed: effectRowCrossing(hooks, () {
      final rows = wiring.dragRows();
      final from = rows.indexWhere((each) => each.address == row.address);
      return (rows: rows, from: from);
    }),
    // B4-3: the SELECT half, the same one every layer row already had.
    onSelectCrossed: hooks.onSelectBegin == null ? null : onSelectCrossed,
    child: child,
  );
}
