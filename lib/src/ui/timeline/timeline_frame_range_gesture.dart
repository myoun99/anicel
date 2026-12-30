import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../input/eager_pan_gesture_recognizer.dart';
import '../input/shift_press.dart' show aPressHoldsShift;
import '../debug/input_inspector.dart' show InputInspector;
import '../widgets/instant_tap_region.dart' show InstantTapRegion;
import '../widgets/press_menu_region.dart';
import 'press_menu_scope.dart';
import '../widgets/named.dart';

import '../../models/key_range_shift.dart' show FrameStretch;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_frame_range.dart';
import '../../models/timeline_row_address.dart';
import 'axis_turn.dart' show offsetAlong, partAcross, partAlong;
import 'berth_row.dart' show rowAddressNow;
import 'lane_motion.dart' show LaneMotionHooks;
import 'property_lane_model.dart';
import 'timeline_double_tap.dart';
import 'timeline_edge_auto_pan.dart' show edgeAutoPanApply;
import '../input/timeline_edit_pan.dart';
import 'timeline_frame_coordinate_policy.dart' show frameAtVisibleX;
import 'timeline_frame_geometry.dart';
import 'timeline_row_freeze.dart' show frozenRowsTravelFix;
import 'timeline_row_span_resolver.dart' show resolveBlockMoveTargetLayer;
import 'timeline_exposure_comma_drag_policy.dart';
import 'transform_lane_policy.dart' show laneSelectionPicksKey;

/// A range drag that finished under the finger: tell the session how it
/// ended, and hand the grip back.
///
/// ⛔THE GRIP GOES BACK WHETHER IT ENDED OR WAS CANCELLED. Four methods
/// wrote this out — end and cancel, in each of the two gesture layers —
/// and a grip that is not handed back pins its row with nothing left on
/// screen to release it.
///
/// The caller clears its own mode FIRST and passes what it was: a
/// callback that rebuilds must not see a mode the drag has left.
void reportRangeDragFinished({
  required bool dragging,
  required bool moving,
  required VoidCallback onMoveFinished,
  required VoidCallback releaseGrip,
}) {
  if (moving) {
    onMoveFinished();
  }
  if (dragging) {
    releaseGrip();
  }
}

/// Session-level hooks for the frame-range MOVE drag (UI-R8) — the grid
/// resolves the pointer's row into [onUpdate]'s target layer before
/// forwarding, exactly like the block-move callbacks it succeeds.
/// Retires a range drag whose layer is being unmounted mid-gesture (the
/// row scrolled out of the window).
///
/// A mid-drag unmount commits the move AFTER the frame rather than
/// leaking an open session (the R12-③ rule) — and hands the grip back
/// either way, so the pin cannot outlive the layer that took it.
///
/// ⛔BOTH RANGE GESTURE LAYERS RETIRE THIS WAY. Written out per State, an
/// unmount that stopped releasing the grip in one of them would pin its
/// row with nothing left on screen to release it.
void retireRangeDragOnUnmount({
  required bool dragging,
  required bool moving,
  required VoidCallback onMoveEnd,
  required VoidCallback releaseGrip,
}) {
  if (moving) {
    WidgetsBinding.instance.addPostFrameCallback((_) => onMoveEnd());
  }
  if (dragging) {
    WidgetsBinding.instance.addPostFrameCallback((_) => releaseGrip());
  }
}

class TimelineRangeMoveCallbacks {
  const TimelineRangeMoveCallbacks({
    required this.holds,
    required this.onBegin,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
  });

  /// Whether a drag that starts on [grabLayerId] inside the selection is
  /// nobody's — the row's blocks cannot move (F-263-Q1; the session's
  /// `grabHolds` says which rows and why). Asked BEFORE [onBegin].
  final bool Function(LayerId grabLayerId) holds;

  /// Starts moving the CURRENT selection; false = nothing to move.
  ///
  /// [grabLayerId] is the row the pointer went DOWN on (R27 #8). The row
  /// hop a step asks for is "this row lands on the row under the
  /// pointer" — measuring it from the selection's anchor instead made the
  /// hop wrong whenever the two differed (select upward, grab the block).
  /// [grabFrame] is the frame it went down on, on the selection's axis:
  /// where a trade of pictures counts the hand from (H111).
  final bool Function(LayerId grabLayerId, int grabFrame) onBegin;
  final void Function({required int frameDelta, LayerId? targetLayerId})
  onUpdate;
  final VoidCallback onEnd;
  final VoidCallback onCancel;
}

/// Host-level hooks for the whole range feature (UI-R8), threaded from the
/// tab host into both grids as ONE bundle: the session's selection state,
/// the select-drag hook, the tap-clear and the move-drag session.
class TimelineFrameRangeHooks {
  const TimelineFrameRangeHooks({
    required this.selection,
    required this.onSelectUpdate,
    required this.onClear,
    required this.move,
    this.shiftFrom,
  });

  final ValueListenable<TimelineFrameRangeSelection?> selection;

  /// Where a Shift press selects from — the row the panel stands on and the
  /// playhead's frame ([TimelineRangeGestureCallbacks.shiftFrom], 🗣️I-182).
  /// Null: Shift changes nothing on these cells.
  final RangeShiftFrom? Function()? shiftFrom;

  /// [headLayerId] is the row under the pointer (UI-R17 #8 — the grid
  /// resolves cross-row drags like it does for moves); null/anchor keeps
  /// the single-layer selection.
  ///
  /// [spanRows] is what the drag SWEPT, sliced off the mounting surface's own
  /// display row list — the authoritative span since 2026-08-12, lane rows
  /// included: a drag reaching down into a layer's own lanes stops at the
  /// hovered one in its rows (R27 #14, one band — 유저 2026-10-25). Empty
  /// from a surface that has no row list in reach, which then keeps the
  /// older layer-derived behaviour.
  final void Function(
    LayerId layerId,
    int anchorIndex,
    int headIndex, {
    LayerId? headLayerId,
    List<TimelineRowAddress> spanRows,
  })
  onSelectUpdate;
  final VoidCallback onClear;
  final TimelineRangeMoveCallbacks move;
}

/// Grid-side adapter (Axis-shared): resolves the gesture layer's row
/// deltas against the current display rows and forwards to the session
/// move hooks — the block-move resolver's successor.
class TimelineRangeMoveRowResolver {
  TimelineRangeMoveRowResolver();

  List<TimelineDisplayRow> rows = const [];
  TimelineRangeMoveCallbacks? session;

  /// The row the move in flight was pressed on — where its row steps are
  /// counted from.
  TimelineRowAddress? _source;

  /// [TimelineRangeMoveCallbacks.holds], of the layer the row a drag
  /// started on belongs to — the reading the move's begin makes of it.
  bool holdsRow(TimelineRowAddress row) {
    final layerId = row.owningLayerId;
    return layerId != null && (session?.holds(layerId) ?? false);
  }

  /// Begins the move of the layer [row] belongs to — a lane row answers
  /// with its layer ([TimelineRowAddress.owningLayerId]) — grabbed at
  /// [frame].
  bool begin(TimelineRowAddress row, int frame) {
    final callbacks = session;
    final layerId = row.owningLayerId;
    if (callbacks == null || layerId == null) {
      return false;
    }
    final accepted = callbacks.onBegin(layerId, frame);
    _source = accepted ? row : null;
    return accepted;
  }

  void update(int frameDelta, int rowDelta) {
    final callbacks = session;
    final source = _source;
    if (callbacks == null || source == null) {
      return;
    }
    callbacks.onUpdate(
      frameDelta: frameDelta,
      targetLayerId: resolveBlockMoveTargetLayer(
        rows: rows,
        source: source,
        rowDelta: rowDelta,
      ),
    );
  }

  void end() {
    _source = null;
    session?.onEnd();
  }

  void cancel() {
    _source = null;
    session?.onCancel();
  }
}

/// Where a Shift press selects from (🗣️I-182): the row a surface stands on
/// and the frame it stands at, on the gesture's own frame axis.
typedef RangeShiftFrom = ({TimelineRowAddress row, int frame});

/// The grid-level bundle every cells row mounts (UI-R8): ONE gesture layer
/// whose pan decides its mode at press — inside the current selection =
/// MOVE the range, anywhere else = (re)SELECT a range. Taps fall through
/// to the cells (playhead select) and clear the selection.
class TimelineRangeGestureCallbacks {
  const TimelineRangeGestureCallbacks({
    required this.isInSelection,
    required this.onSelectUpdate,
    required this.onTapClear,
    this.rowHolds,
    required this.onMoveBegin,
    required this.onMoveUpdate,
    required this.onMoveEnd,
    required this.onMoveCancel,
    this.onGripTaken,
    this.onGripReleased,
    this.shiftFrom,
    this.pointerRowsAt,
  });

  /// Where a pointer [crossOffset] pixels from [row]'s top stands, in the
  /// rows the mount draws, counted from that top — fractional inside a row,
  /// and the room an open graph stands past its lanes no row
  /// ([TimelineRowEdges.rowsAt]): what a MOVE's row steps count, as the
  /// rail's row drag counts its own (`LayerRowDragTarget.pointerRowsAt`).
  ///
  /// R9 #25 for the move: this layer knows its own row's height and no
  /// other's. ↩️The move counted every row as tall as the one pressed, so a
  /// block carried past an open graph — taller than its lanes (I-89 ③) —
  /// landed rows past the hand: on the timeline and on the conte, the row
  /// under the one it was let go on.
  ///
  /// Null counts every row as tall as [row].
  final double Function(TimelineRowAddress row, double crossOffset)?
  pointerRowsAt;

  /// Where a SHIFT press on this row selects from ([aPressHoldsShift] —
  /// 🗣️I-182, 유저 2026-11-30: 「쉬프트 누른채로 … 현재랑 대상이랑
  /// 범위선택」): the row the surface stands on and the frame it stands at.
  /// A Shift press selects from there to the cell pressed — the select
  /// drag's own step ([onSelectUpdate]) — and stands nowhere; held into a
  /// drag it sweeps on from there, inside the selection too (it never
  /// moves). Asked at the press; null there selects nothing.
  ///
  /// Null: Shift changes nothing on this row.
  final RangeShiftFrom? Function()? shiftFrom;

  /// A5/D42 grip seam for surfaces that WINDOW their rows: any drag this
  /// layer is running (select OR move) holds its row, so the mount can pin
  /// it against the window sliding past — D42's own vertical auto-pan is
  /// what slides it. Null on surfaces that build every row.
  final void Function(TimelineRowAddress row)? onGripTaken;
  final void Function(TimelineRowAddress row)? onGripReleased;

  /// "Is this cell inside the live selection?" — read at PRESS to pick the
  /// drag's mode (inside = MOVE, anywhere else = SELECT).
  ///
  /// A predicate rather than the selection object itself: the timeline
  /// answers from its [TimelineFrameRangeSelection], the storyboard's cut
  /// row from its selected cut run, and the gesture has no business
  /// knowing which. It stays a callback (not a rebuild input) for the same
  /// reason the listenable did — this layer has nothing to lay out or
  /// paint, so a selection change must never rebuild it.
  final bool Function(TimelineRowAddress row, int frameIndex) isInSelection;

  /// A select-drag step: anchor = where the drag started, head = the
  /// pointer's frame now (the session snaps to whole blocks).
  ///
  /// [headCrossOffset] is the pointer's CROSS-AXIS position in pixels,
  /// measured from this row's top (negative above it) — the raw material
  /// for the Excel-style cross-row select (UI-R17 #8). It is deliberately
  /// NOT a row count: this layer does not know how tall the other rows
  /// are, and R9 #25 is the bug that guess produced. The mount resolves it
  /// with the heights it paints — see `timeline_row_cross_offset.dart`.
  ///
  /// [from] is the row the span runs from: [row] itself, or the row a Shift
  /// press stood on ([shiftFrom]), [anchorIndex] then its frame. The
  /// pointer's reach is still measured from [row], the row pressed.
  final void Function(
    TimelineRowAddress row,
    int anchorIndex,
    int headIndex,
    double headCrossOffset, {
    required TimelineRowAddress from,
  })
  onSelectUpdate;

  /// A plain tap on the cells (no drag): clears the selection — the row's
  /// own pointer-down keeps doing the playhead/cut select.
  ///
  /// R10 note: this one deliberately does NOT seek, though its lane
  /// sibling does. A cells row's press policy is already tuned — it stands
  /// down inside a live selection so a move can start (UI-R22 #2) and it
  /// stands down for touch while touch owns the scroll (UI-R23 feedback
  /// #2, "the first scroll touch kept moving the playhead"). Seeking on
  /// the release would walk straight back through both.
  final void Function(TimelineRowAddress row) onTapClear;

  /// Whether [row] is one whose blocks cannot move at all. A drag that
  /// starts on it INSIDE the selection is nobody's: no move, no new
  /// selection, and the selection stays (F-263-Q1, 유저 2026-10-07:
  /// 「옮길 수 없는 행을 누르면 아무 일도 안 일어난다」). Read before
  /// [onMoveBegin], which is then not asked.
  ///
  /// Null on a surface none of whose rows is such a row.
  final bool Function(TimelineRowAddress row)? rowHolds;

  /// Move mode (handle-level): pure grid geometry — frame steps along the
  /// main axis, ROW steps across it (the mount maps rows onto layers or
  /// tracks). [frameIndex] is where the pointer went DOWN, which is what
  /// tells a cut row WHICH block was grabbed.
  final bool Function(TimelineRowAddress row, int frameIndex) onMoveBegin;
  final void Function(int frameDelta, int rowDelta) onMoveUpdate;
  final VoidCallback onMoveEnd;
  final VoidCallback onMoveCancel;
}

enum _RangeDragMode { none, select, move }

/// The row-wide gesture layer for range selection + range move (UI-R8).
/// Replaces the block-body move handle: dragging frames now SELECTS, and
/// dragging the selected span moves it (TVP style). Translucent + pen/
/// mouse only, so taps keep falling through to the cells and a finger
/// still scrolls the grid (the block-move handle's arena contract).
///
/// Row-addressed rather than layer-addressed: the storyboard's CUT row
/// mounts this same layer with a [TrackRowAddress], so the four surfaces
/// share one drag state machine instead of one of them owning a lookalike.
class TimelineFrameRangeGestureLayer extends StatefulWidget {
  const TimelineFrameRangeGestureLayer({
    super.key,
    required this.row,
    required this.geometry,
    required this.crossAxisExtent,
    required this.callbacks,
    this.axis = Axis.horizontal,
  });

  /// The row this layer covers — a layer's cells or a track's cuts — as it
  /// was built; a press addresses the row as it stands ([rowAddressNow]).
  final TimelineRowAddress row;

  /// The LIVE frame-axis geometry (R28 #4): read at gesture time, so a zoom
  /// step never rebuilds this layer — it has nothing to lay out or paint.
  final TimelineFrameGeometryHandle geometry;

  /// Row height (horizontal) / column width (X-sheet) — also the cross-
  /// axis row step for move drags.
  final double crossAxisExtent;

  final TimelineRangeGestureCallbacks callbacks;
  final Axis axis;

  @override
  State<TimelineFrameRangeGestureLayer> createState() =>
      _TimelineFrameRangeGestureLayerState();
}

class _TimelineFrameRangeGestureLayerState
    extends State<TimelineFrameRangeGestureLayer>
    with _RangeDragFirstStep {
  /// Whether this press already dropped the range on its DOWN (R5 #12), so
  /// the release below does not say the same thing a second time.
  bool _clearedOnDown = false;

  /// The row as it stands at the event — what a press addresses. 🚨I-57
  /// (10-13): a kept cells row stands for the next cut's layer in the same
  /// elements, so the address is asked when the hand comes down.
  TimelineRowAddress get _rowNow => rowAddressNow(context, widget.row);

  /// The row the drag in flight began on: what its steps and its release
  /// address, whatever the row stands for by then — the grip is handed back
  /// where it was taken.
  late TimelineRowAddress _dragRow = widget.row;

  @override
  int _frameAt(Offset localPosition) => widget.geometry.value.cellAt(
    partAlong(widget.axis, localPosition),
  );

  @override
  bool _pressedInSelection(int frame) =>
      widget.callbacks.isInSelection(_rowNow, frame);

  @override
  Axis get _dragAxis => widget.axis;

  @override
  double get _dragCellExtent => widget.geometry.value.frameCellExtent;

  @override
  double get _dragRowExtent => widget.crossAxisExtent;

  @override
  double _pointerRowsAt(double crossOffset) =>
      widget.callbacks.pointerRowsAt?.call(_dragRow, crossOffset) ??
      crossOffset / _dragRowExtent;

  void _startDrag(Offset localPosition, {required PointerDeviceKind? kind}) {
    _scrolledMain = 0;
    _scrolledCross = 0;
    _crossFix = 0;
    final row = _rowNow;
    if (kind != null && _takesShift(kind)) {
      _beginShiftSelect(row, localPosition);
      return;
    }
    final frame = _frameAt(localPosition);
    final insideSelection = widget.callbacks.isInSelection(row, frame);
    final rowHolds = widget.callbacks.rowHolds?.call(row) ?? false;
    if (insideSelection && rowHolds) {
      // Nobody's: no mode, and nothing to pin a row for. But the hand
      // DRAGGED — on a row that moves, this step would have carried the
      // selection — so its release is no tap, for this layer or for the
      // cells under it: a tap there lets the selection go.
      _dragStepped = true;
      return;
    }
    _dragRow = row;
    if (insideSelection && widget.callbacks.onMoveBegin(row, frame)) {
      setState(() {
        _mode = _RangeDragMode.move;
        _beginMoveSteps(_crossOffsetAt(localPosition));
      });
      widget.callbacks.onGripTaken?.call(row);
      return;
    }
    _beginSelect(frame, row, localPosition);
    // A SELECT holds its row too: the cross-axis auto-pan can slide the
    // window past the anchor, and an unpinned anchor's recognizer would
    // dispose and freeze the drag mid-sweep. Its band waits for its first
    // step ([_selectHeadStepped]).
    widget.callbacks.onGripTaken?.call(row);
  }

  /// Whether a press by [kind] is a Shift press this row takes
  /// ([TimelineRangeGestureCallbacks.shiftFrom]).
  bool _takesShift(PointerDeviceKind kind) =>
      widget.callbacks.shiftFrom != null && aPressHoldsShift(kind);

  /// A Shift press's SELECT held into a drag ([_beginShiftSelectSteps]),
  /// to the cell under [localPosition] on [row]: shown at once and swept on
  /// from there.
  void _beginShiftSelect(TimelineRowAddress row, Offset localPosition) {
    final from = _beginShiftSelectSteps(
      widget.callbacks.shiftFrom!,
      localPosition,
    );
    if (from == null) {
      return;
    }
    _dragRow = row;
    widget.callbacks.onGripTaken?.call(row);
    _shiftSelect(row, from, localPosition);
  }

  /// A Shift press that did not drag ([InstantTapRegion.onShiftTap]): the
  /// select it would have begun, over no travel.
  void _shiftPress(Offset localPosition) {
    final from = widget.callbacks.shiftFrom?.call();
    if (from != null) {
      _shiftSelect(_rowNow, from, localPosition);
    }
  }

  /// The select from [from] to the cell under [localPosition] on [row].
  void _shiftSelect(
    TimelineRowAddress row,
    RangeShiftFrom from,
    Offset localPosition,
  ) => widget.callbacks.onSelectUpdate(
    row,
    from.frame,
    _frameAt(localPosition),
    _crossOffsetAt(localPosition),
    from: from.row,
  );

  void _updateDrag(DragUpdateDetails details) => _stepTheDrag(
    context,
    details,
    select: (head, cross) => widget.callbacks.onSelectUpdate(
      _dragRow,
      _anchorIndex,
      head,
      cross,
      from: _selectFrom,
    ),
    move: () => _moveStep(
      details,
      acrossRows: true,
      onStep: widget.callbacks.onMoveUpdate,
    ),
  );

  void _endDrag() => _finishDrag(widget.callbacks.onMoveEnd);

  /// The rebuild the move's end asks for comes before its word to the
  /// session.
  void _finishDrag(VoidCallback onMoveFinished) => _finishTheDrag(
    onMoveFinished: () {
      setState(() {});
      onMoveFinished();
    },
    releaseGrip: () => widget.callbacks.onGripReleased?.call(_dragRow),
  );

  void _cancelDrag() => _finishDrag(widget.callbacks.onMoveCancel);

  @override
  void dispose() {
    final callbacks = widget.callbacks;
    final row = _dragRow;
    _retireTheDrag(
      onMoveEnd: callbacks.onMoveEnd,
      releaseGrip: () => callbacks.onGripReleased?.call(row),
    );
    super.dispose();
  }

  /// Named for its row, not keyed (I-57, 10-13): the row shows one layer
  /// and then another in the same elements.
  @override
  Widget build(BuildContext context) => Named(
    'timeline-range-gesture-${widget.row.keySuffix}',
    child: _layer(context),
  );

  Positioned _layer(BuildContext context) {
    return Positioned.fill(
      // Two detectors: the TAP (any device — a finger tap clears the
      // selection too) and the PAN. Touch joined the pan set (UI-R17
      // #6/#8): stylus pens report as TOUCH on some Windows/tablet
      // drivers, which left range selection pen-dead there — cell-area
      // panning stays available on the rulers/scrollbars.
      // PEN-10 probe: with the Input Inspector open, a down REACHING
      // this layer logs 'range IN' — a 'tl dn' without a matching 'IN' is
      // the hit-test-exclusion smoking gun. ⛔Its own first token: the
      // inspector keeps one slot per emitter, keyed by that word, and
      // under `tl` this line would overwrite the glide stop's down on
      // every press — the absence it exists to show could never be seen.
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (InputInspector.visible.value) {
            InputInspector.note('range IN=${event.kind.name}');
          }
          // R5 #12: a press OUTSIDE the selection drops it HERE, on the
          // down, not on the release.
          //
          // The tap-up clear alone made the same row feel slower than any
          // other row: pressing a different row drops the range through
          // the layer select, which is a pointer-DOWN path, while pressing
          // elsewhere in the same row had to wait for the tap to win an
          // arena it shares with the pan — and a press that drifts a few
          // pixels never becomes a tap at all, so the range simply stayed.
          //
          // Inside the selection is left alone: that press may be the
          // start of a MOVE, and a tap that turns out to be only a tap
          // still clears on the release below.
          //
          // DEVICE-GATED to the edit set — the same one the pan below
          // takes. A finger that owns the scroll must not drop a selection
          // by starting to scroll over it; its TAP still clears, on the
          // release, exactly as before (UI-R23 feedback #2's rule, which
          // an ungated down would have walked straight back through).
          //
          // 🗣️I-182: nor a SHIFT press — it makes the selection itself, from
          // where the surface stands ([_shiftPress]), and its region has
          // heard the down before this listener does.
          //
          // 🗣️F-676: nor a right-click — the press menu's
          // ([InstantTapRegion.pressIsPrimary], as the release below asks):
          // its pick lets go what a tap would, where the menu sees it go and
          // puts it back as it closes (`RangeSelections.letGoWhatThePressMade`).
          // ↩️Till 12-15 this down let the rows go before the menu opened,
          // and nothing came back.
          final row = _rowNow;
          _clearedOnDown =
              InstantTapRegion.pressIsPrimary(event) &&
              AppInput.timelineEditPanDevices.contains(event.kind) &&
              !_takesShift(event.kind) &&
              !widget.callbacks.isInSelection(
                row,
                _frameAt(event.localPosition),
              );
          if (_clearedOnDown) {
            // 🗣️F-676: a held pen or mouse opens the menu after this down
            // has let go — the menu puts back what the press found.
            PressMenuScope.maybeOf(context)?.downLetsGo(event.pointer);
            widget.callbacks.onTapClear(row);
          }
        },
        // The release still clears for everything the down could not
        // decide: a press inside the selection that turned out to be a
        // tap, and the devices the down stands down for.
        //
        // 🚨OFF THE ARENA, as every primary tap beside a double tap is
        // ([InstantTapRegion] — 유저: 「아무것도 안 했는데 300ms나 반응성
        // 느려지는 거잖아」). ↩️It was a `GestureDetector`'s tap-up until
        // F-255 put the frame blocks' double tap on the storyboard's cut
        // row: an arena tap waits out the double-tap window wherever a
        // double tap shares its row, and measured there a click inside a
        // cut selection took 300ms to drop it, where it had taken none.
        //
        // ⛔And a press this layer's own pan carried is a DRAG, however
        // short: a move's first step can come inside the tap's slop (F-238,
        // a cell narrower than it), and that release must not drop the
        // selection it has just moved. The pan's end comes after this — a
        // pointer's listeners hear its up before the recognisers do — so
        // the mode still says.
        //
        // The taps that CANNOT see this layer's mode — the cells under it —
        // are told through the pointer instead, once the drag has changed
        // something ([_dragStepped], `pointerDragTookAStep`).
        //
        // 🗣️I-182: a SHIFT press selects here, in place of the pick under it
        // and at the pick's own moment (the cells' press law), and its
        // release clears nothing.
        child: InstantTapRegion(
          behavior: HitTestBehavior.translucent,
          pressSeeksFor: AppInput.timelineCellPressSeeks,
          onTap: (_) {},
          onShiftTap: widget.callbacks.shiftFrom == null ? null : _shiftPress,
          onSettledTap: (_) {
            if (!_clearedOnDown && _mode == _RangeDragMode.none) {
              widget.callbacks.onTapClear(_rowNow);
            }
          },
          child: TimelineEditPan(
            debugOwner: this,
            firstStepAt: _firstStepAt,
            draggedAStep: () => _dragStepped,
            onStart: (details) =>
                _startDrag(details.localPosition, kind: details.kind),
            onUpdate: _updateDrag,
            onEnd: _endDrag,
            onCancel: _cancelDrag,
          ),
        ),
      ),
    );
  }
}

/// Host-level hooks for the LANE range feature — the lane counterpart of
/// [TimelineFrameRangeHooks], and the same two-level shape (C②): hosts
/// speak SESSION vocabulary (which lane the span ends on), the mounting
/// surface resolves geometry (raw pixels → rows) before calling up.
class TimelineLaneRangeHooks {
  const TimelineLaneRangeHooks({
    required this.selection,
    required this.onSelectUpdate,
    required this.onTapAt,
    required this.onTapClear,
    required this.onMoveBegin,
    required this.moveLands,
    required this.onMoveUpdate,
    required this.onMoveEnd,
    required this.onMoveCancel,
    this.onActivateAt,
    this.onCreateKeys,
    this.shiftFrom,
    this.motions,
  });

  /// What the letters after the lanes' last keys tell and are told
  /// ([LaneMotionHooks]) — null draws none.
  final LaneMotionHooks? motions;

  /// Where a Shift press on a lane selects from — the row the panel stands
  /// on and the playhead's frame ([TimelineRangeGestureCallbacks.shiftFrom],
  /// 🗣️I-182). Null: Shift changes nothing on the lanes.
  final RangeShiftFrom? Function()? shiftFrom;

  /// The session's live LANE selection.
  final ValueListenable<TimelineLaneSelection?> selection;

  /// A select-drag step. The lanes it covers are resolved by the MOUNT
  /// against the rows it actually draws, so the hosts' hand-kept lane lists
  /// (which drifted on the storyboard) are gone.
  final void Function(
    LayerId layerId,
    String laneId,
    int anchorIndex,
    int headIndex,
    // The lane ids the drag covers, sliced out of the rows the rail DREW
    // — 절대명령 2「선택범위는 레이어 불문 자유롭게」. The rail is the only
    // thing that knows what is on screen, so it is the thing that answers.
    List<String> spanLaneIds,
  )
  onSelectUpdate;

  /// A press on the band: STAND on the frame of this (layer, lane).
  final void Function(LayerId layerId, String laneId, int frameIndex) onTapAt;

  /// A DOUBLE tap on one cell of the band — see
  /// [TimelineLaneRangeCallbacks.onActivateAt]. Null leaves the band
  /// without one.
  final void Function(LayerId layerId, String laneId, int frameIndex)?
  onActivateAt;

  /// A plain tap on the band (no drag): clears the selection — the CELLS
  /// family's `TimelineRangeGestureCallbacks.onTapClear`, restated for lanes.
  ///
  /// 🚨H18 (유저 2026-08-22): 「fx헤더,멤버행의 선택범위 규칙이 다름 … 또
  /// 몇번째인지 모를정도의 통일 안한흔적」. BOTH families publish the anchor
  /// span at drag start; only the cells family took it back when the press
  /// settled into a tap, so a click on an fx row left a one-cell band.
  final VoidCallback onTapClear;

  /// The ＋ on the lane selection as it stands — see
  /// [TimelineLaneRangeCallbacks.onCreateKeys]. Null leaves a header
  /// graph's pen adding nothing.
  final VoidCallback? onCreateKeys;

  final bool Function() onMoveBegin;

  /// Whether the move in flight lands [frameDelta] frames on, as a step
  /// there would — what a header graph's key asks before it snaps there.
  final bool Function(int frameDelta) moveLands;

  /// A move step: the selection [frameDelta] frames along — after
  /// [stretch], where a header graph's box stretches its keys (I-3 ⑥) —
  /// and, carried by a header graph's key or box, its keys' [values]
  /// (I-3 ②) — each key where its [landings] say, where one corner of the
  /// box goes alone (graph-box-handles-more ⓐ).
  final void Function(
    int frameDelta, {
    FrameStretch? stretch,
    LaneKeyValues? values,
    LaneKeyLandings? landings,
  })
  onMoveUpdate;
  final VoidCallback onMoveEnd;
  final VoidCallback onMoveCancel;
}

/// The LANE bands' gesture bundle (UI-R23 #3 part 2): the (layer, lane)
/// selection domain — a band pan SELECTS on that lane, a pan starting
/// inside the lane selection MOVES its keys along the frame axis. Fully
/// independent of the cells' [TimelineRangeGestureCallbacks].
class TimelineLaneRangeCallbacks {
  const TimelineLaneRangeCallbacks({
    required this.selection,
    required this.onSelectUpdate,
    required this.onTapAt,
    required this.onTapClear,
    required this.onMoveBegin,
    required this.moveLands,
    required this.onMoveUpdate,
    required this.onMoveEnd,
    required this.onMoveCancel,
    this.onGripTaken,
    this.onGripReleased,
    this.onActivateAt,
    this.onCreateKeys,
    this.onSelectRows,
    this.band,
    this.shiftFrom,
    this.motions,
  });

  /// What the letters after the lanes' last keys tell and are told
  /// ([LaneMotionHooks]) — null draws none.
  final LaneMotionHooks? motions;

  /// Where a Shift press on this lane selects from, in place of its pick —
  /// the cells' [TimelineRangeGestureCallbacks.shiftFrom] (🗣️I-182). Null:
  /// Shift changes nothing on this lane.
  final RangeShiftFrom? Function()? shiftFrom;

  /// The cells family's bundle on the same rows, whose BAND can hold a lane
  /// row beside its layer's (R27 #14, F-87): a press inside it on this lane
  /// is the band's move (H20, `_startDrag`). Null on a surface whose band
  /// holds no lane row.
  final TimelineRangeGestureCallbacks? band;

  /// The same A5/D42 grip seam the cells layer carries: a lane drag holds
  /// its LANE row against a windowing mount. Null on surfaces that build
  /// every row.
  final void Function(TimelineRowAddress row)? onGripTaken;
  final void Function(TimelineRowAddress row)? onGripReleased;

  /// The session's live LANE selection (read at press to pick the mode).
  final ValueListenable<TimelineLaneSelection?> selection;

  /// A select-drag step. [headCrossOffset] is the pointer's CROSS-AXIS
  /// position in raw pixels from this lane row's top (negative above it)
  /// — the R9 #25 rule, now on the lane family too: the gesture does not
  /// know the other rows' heights, so the MOUNT that draws them resolves
  /// the offset (the storyboard rail is the mixed-height surface that
  /// made the old uniform row count wrong).
  ///
  /// [from] is the row the span runs from: this lane itself, or the row a
  /// Shift press stood on ([shiftFrom]) — a lane, or a row of cells, whose
  /// law the span then takes.
  final void Function(
    LayerId layerId,
    String laneId,
    int anchorIndex,
    int headIndex,
    double headCrossOffset, {
    required TimelineRowAddress from,
  })
  onSelectUpdate;

  /// A press on the band: STAND on [frameIndex] of this (layer, lane) —
  /// seek there and take the lane as the current row. Whether it also
  /// clears the selection is the session's question (`standOnRow`'s T10
  /// guard: outside clears, inside holds for the move).
  ///
  /// R10: a lane band paints its cells rather than mounting cell widgets,
  /// and the seek lived on the cell widget, so property rows were the one
  /// place with visible frame cells that the playhead could not be put on.
  /// One rule instead: wherever frame cells exist, you can stand.
  ///
  /// C6 (2026-08-17): fired by the cells' shared press region — pen/mouse
  /// on the DOWN, before a pan may follow — so ranging on an fx row stands
  /// first exactly as ranging on a cells row does.
  final void Function(LayerId layerId, String laneId, int frameIndex) onTapAt;

  /// A DOUBLE tap on ONE cell of the band: the frame block's activation law
  /// on a lane — 「빈 칸이면 만들고, 찬 칸이면 연다」 — through the same gate
  /// the cells ride, so two taps on two frames stay two stands.
  ///
  /// 🗣️유저 2026-09-11: 「트랜스폼행에서 더블클릭으로 편집창 안열리는것등
  /// 이런거 싹 법 하나로 통일」. A lane band stood on the press and ranged on
  /// the drag like a cells row, and was the one row a double tap did
  /// nothing on. Null leaves the band without one.
  final void Function(LayerId layerId, String laneId, int frameIndex)?
  onActivateAt;

  /// A plain tap on the band (no drag): clears the selection — the CELLS
  /// family's [TimelineRangeGestureCallbacks.onTapClear], restated for
  /// lanes (H18, 유저 2026-08-22: 「fx헤더,멤버행의 선택범위 규칙이 다름」).
  final VoidCallback onTapClear;

  /// The ＋ on the lane selection as it stands — a key on each of its
  /// unkeyed frames, the value there kept: what a header graph's pen
  /// presses once it has picked the cell its line was pressed in (I-3 ④,
  /// AE's pen puts a key on the line). The ＋'s own verb, so the pen's key
  /// is the one the button would have made there. Null leaves the pen
  /// without one.
  final VoidCallback? onCreateKeys;

  /// A BOX drawn on a header graph (I-3 ⑤, AE's graph editor) picking the
  /// frames from [anchorIndex] to [headIndex] across the lanes of [rows] —
  /// the lanes holding the keys it holds, in the order the graph draws
  /// them. One layer's are a lane selection of those lanes; where they
  /// reach another layer's, the MOUNT answers as it answers a lane drag
  /// leaving its group. Null leaves a graph's box picking nothing.
  final void Function(
    List<LaneRowAddress> rows,
    int anchorIndex,
    int headIndex,
  )?
  onSelectRows;

  final bool Function() onMoveBegin;

  /// Whether the move in flight lands [frameDelta] frames on, as a step
  /// there would — what a header graph's key asks before it snaps there.
  final bool Function(int frameDelta) moveLands;

  /// A move step: the selection [frameDelta] frames along — after
  /// [stretch], where a header graph's box stretches its keys (I-3 ⑥) —
  /// and, carried by a header graph's key or box, its keys' [values]
  /// (I-3 ②) — each key where its [landings] say, where one corner of the
  /// box goes alone (graph-box-handles-more ⓐ).
  final void Function(
    int frameDelta, {
    FrameStretch? stretch,
    LaneKeyValues? values,
    LaneKeyLandings? landings,
  })
  onMoveUpdate;
  final VoidCallback onMoveEnd;
  final VoidCallback onMoveCancel;
}

/// The band-wide gesture layer for ONE property lane (UI-R23 #3 part 2)
/// — the lane counterpart of [TimelineFrameRangeGestureLayer]: same
/// EAGER pan (UI-R22F #2), same device policy, same dispose-commits rule
/// (R12-③). Select drags report a cross-axis ROW delta (R26 #3) so the
/// selection spans lane rows like the cells span layers; moves stay
/// frame-axis only.
class TimelineLaneRangeGestureLayer extends StatefulWidget {
  const TimelineLaneRangeGestureLayer({
    super.key,
    required this.layer,
    required this.laneId,
    required this.frameStartIndex,
    required this.frameCellExtent,
    required this.crossAxisExtent,
    required this.callbacks,
    this.axis = Axis.horizontal,
  });

  final Layer layer;
  final String laneId;
  final int frameStartIndex;
  final double frameCellExtent;

  /// Lane-row height (horizontal) / column width (X-sheet) — the select
  /// drag's cross-axis row step (lane rows share one extent).
  final double crossAxisExtent;

  final TimelineLaneRangeCallbacks callbacks;
  final Axis axis;

  @override
  State<TimelineLaneRangeGestureLayer> createState() =>
      _TimelineLaneRangeGestureLayerState();
}

class _TimelineLaneRangeGestureLayerState
    extends State<TimelineLaneRangeGestureLayer>
    with _RangeDragFirstStep {
  /// The BAND whose move the drag in flight is ([_startDrag]) — null while
  /// it is this lane selection's own, or no move.
  TimelineRangeGestureCallbacks? _bandMoving;

  // Lane rows are not memoized (their bands rebuild on every host pass), so
  // this layer keeps the plain scalars — the live-geometry treatment buys
  // nothing where the widget rebuilds anyway.
  @override
  int _frameAt(Offset localPosition) => frameAtVisibleX(
    visibleX: partAlong(widget.axis, localPosition),
    frameStartIndex: widget.frameStartIndex,
    frameCellWidth: widget.frameCellExtent,
    leadingFrameSpacerWidth: 0,
  );

  /// The cells the double tap aims at ([timelineDoubleTapAim]).
  TimelineDoubleTapCells get _cells => (
    frameAt: _frameAt,
    axis: widget.axis,
    cellExtent: () => widget.frameCellExtent,
  );

  /// This layer's row address on the mount's row list — the grip seam's
  /// vocabulary.
  TimelineRowAddress get _rowAddress =>
      LaneRowAddress(widget.layer.id, widget.laneId);

  @override
  bool _pressedInSelection(int frame) =>
      _pressedInBand(frame) || _pressedInLaneSelection(frame);

  /// Whether a press on [frame] is inside a cell BAND that holds this lane
  /// row ([TimelineLaneRangeCallbacks.band]).
  bool _pressedInBand(int frame) =>
      widget.callbacks.band?.isInSelection(_rowAddress, frame) ?? false;

  // R26 #3 follow-up: the HEADER band counts as inside a whole-group
  // selection, so one drag on it grabs every member lane's keys (user rule:
  // "한번에 잡아 이동" — the shared band-row predicate).
  bool _pressedInLaneSelection(int frame) => laneSelectionPicksKey(
    widget.callbacks.selection.value,
    widget.layer.id,
    widget.laneId,
    frame,
  );

  @override
  Axis get _dragAxis => widget.axis;

  @override
  double get _dragCellExtent => widget.frameCellExtent;

  @override
  double get _dragRowExtent => widget.crossAxisExtent;

  /// A band's rows count from this lane (H20), where its mount draws them.
  @override
  double _pointerRowsAt(double crossOffset) =>
      _bandMoving?.pointerRowsAt?.call(_rowAddress, crossOffset) ??
      crossOffset / _dragRowExtent;

  /// 🚨H20: a press inside a BAND that holds this lane row is that band's
  /// move, as a press on any of its cells is — the band carries what each
  /// of its rows holds, wherever it is grabbed. ↩️The press began the lane
  /// selection beside the band (a mixed sweep stood both), so the keys
  /// went alone and the block stayed.
  void _startDrag(Offset localPosition, {required PointerDeviceKind? kind}) {
    _scrolledMain = 0;
    _scrolledCross = 0;
    _crossFix = 0;
    if (kind != null && _takesShift(kind)) {
      _beginShiftSelect(localPosition);
      return;
    }
    final frame = _frameAt(localPosition);
    final band = widget.callbacks.band;
    final bandMoves =
        band != null &&
        _pressedInBand(frame) &&
        band.onMoveBegin(_rowAddress, frame);
    if (bandMoves ||
        (_pressedInLaneSelection(frame) && widget.callbacks.onMoveBegin())) {
      _mode = _RangeDragMode.move;
      _bandMoving = bandMoves ? band : null;
      _beginMoveSteps(_crossOffsetAt(localPosition));
      widget.callbacks.onGripTaken?.call(_rowAddress);
      return;
    }
    _beginSelect(frame, _rowAddress, localPosition);
    widget.callbacks.onGripTaken?.call(_rowAddress);
  }

  /// Whether a press by [kind] is a Shift press this lane takes
  /// ([TimelineLaneRangeCallbacks.shiftFrom]).
  bool _takesShift(PointerDeviceKind kind) =>
      widget.callbacks.shiftFrom != null && aPressHoldsShift(kind);

  /// A Shift press's SELECT held into a drag ([_beginShiftSelectSteps]),
  /// to the cell under [localPosition]: shown at once and swept on from
  /// there. It never moves, inside the band or the lane selection.
  void _beginShiftSelect(Offset localPosition) {
    final from = _beginShiftSelectSteps(
      widget.callbacks.shiftFrom!,
      localPosition,
    );
    if (from == null) {
      return;
    }
    widget.callbacks.onGripTaken?.call(_rowAddress);
    _shiftSelect(from, localPosition);
  }

  /// A Shift press that did not drag: the select, in place of the pick.
  void _shiftPress(Offset localPosition) {
    final from = widget.callbacks.shiftFrom?.call();
    if (from != null) {
      _shiftSelect(from, localPosition);
    }
  }

  /// The select from [from] to the cell under [localPosition] on this lane.
  void _shiftSelect(RangeShiftFrom from, Offset localPosition) =>
      widget.callbacks.onSelectUpdate(
        widget.layer.id,
        widget.laneId,
        from.frame,
        _frameAt(localPosition),
        _crossOffsetAt(localPosition),
        from: from.row,
      );

  void _updateDrag(DragUpdateDetails details) => _stepTheDrag(
    context,
    details,
    select: (head, cross) => widget.callbacks.onSelectUpdate(
      widget.layer.id,
      widget.laneId,
      _anchorIndex,
      head,
      cross,
      from: _selectFrom,
    ),
    move: () {
      final band = _bandMoving;
      _moveStep(
        details,
        acrossRows: band != null,
        onStep: (frames, rows) => band == null
            ? widget.callbacks.onMoveUpdate(frames)
            : band.onMoveUpdate(frames, rows),
      );
    },
  );

  void _endDrag() =>
      _finishDrag(_bandMoving?.onMoveEnd ?? widget.callbacks.onMoveEnd);

  void _finishDrag(VoidCallback onMoveFinished) {
    _bandMoving = null;
    _finishTheDrag(
      onMoveFinished: onMoveFinished,
      releaseGrip: () => widget.callbacks.onGripReleased?.call(_rowAddress),
    );
  }

  void _cancelDrag() =>
      _finishDrag(_bandMoving?.onMoveCancel ?? widget.callbacks.onMoveCancel);

  @override
  void dispose() {
    final callbacks = widget.callbacks;
    final row = _rowAddress;
    _retireTheDrag(
      onMoveEnd: _bandMoving?.onMoveEnd ?? callbacks.onMoveEnd,
      releaseGrip: () => callbacks.onGripReleased?.call(row),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activate = widget.callbacks.onActivateAt;
    return Positioned.fill(
      key: ValueKey<String>(
        'timeline-lane-range-layer-${widget.layer.id}-${widget.laneId}',
      ),
      // 🚨C6 (2026-08-17): STANDING rides the CELLS' own press region — the
      // shared [InstantTapRegion] with the shared device gate, exactly as
      // `timelineRowCellsPaintArea` mounts it. It used to be a
      // GestureDetector tap, which fires only on a settled RELEASE — so a
      // range drag on an fx header/member selected without ever standing,
      // while every cells row stood first and then ranged (「일반 행은
      // 해당 인덱스에 서고 → 범위」). Pen/mouse stand on the DOWN now, a
      // finger on its settled release, and whether the press CLEARS is
      // still the session's one question (`standOnRow`'s T10 guard), so a
      // press inside the lane selection stands without wiping the move it
      // is starting.
      // I-188: held or right-clicked, the frame's press menu — after the
      // tap's own pick, so it stands where a tap would.
      child: PressMenuRegion(
        buttonAt: _frameAt,
        onMenu: (menuContext, held) =>
            PressMenuScope.maybeOf(menuContext)?.frame(
              menuContext,
              held,
              pick: () => widget.callbacks.onTapAt(
                widget.layer.id,
                widget.laneId,
                _frameAt(held.at),
              ),
            ) ??
            false,
        child: InstantTapRegion(
          behavior: HitTestBehavior.translucent,
          pressSeeksFor: AppInput.timelineCellPressSeeks,
          // The frame block's activation law, RECORD half: which cell of THIS
          // lane the press hit — the recogniser reports only the second tap.
          onPressDown: timelineCellDoubleTapRecord(
            row: _rowAddress,
            cells: _cells,
          ),
          onTap: (localPosition) => widget.callbacks.onTapAt(
            widget.layer.id,
            widget.laneId,
            _frameAt(localPosition),
          ),
          // 🗣️I-182: a SHIFT press selects from where the surface stands, in
          // place of the pick, and its release clears nothing.
          onShiftTap: widget.callbacks.shiftFrom == null ? null : _shiftPress,
          // H18's clear (below) rides the cells' own release rule now —
          // [InstantTapRegion.onSettledTap], exactly as
          // `timelineRowCellsPaintArea` mounts it — so the double tap can sit
          // where the tap-up did.
          //
          // 🗣️유저 2026-08-12: 「선택된 내 물건 클릭해도 사라지도록」 — and a
          // band that holds this lane is clicked by a click on it: its clear
          // goes with the lane selection's, as the cells' tap clears it.
          // ↩️The lane cleared its own selection alone, so a click inside a
          // band over a row and its lanes left the band standing (🧪10-25).
          onSettledTap: (_) {
            widget.callbacks.band?.onTapClear(_rowAddress);
            widget.callbacks.onTapClear();
          },
          // 🚨H18 (유저 2026-08-22): 「**fx헤더,멤버행의 선택범위 규칙이 다름.**
          // 일반 프레임셀은 클릭한다고 선택범위 작동 안하는데 fx헤더,멤버행은
          // 클릭한다고 선택범위 작동하는거같음. **또 몇번째인지 모를정도의 통일
          // 안한흔적**」
          //
          // ⛔THE CELLS FAMILY HAD THIS RULE AND THIS ONE DID NOT. Both layers
          // published the ANCHOR span the moment the eager pan started, and
          // the cells layer cleared it on the RELEASE when the press turned
          // out to be a tap (`TimelineFrameRangeCallbacks.onTapClear`, T10:
          // 「클릭하고 떼면 뭐든 비우게」). The lane band never got that half,
          // so every click left a one-cell band behind: the same gesture, two
          // grammars, decided by whether you happened to press an fx row.
          // (F-316: neither shows a band before its first step now —
          // [_selectHeadStepped].)
          //
          // A real drag never settles into a tap, so select drags are
          // untouched; a press INSIDE the selection is the MOVE's (see
          // `_startDrag`), and its tap clears here exactly as the cells' does.
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            // …and its ACTIVATION half, on the same gate.
            onDoubleTapDown: activate == null
                ? null
                : timelineCellDoubleTapActivation(
                    row: _rowAddress,
                    cells: _cells,
                    onActivate: (frame) =>
                        activate(widget.layer.id, widget.laneId, frame),
                  ),
            onDoubleTap: activate == null ? null : () {},
            child: TimelineEditPan(
              debugOwner: this,
              firstStepAt: _firstStepAt,
              draggedAStep: () => _dragStepped,
              onStart: (details) =>
                  _startDrag(details.localPosition, kind: details.kind),
              onUpdate: _updateDrag,
              onEnd: _endDrag,
              onCancel: _cancelDrag,
            ),
          ),
        ),
      ),
    );
  }
}

/// A range drag's FIRST STEP ([EagerPanGestureRecognizer.firstStepAt]) — the
/// question both range layers ask, answered once (F-238). Each layer says
/// where a press lands and how big its cells are; this says when the drag
/// has begun.
///
/// And the drag's steps after it, its end and its retiring — the same
/// algorithm both layers spelled out once each (card
/// near-miss-copies-in-the-timeline-and-conte, 2026-12-04: `_updateDrag`
/// 81%, `_beginShiftSelect` 91%, `_finishDrag` 78%, `dispose` 92% alike).
/// What a layer keeps is whom it tells: a cells row speaks in row
/// addresses, a lane row in its layer and lane, and a lane's band moves as
/// a band of its own.
mixin _RangeDragFirstStep {
  Axis get _dragAxis;

  /// A cell's extent along the frame axis.
  double get _dragCellExtent;

  /// The row's extent across it.
  double get _dragRowExtent;

  /// Where a pointer [crossOffset] from the pressed row's top stands, in
  /// rows from that top as they are drawn
  /// ([TimelineRangeGestureCallbacks.pointerRowsAt]).
  double _pointerRowsAt(double crossOffset);

  /// D42: what the edge auto-pan has scrolled since the press, per axis.
  /// SELECT is position-based and `localPosition` rides the pointer-down
  /// hit-test transform — it does not see content scrolled after the down,
  /// so the applied deltas are ADDED to it before the frame/cross reads.
  /// Plain fields, no setState: neither layer has anything to lay out or
  /// paint.
  double _scrolledMain = 0;
  double _scrolledCross = 0;

  /// What the travel across the rows is moved by to stand on the row a
  /// section pin's freeze shows under the pointer ([frozenRowsTravelFix]),
  /// as of the drag's last step.
  double _crossFix = 0;

  int _frameAt(Offset localPosition);

  bool _pressedInSelection(int frame);

  /// What the drag in flight is: a SELECT, a MOVE, or none between drags.
  _RangeDragMode _mode = _RangeDragMode.none;

  /// The frame a SELECT's span runs from.
  int _anchorIndex = 0;

  /// The row a SELECT's span runs from: the one it was pressed on, or a
  /// Shift press's — the row the surface stands on
  /// ([TimelineRangeGestureCallbacks.shiftFrom]).
  late TimelineRowAddress _selectFrom;

  /// The pointer's cross-axis offset from THIS row's top (Excel cross-row
  /// select): it may run past the row's own bounds during the pan, which
  /// is the whole point — a negative value is above this row.
  ///
  /// Raw pixels, not a row count: dividing by this row's height would
  /// assume every other row matches it (R9 #25, and the storyboard rail is
  /// exactly where that fails).
  double _crossOffsetAt(Offset localPosition) =>
      partAcross(_dragAxis, localPosition);

  /// A SELECT pressed at [pressedAt], its span running from [frame] on
  /// [row]. Its band waits for its first step ([_selectHeadStepped]).
  void _beginSelect(int frame, TimelineRowAddress row, Offset pressedAt) {
    _mode = _RangeDragMode.select;
    _anchorIndex = frame;
    _selectFrom = row;
    _beginSelectSteps(pressedAt);
  }

  /// A Shift press's SELECT (🗣️I-182), held into a drag: from where the
  /// surface stands ([shiftFrom]) — answered, or null with nowhere stood,
  /// nobody's. Its press already made the selection, so it is no tap
  /// ([_dragStepped]).
  RangeShiftFrom? _beginShiftSelectSteps(
    RangeShiftFrom? Function() shiftFrom,
    Offset pressedAt,
  ) {
    _dragStepped = true;
    final from = shiftFrom();
    if (from != null) {
      _beginSelect(from.frame, from.row, pressedAt);
    }
    return from;
  }

  /// A step of the drag in flight, [details] its pointer's. D42: reaching a
  /// viewport edge auto-pans on BOTH axes — the row drag's own convention
  /// (per pointer move, no timer) — and what was scrolled joins the travel,
  /// or the drag freezes the moment the view starts moving under the
  /// pointer. Then a SELECT's head, handed to [select] from its first step
  /// on ([_selectHeadStepped]), or a MOVE's step, [move]'s.
  void _stepTheDrag(
    BuildContext context,
    DragUpdateDetails details, {
    required void Function(int head, double cross) select,
    required VoidCallback move,
  }) {
    if (_mode == _RangeDragMode.none) {
      return;
    }
    _scrolledMain += edgeAutoPanApply(
      context: context,
      update: details,
      axis: _dragAxis,
    );
    _scrolledCross += edgeAutoPanApply(
      context: context,
      update: details,
      axis: flipAxis(_dragAxis),
    );
    _crossFix = frozenRowsTravelFix(
      context,
      global: details.globalPosition,
      scrolled: _scrolledCross,
    );
    switch (_mode) {
      case _RangeDragMode.none:
        return;
      case _RangeDragMode.select:
        final local =
            details.localPosition +
            offsetAlong(
              _dragAxis,
              along: _scrolledMain,
              across: _scrolledCross,
            );
        final head = _frameAt(local);
        final cross = _crossOffsetAt(local) + _crossFix;
        if (_selectHeadStepped(
          _anchorIndex,
          head,
          cross,
          details.localPosition,
        )) {
          select(head, cross);
        }
      case _RangeDragMode.move:
        move();
    }
  }

  /// ⛔END AND CANCEL DIFFER BY ONE CALLBACK, [onMoveFinished]. Both leave
  /// the mode first — a listener that rebuilds must not see a mode the drag
  /// has left — and both hand the grip back ([releaseGrip]).
  void _finishTheDrag({
    required VoidCallback onMoveFinished,
    required VoidCallback releaseGrip,
  }) {
    final mode = _mode;
    _mode = _RangeDragMode.none;
    _dragStepped = false;
    reportRangeDragFinished(
      dragging: mode != _RangeDragMode.none,
      moving: mode == _RangeDragMode.move,
      onMoveFinished: onMoveFinished,
      releaseGrip: releaseGrip,
    );
  }

  /// The layer unmounting mid-drag: the drag retired by the shared law
  /// ([retireRangeDragOnUnmount]).
  void _retireTheDrag({
    required VoidCallback onMoveEnd,
    required VoidCallback releaseGrip,
  }) => retireRangeDragOnUnmount(
    dragging: _mode != _RangeDragMode.none,
    moving: _mode == _RangeDragMode.move,
    onMoveEnd: onMoveEnd,
    releaseGrip: releaseGrip,
  );

  /// Whether the drag this layer is carrying has CHANGED anything: moved
  /// what it carries off its seat, or taken its head off the cell it was
  /// pressed on — or would have, on a row that is no grip
  /// ([TimelineRangeGestureCallbacks.rowHolds]). What the pan tells the
  /// taps that share its pointer
  /// (`EagerPanGestureRecognizer.draggedAStep`) — a release inside a tap's
  /// slop is no tap once this is so (F-238 made a one-frame move that
  /// short). Let go with the drag.
  bool _dragStepped = false;

  /// Where a SELECT was pressed: what its travel is measured from.
  Offset _selectPressedAt = Offset.zero;

  /// A SELECT starts from where it was pressed.
  void _beginSelectSteps(Offset pressedAt) => _selectPressedAt = pressedAt;

  /// A SELECT whose head stands on [head], [cross] across its row, with the
  /// pointer at [at]: stepped once that is not the cell it was pressed on
  /// ([anchor], this row), or once the pointer has travelled farther than a
  /// tap may ([InstantTapRegion.travelSlop]) — and shown from that step on,
  /// never before it. [at] is where the hand is, as a tap measures it: what
  /// the edge auto-pan scrolls under a still pointer is no travel of it.
  ///
  /// 🗣️F-316 (유저 2026-10-08): 「어느정도 움직여서 선택범위 ui
  /// 작동했는데 취소될때가 많음 … 작동하면 작동하도록」. ↩️The band was
  /// shown as soon as the pan won — a mouse's at one pixel, a pen's at 18px
  /// of tremble — while the release asked this step whether the press had
  /// been a tap, and a tap clears (T10, H24): what had been shown went. One
  /// question answers both now — a press that has not stepped shows
  /// nothing, and one that has is no tap.
  ///
  /// 🗣️F-468 (유저 2026-10-25): 「레이어행이 커서가 위치 이동한 기준으로 한
  /// 행만 선택범위로 선택가능하듯이 프레임블록도 1코마만 선택 가능하게」. A
  /// hand that has travelled as far as no tap does has swept the pressed
  /// cell, which is a band of one koma; a wobble short of that is still the
  /// click it was (H24). ↩️Only the step off the pressed cell counted, so
  /// one koma took two steps: out to the next cell and back.
  bool _selectHeadStepped(int anchor, int head, double cross, Offset at) {
    if (head != anchor ||
        cross < 0 ||
        cross >= _dragRowExtent ||
        (at - _selectPressedAt).distance > InstantTapRegion.travelSlop) {
      _dragStepped = true;
    }
    return _dragStepped;
  }

  /// A MOVE now [frames] and [rows] from where it began: stepped once
  /// either is not zero — and still a drag if it comes back.
  void _noteMoveSteps(int frames, int rows) {
    if (frames != 0 || rows != 0) {
      _dragStepped = true;
    }
  }

  /// A MOVE's travel since the press, along the frames and across the
  /// rows, and the step it last reported.
  double _mainDelta = 0;
  double _crossDelta = 0;
  int _lastFrames = 0;
  int _lastRows = 0;

  /// Where a MOVE was pressed across its row, from the row's top.
  double _movePressedCross = 0;

  /// A MOVE starts from where it was pressed, [pressedCross] across its row.
  void _beginMoveSteps(double pressedCross) {
    _mainDelta = 0;
    _crossDelta = 0;
    _lastFrames = 0;
    _lastRows = 0;
    _movePressedCross = pressedCross;
  }

  /// A MOVE step: [details] joined to the travel since the press and to
  /// what the edge auto-pan has scrolled ([_scrolledMain], [_scrolledCross]),
  /// handed to [onStep] as the frames and rows the move now stands from
  /// where it began — when either changed. Without [acrossRows] its rows
  /// stay 0: a lane selection's keys go along their own lane alone.
  ///
  /// The deltas accumulate, so only THIS step's applied pan joins —
  /// `details.delta` is stated in the global frame and never sees the
  /// content move; the scrolls were just incremented by exactly this step's
  /// application.
  void _moveStep(
    DragUpdateDetails details, {
    required bool acrossRows,
    required void Function(int frames, int rows) onStep,
  }) {
    _mainDelta += partAlong(_dragAxis, details.delta);
    _crossDelta += partAcross(_dragAxis, details.delta);
    final frames = commaDragFrameDelta(
      accumulatedDelta: _mainDelta + _scrolledMain,
      frameCellExtent: _dragCellExtent,
    );
    // R27 #12: the row axis has a deadband — a horizontal sweep's wobble
    // must not hand the step to the row-change path. Counted in the rows as
    // drawn (R9 #25), so for rows of one height it is the pixels over it.
    final rows = acrossRows
        ? timelineRowStepDelta(
            accumulatedDelta:
                _pointerRowsAt(
                  _movePressedCross + _crossDelta + _scrolledCross + _crossFix,
                ) -
                _pointerRowsAt(_movePressedCross),
            rowExtent: 1,
          )
        : 0;
    _noteMoveSteps(frames, rows);
    if (frames == _lastFrames && rows == _lastRows) {
      return;
    }
    _lastFrames = frames;
    _lastRows = rows;
    onStep(frames, rows);
  }

  /// Whether a press at [down], now at [now], has stepped. A press inside the
  /// selection steps when the block would leave its seat, by the nearest-cell
  /// step every frame drag reads ([commaDragFrameDelta]); any other press
  /// when the pointer has left the cell it pressed — along the frame axis, or
  /// off its row across it (F-138-Q1 「누른 상자 벗어나면 시작」).
  ///
  /// ⛔A move's ROW step is not asked: its deadband is three quarters of a
  /// row ([timelineRowStepDelta]), which on any row 24px or taller lies past
  /// the 18px hit slop — the slop comes first there.
  bool _firstStepAt(Offset down, Offset now) {
    final pressed = _frameAt(down);
    if (_pressedInSelection(pressed)) {
      final travel = now - down;
      return commaDragFrameDelta(
            accumulatedDelta: partAlong(_dragAxis, travel),
            frameCellExtent: _dragCellExtent,
          ) !=
          0;
    }
    final crossNow = partAcross(_dragAxis, now);
    return _frameAt(now) != pressed ||
        crossNow < 0 ||
        crossNow >= _dragRowExtent;
  }
}
