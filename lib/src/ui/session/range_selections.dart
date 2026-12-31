import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/attached_layer_resolve.dart' show isSyncedAttachedLayer;
import '../../models/conte_group.dart' show conteSeatOf;
import '../../models/held_blocks.dart'
    show FrameSpan, HeldBand, HeldRun, heldRunOn, heldSpanOn, keptSpanOn;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/range_snap.dart';
import '../../models/timeline_selection_kind.dart';
import '../../models/timeline_frame_range.dart';
import '../../models/timeline_repeat.dart'
    show gluedRunAt, gluedRunsByBlockStart;
import '../../models/timeline_row_address.dart';
import '../../models/working_panel.dart';
import '../../models/track_projection_row.dart'
    show projectionRowIdOf, projectionRowUnder;
import '../../models/track_conte_row.dart' show trackConteRowOf;
import '../../models/track_frame_range.dart';
import '../../models/track_id.dart';
import '../../models/track_transform_lane_carrier.dart';
import '../storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf, conteRowPieces, projectedLayerInHand;
import '../timeline/timeline_row_span_resolver.dart'
    show resolveSelectionSpanOverAddresses;
import '../timeline/timeline_section_policy.dart';
import 'playback_rig.dart';
import 'project_settings.dart';
import 'row_spans.dart';
import 'row_written_by_id.dart';
import 'session_roles.dart';
import 'track_se_display.dart';

/// A row of a live band as its verbs read it: the row's layer, with the
/// band's frames on it in that layer's own keys.
typedef BandRow = ({Layer layer, int start, int endExclusive});

/// The timeline's selections as a press found them, and how many had begun
/// ([RangeSelections.holdSelections]).
typedef HeldSelections = ({
  int begun,
  TimelineFrameRangeSelection? cells,
  TimelineLaneSelection? lanes,
  TrackFrameRangeSelection? track,
  List<SelectableRowAddress> rows,
});

/// The RANGE SELECTIONS — the frame, track and lane range sweeps, what a
/// selection spans, which block starts it names, standing inside it,
/// claiming, revealing and clearing it, and the interaction holds — as
/// their own object. The selections themselves stay on the session: the
/// UI reads them.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: one field of its own and thirty
/// session members touched; the rest reads it in six places (the cell and
/// comma verbs asking what is selected). It names the roles it needs
/// in its constructor.
class RangeSelections {
  RangeSelections({
    required ProjectAccess project,
    required SelectionAccess selection,
    required RetimeLaw retime,
    required ProjectSettings projectSettings,
    required TimelineRowAddress Function() currentRow,
    required PlaybackRig playbackRig,
    required TrackSeDisplay trackSe,
    required RowSpans rowSpans,
    required bool Function(SelectableRowAddress row) rowIsSelected,
    required void Function(TrackId trackId) selectTrackRow,
    required void Function(LayerId layerId) selectLayer,
    required void Function(TimelineRowAddress row, {WorkingPanel panel})
    standOnRow,
  }) : _project = project,
       _selection = selection,
       _retime = retime,
       _projectSettings = projectSettings,
       _currentRow = currentRow,
       _playbackRig = playbackRig,
       _trackSe = trackSe,
       _rowSpans = rowSpans,
       _rowIsSelected = rowIsSelected,
       _selectTrackRow = selectTrackRow,
       _selectLayer = selectLayer,
       _standOnRow = standOnRow;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final RetimeLaw _retime;
  final ProjectSettings _projectSettings;

  /// The row the user stands on — `Standing.currentRow`, asked when needed.
  final TimelineRowAddress Function() _currentRow;
  final PlaybackRig _playbackRig;
  final TrackSeDisplay _trackSe;
  final RowSpans _rowSpans;

  /// The four doors onto where the user stands that the selections pass
  /// through — the row selection's question and the session's standing
  /// doors (which settle the last edit before they move you, I-41).
  ///
  /// ⚠️Taken as CLOSURES, not as the `Standing` and `RowSelection` they end
  /// in: both of those hold this object, so naming either here would close a
  /// construction cycle — the ninth family's cure for a cycle edge
  /// (ARCH-session-state, the fourteenth family; they were asked through
  /// `SessionInternals` before).
  final bool Function(SelectableRowAddress row) _rowIsSelected;
  final void Function(TrackId trackId) _selectTrackRow;
  final void Function(LayerId layerId) _selectLayer;
  final void Function(TimelineRowAddress row, {WorkingPanel panel})
  _standOnRow;

  /// 🚨T10 — whether standing on ([row], [frameIndex]) lands INSIDE whatever
  /// is currently selected.
  ///
  /// The one question `Standing.standOnRow` asks before it clears. 유저 확정
  /// 2026-08-14: 「탭다운 하면 **먼저 기존 선택된거 삭제**하게 하면, 바꾸면
  /// 선택삭제고 거기서 이동하면 선택 새로 추가니까 문제없을거같은데」 — a
  /// press clears when it moves you somewhere else, and holds when it is the
  /// beginning of a MOVE of what is already selected.
  ///
  /// ★Asked HERE rather than threaded in from each surface. Handing every
  /// surface the same predicate and trusting each to use it is the shape T5
  /// and T13 spent a round deleting from the selection model — the next
  /// surface forgets, and the bug is invisible until someone drags on it.
  ///
  /// ★Every KIND is asked, and 「선택한 상태라는건 한 종류만 존재하도록」
  /// means at most one can answer yes anyway. A kind added later joins by
  /// being named here, exactly like [claimSelection]'s switch.
  ///
  /// ⚠️A null [frameIndex] means "no cell is in question", so only the ROW
  /// selection can answer. `Standing.standOnRow` does not pass null — it substitutes
  /// the playhead, because standing on a row without naming a frame IS
  /// standing there at the playhead.
  bool standingInsideSelection(
    SelectableRowAddress row, [
    int? frameIndex,
    bool frameIsGlobal = false,
  ]) {
    if (_rowIsSelected(row)) {
      return true;
    }
    // A line of the layer panel has no cells of its own.
    if (row is! TimelineRowAddress) {
      return false;
    }
    final cells = _selection.frameRangeSelection.value;
    if (cells != null &&
        frameIndex != null &&
        !frameIsGlobal &&
        cells.coversRow(row) &&
        frameIndex >= cells.startIndex &&
        frameIndex < cells.endIndexExclusive) {
      return true;
    }
    // ⚠️A lane selection has no `coversRow` — it names its rows by LANE
    // (`coversLane`), which is why this arm reads differently from the one
    // above rather than sharing it.
    //
    // C6 (2026-08-17): asked on the AXIS the span lives on. A track-SE
    // row's lane span is stored GLOBAL ([updateLaneRangeSelectionDrag]'s
    // own translation), while the cut panel presses in window frames — so
    // a window frame converts exactly as the drag's did, or a press inside
    // the very selection it made reads as outside and the standing clear
    // (now on the DOWN) would wipe the move it was starting.
    final lanes = _selection.laneRangeSelection.value;
    if (lanes != null && frameIndex != null && row is LaneRowAddress) {
      final laneAxisFrame = frameIsGlobal
          ? frameIndex
          : frameIndex + _project.rowAxisOffset(row.layerId);
      if (lanes.coversLane(row.layerId, row.laneId) &&
          laneAxisFrame >= lanes.startIndex &&
          laneAxisFrame < lanes.endIndexExclusive) {
        return true;
      }
    }
    // The TRACK-axis selection (the storyboard's rows) answers for the
    // global-frame callers the same way the cut-local ones answer above.
    final trackSpan = _selection.trackFrameRangeSelection.value;
    if (trackSpan != null &&
        frameIndex != null &&
        frameIsGlobal &&
        trackSpan.coversRow(row) &&
        frameIndex >= trackSpan.startFrame &&
        frameIndex < trackSpan.endFrameExclusive) {
      return true;
    }
    return false;
  }

  /// Lets the live band go when it does not hold the row a stand lands on
  /// (`Standing`); whether it did. A band lives on the rows it covers, the
  /// cut's and the conte panel's over the track alike, each asked of its
  /// own: the cut's of the timeline's row [cutRow], the track's of
  /// [stoodOn] — the row stood on in the panel worked in, a cut's row by
  /// the one the rail draws it on ([_trackBandHolds]).
  ///
  /// 🗣️a-stand-outside-the-conte-band-keeps-it-Q1 (유저 2026-12-04 「접기와
  /// 숨김은 두 띠 다 풀기」): a fold that swallows the row stood on and a
  /// hidden row's stand-in let both go as a press outside them does.
  /// ↩️The cut's band alone: the conte panel's stayed up past a stand on a
  /// row outside it.
  /// ↩️Both were asked of [stoodOn] (12-04, the same day): a press on the
  /// conte panel's camera row asked the cut's band of the rail's row, which
  /// no cut's band covers, and let it go under the drag that would carry
  /// it.
  bool letTheBandGoOff({
    required TimelineRowAddress cutRow,
    required TimelineRowAddress stoodOn,
  }) {
    if (_selection.frameRangeSelection.value case final cells?
        when !cells.coversRow(cutRow)) {
      clearFrameRangeSelection();
      return true;
    }
    if (_selection.trackFrameRangeSelection.value case final band?
        when !_trackBandHolds(band, stoodOn)) {
      _selection.clearStoryboardCutSelection();
      return true;
    }
    return false;
  }

  /// Whether the track's [band] holds [row]: a row of the storyboard's
  /// rail, or a cut's row by the one the rail draws it on
  /// ([_storyboardRowIdOf]) — a conte row's, the camera's, an S row's own.
  bool _trackBandHolds(
    TrackFrameRangeSelection band,
    TimelineRowAddress row,
  ) => band.coversRow(switch (row) {
    LayerRowAddress(:final layerId) => LayerRowAddress(
      _storyboardRowIdOf(layerId),
    ),
    LaneRowAddress(:final layerId, :final laneId) => LaneRowAddress(
      _storyboardRowIdOf(layerId),
      laneId,
    ),
    TrackRowAddress() => row,
  });

  /// 🚨A CLICK CLEARS (유저 확정 2026-08-12): 「어딘가 클릭하면 사라지도록.
  /// 프레임셀처럼 다른곳 클릭하거나. 다른레이어 클릭하거나. **근데 선택된 내
  /// 물건 클릭해도 사라지도록** 하고싶어. 선택레이어로 ABC선택하고, C 클릭하면
  /// 사라지도록. **프레임셀쪽도 마찬가지**」.
  ///
  /// ★TAP clears, DRAG does not — the whole distinction, and the reason
  /// this hangs off the surfaces' SELECT callbacks rather than off
  /// pointer-down: a press the pan recognizer claims never reaches them, so
  /// a drag starting inside a selection still MOVES it (⑨'s second phase)
  /// while a tap on that same row lets it go.
  ///
  /// Clicking INSIDE the selection clears it too. That is the user's own
  /// call, and it is written out here because it is the surprising half —
  /// the ordinary desktop idiom keeps a selection you click into.
  ///
  /// The four TIMELINE selections — and NOT the marquee on the artwork.
  ///
  /// 🚨F-86 (유저 2026-09-12): 「선택툴 선택한채로 프레임이나 인덱스 이동하면
  /// 사라지는데 **뭘 하든 안사라지도록. 다른 컷 가도**」. Standing on a row
  /// (T10), flipping a column (F-13), a one-frame step and a press of the
  /// ruler (유저 2026-12-01, scrub-lets-the-frame-selection-go) each let
  /// the timeline's selections go, and those laws stand — what they must
  /// not do is reach into the ARTWORK. The marquee is a tool the user is still holding; moving the
  /// playhead is not putting it down.
  ///
  /// 🗣️AND 선택 해제 DOES NOT REACH IN HERE (유저 2026-10-14, I-40): 「선택해제
  /// 버튼/기능은 대상은 오직 선택도구의 선택한것만이야. 프레임이나 레이어
  /// 선택범위 작동한건 대상이아니야」. The button and its key let go of the
  /// marquee alone; a tap on the timeline lets go of these alone.
  ///
  /// ↩️From 08-26 to 10-14 the marquee was a fifth kind here, and one 선택
  /// 해제 let go of all five. That was a session's own answer to 유저
  /// 2026-08-27 「선택해제 타임라인에 중복으로 존재하는거」 — which asked for the
  /// timeline's copy of the button to go, not for the two to become one —
  /// and it made every tap on the timeline let go of the marquee too.
  void clearTimelineSelections() {
    clearFrameRangeSelection();
    clearLaneRangeSelection();
    _selection.clearStoryboardCutSelection();
    _selection.clearRowSelection();
  }

  /// Where on the track the live selection lies, and the rows it covers —
  /// whichever kind swept it: the cut's cells, a lane's keys, the track's
  /// rows (its cuts among them). Null where none has frames: a run of rows
  /// names rows alone.
  ///
  /// 🚨ONE READING of what a selection is on the track, for the run that
  /// plays it (playback-plays-the-selected-range, 유저 2026-12-01: 「선택구간만
  /// 재생 만들자. tvp처럼」) and the take punched into it
  /// (`EditorVoiceRecording._rangeOnLane`) — 「선택이 재생 · 녹음 ·
  /// 스크럽에서 무엇인지가 한 법」 (관제 12-01). ⛔The kinds are not ranked:
  /// one is live at a time ([claimSelection]).
  SelectionOnTrack? onTrack() {
    final mediaStart = _project.activeCutMediaStartFrame;
    if (_selection.trackFrameRangeSelection.value case final rows?) {
      return (
        span: (start: rows.startFrame, endExclusive: rows.endFrameExclusive),
        covers: rows.coversRow,
      );
    }
    if (_selection.frameRangeSelection.value case final cells?) {
      return (
        span: (
          start: cells.startIndex + mediaStart,
          endExclusive: cells.endIndexExclusive + mediaStart,
        ),
        covers: cells.coversRow,
      );
    }
    if (_selection.laneRangeSelection.value case final lanes?) {
      // A lane's keys are on its row's axis ([ProjectAccess.rowAxisOffset]):
      // the track's for a track's lane, the cut's for a cut's.
      final shift = mediaStart - _project.rowAxisOffset(lanes.layerId);
      return (
        span: (
          start: lanes.startIndex + shift,
          endExclusive: lanes.endIndexExclusive + shift,
        ),
        covers: (row) =>
            row is LaneRowAddress && lanes.coversLane(row.layerId, row.laneId),
      );
    }
    return null;
  }

  /// 🚨THE ONE-SELECTION LAW (유저 확정 2026-08-12): 「선택범위는 하나만
  /// 작동하도록. 프레임셀 선택범위 작동시키고 레이어쪽 선택범위 작동하면
  /// 기존 프레임셀쪽 사라지게. 반대도 마찬가지 (…) 즉 **선택한 상태라는건
  /// 한 종류만 존재하도록**」.
  ///
  /// Whichever selection is STARTING, the others go.
  ///
  /// The rule already existed in pieces — the track axis cleared the
  /// cut-local one, cells and lanes cleared each other — each stated at its
  /// own call site with its own words. Three kinds is where pairwise still
  /// reads; ⑨ made a fourth, and n² sentences is where it stops. Written
  /// once, a fifth kind joins by being named in this switch.
  void claimSelection(TimelineSelectionKind kind) {
    _selectionsBegun += 1;
    if (kind != TimelineSelectionKind.cells) {
      clearFrameRangeSelection();
    }
    if (kind != TimelineSelectionKind.lanes) {
      clearLaneRangeSelection();
    }
    if (kind != TimelineSelectionKind.cuts) {
      _selection.clearStoryboardCutSelection();
    }
    if (kind != TimelineSelectionKind.rows) {
      _selection.clearRowSelection();
    }
    if (kind != TimelineSelectionKind.mediaPool) {
      _selection.clearMediaPoolPicks();
    }
  }

  var _selectionsBegun = 0;

  /// The timeline's selections as they stand, and how many have begun
  /// ([claimSelection]) — what a press menu takes round its press, for
  /// [letGoWhatThePressMade] as it closes.
  HeldSelections holdSelections() => (
    begun: _selectionsBegun,
    cells: _selection.frameRangeSelection.value,
    lanes: _selection.laneRangeSelection.value,
    track: _selection.trackFrameRangeSelection.value,
    rows: _selection.rowSelection.value,
  );

  /// The selections as the press [pointer] found them, standing again
  /// where its down let them go ([noteFoundBy]): a press that opens a menu
  /// was the menu's, not a selection's — what it picks it picks from what
  /// it found, as a right-click, whose down lets nothing go.
  ///
  /// ↩️Till 12-15 a pen held on a block opened its menu on what its down
  /// left: rows picked and a block on one of them held, the menu stood
  /// with none, where the mouse's stood with them all (검증/서피스 12-15,
  /// the F-676 card) — they came back only as it closed.
  HeldSelections standAsFoundBy(int pointer) {
    if (_foundOnDown case (pointer: final down, :final found)
        when down == pointer) {
      _putBack(found);
      return found;
    }
    return holdSelections();
  }

  /// Notes the selections as they stand for the press [pointer], whose
  /// down is about to let them go (`PressMenus.downLetsGo`).
  void noteFoundBy(int pointer) =>
      _foundOnDown = (pointer: pointer, found: holdSelections());
  ({int pointer, HeldSelections found})? _foundOnDown;

  /// What a press menu does to the selections as it closes (🗣️I-188-Q7,
  /// 유저 2026-12-03: 「모든 우클릭 메뉴에 같은 규칙으로」): where its PRESS
  /// changed them — [before] to [made] — and none has begun since, they
  /// stand again as the press found them.
  ///
  /// 🗣️F-676 (유저 2026-12-09): 「우클릭 시 앱이 만든 선택범위만
  /// 지우도록. 즉 유저가 레이어 여러개 선택하고 우클릭하고 끝나면 선택범위
  /// 안사라지게. 규칙만 단순하게 법 단순하게해서 해결」 — a press inside a
  /// selection keeps it: it is the user's, and stays; one the press made
  /// goes, and the user's it let go comes back.
  /// ↩️Till F-676 the close let go every selection, the one its press kept
  /// as well. ↩️Till 12-15 it let go the one its press began, and nothing
  /// came back: a press outside a selection lets it go
  /// ([claimSelection], `Standing.standOnRow`), so a block right-clicked
  /// on rows the user had picked left none as its menu closed (검증/서피스
  /// 12-15, the F-676 card).
  ///
  /// 🗣️F-649 (유저 2026-12-04): 「싱크행의 프레임블록 우클릭하고
  /// 행전체선택하면 작동안함. 프레임알약버튼의 행전체선택은 작동하는데.
  /// 사본인가?」 — one begun since [made] a row of the menu began, and it is
  /// the row's, as the pill's same row leaves it.
  void letGoWhatThePressMade({
    required HeldSelections before,
    required HeldSelections made,
  }) {
    if (made == before || _selectionsBegun != made.begun) {
      return;
    }
    _putBack(before);
  }

  void _putBack(HeldSelections held) => _selection
    ..frameRangeSelection.value = held.cells
    ..laneRangeSelection.value = held.lanes
    ..trackFrameRangeSelection.value = held.track
    ..clearRowSelection()
    ..rowSelection.value = held.rows;

  /// The selection live — one of its four kinds that name rows — goes on
  /// with the rows its own are [now] (`Standing.followPositions`).
  void followRows(RowsNow now) {
    final cells = _selection.frameRangeSelection;
    cells.value = cells.value?.followed(now);
    final lanes = _selection.laneRangeSelection;
    lanes.value = lanes.value?.followed(now);
    final track = _selection.trackFrameRangeSelection;
    track.value = track.value?.followed(now);
    final rows = _selection.rowSelection;
    rows.value = selectionFollowed(rows.value, now) ?? rows.value;
  }

  /// Asks the rails to scroll whatever is selected back into view.
  void revealSelection() => revealSelectionTick.value += 1;

  /// A tick the rails watch to bring the SELECTION back into view (user,
  /// 2026-08-09: walking rows and frames with the arrow keys kept selecting
  /// things that were off screen).
  ///
  /// A tick rather than a value, and a notifier rather than a session
  /// notify: what to reveal is already readable — the current row and the
  /// current frame — so the only thing that has to travel is "now". Every
  /// surface answers it in its own geometry, which is the only way one
  /// signal can serve a rail that runs down, a sheet that runs across, and
  /// a storyboard on a global axis.
  ///
  /// ⚠️Deliberately NOT fired by every selection change. A cell tap already
  /// puts the thing under your finger, and the playhead moves every frame
  /// of playback — revealing on those would yank the view out from under
  /// the hand that put it there. It fires where the selection moves without
  /// the pointer: the arrow keys.
  ///
  /// Held HERE, beside its one writer ([revealSelection]) — the session used
  /// to declare it for this object to reach (ARCH-session-state).
  final ValueNotifier<int> revealSelectionTick = ValueNotifier<int>(0);

  void dispose() => revealSelectionTick.dispose();

  /// A span's real (non-ghost) drawing-block start keys on [layer], in
  /// order. Axis-free on purpose: the caller states the span in whichever
  /// axis its layer is keyed by, which is what lets the cut-local and the
  /// track-global selections share this.
  List<int> selectionBlockStarts(
    Layer layer,
    int startIndex,
    int endIndexExclusive,
  ) => [
    for (final entry in layer.timeline.entries)
      if (entry.key >= startIndex &&
          entry.key < endIndexExclusive &&
          entry.value.isDrawing &&
          !entry.value.ghost)
        entry.key,
  ];

  /// The RUNS a press on a run edge of [layerId]'s run at [blockStartIndex]
  /// acts on, by row, each named by its first block's start: every run the
  /// live band holds a block of, on every row whose runs take the press,
  /// when the pressed run is one of them — the pressed run alone when it is
  /// not, and none on a row that takes no run-edge press.
  ///
  /// 🗣️F-410 (유저 2026-10-19): 「여러 프레임 블록(여러 행이든 뭐든)
  /// 선택됬을때, 여러 레이어 선택하고 버튼 동작하는 규칙 그대로, 선택된 여러
  /// 프레임에 성질 바꾸는거 적용되도록. 프레임추가도.」 — the rows' rule
  /// (`RowSelection.rowsActedOnBy`: inside the selection, all of it; outside,
  /// that one alone), stated in the runs a band names. The run edge's two
  /// buttons, the N/H/R tag and the ＋, both ask this, so how many rows or
  /// runs a band holds never picks the code that answers.
  Map<LayerId, List<int>> runsActedOnBy(LayerId layerId, int blockStartIndex) {
    final press = _runPress(layerId, blockStartIndex);
    if (press == null) {
      return const {};
    }
    return press.inBand
        ? press.band
        : {
            layerId: [press.run],
          };
  }

  /// Whether a press on the run edge of [layerId]'s run at
  /// [blockStartIndex] acts on the live band ([runsActedOnBy]) — the band
  /// an add to its runs holds, to follow them (F-619).
  bool runPressActsOnBand(LayerId layerId, int blockStartIndex) =>
      _runPress(layerId, blockStartIndex)?.inBand ?? false;

  /// The run a press on [layerId]'s run edge at [blockStartIndex] lands
  /// on, the runs the live band holds and whether the pressed one is among
  /// them; null on a row whose runs take no run-edge press.
  ({int run, Map<LayerId, List<int>> band, bool inBand})? _runPress(
    LayerId layerId,
    int blockStartIndex,
  ) {
    final pressed = _project.rangeLayerById(layerId);
    final run = pressed == null || !_takesRunEdges(pressed)
        ? null
        : gluedRunAt(pressed, blockStartIndex);
    if (run == null) {
      return null;
    }
    final band = _runsInBand();
    return (
      run: run.startIndex,
      band: band,
      inBand: band[layerId]?.contains(run.startIndex) ?? false,
    );
  }

  /// The runs the live band holds a block of ([selectionBlockStarts]), by
  /// row, in frame order; a row whose runs take no run-edge press is passed
  /// by.
  Map<LayerId, List<int>> _runsInBand() {
    final band = _selection.frameRangeSelection.value;
    return band == null
        ? const {}
        : _blockStartsIn(
                _cutBandRows(band),
                passesOver: (layer) => !_takesRunEdges(layer),
                keyed: (layer, starts) {
                  final runs = gluedRunsByBlockStart(layer);
                  return [
                    ...{for (final start in starts) ?runs[start]?.startIndex},
                  ]..sort();
                },
              ) ??
              const {};
  }

  /// Whether [layer]'s runs take a run-edge press: its blocks move
  /// ([RetimeLaw.blockMoveEligible]) and it may hold a hold or a repeat
  /// ([LayerKind.acceptsRepeatRegions]) — what each of the two buttons
  /// asked of its own row before a band could reach others.
  ///
  /// Design E: the storyboard row refuses repeat/hold regions outright — a
  /// derived instance would look exactly like a panel while owning no memo
  /// of its own. Copy the frames instead.
  bool _takesRunEdges(Layer layer) =>
      _retime.blockMoveEligible(layer.id) && layer.kind.acceptsRepeatRegions;

  /// Which rows of a live span a retime may touch, in BOTH the forms a
  /// retime needs — the display form it reads timing off and the COMMIT
  /// form it writes back to (UI-R18 #1: SE rows join through the
  /// commit-key seam). A row missing either form is not retimable.
  ///
  /// The comma edge and the frame-axis slide ask this one question; the
  /// delete/comma collector does NOT (it resolves the display form only
  /// and keeps a row whose commit form is null) — see
  /// [selectionBlockStartsByLayer].
  List<({LayerId id, Layer display, Layer commit})> retimableSpanRows(
    TimelineFrameRangeSelection selection,
  ) {
    final rows = <({LayerId id, Layer display, Layer commit})>[];
    for (final id in selection.spanLayerIds) {
      // Rows whose timing is not their own stand down — see
      // [EditorSessionManager.standsDownFromRetime].
      if (_retime.standsDownFromRetime(id)) {
        continue;
      }
      final display = _project.rangeLayerById(id);
      final commit = _project.commitLayerById(id);
      if (display == null || commit == null) {
        continue;
      }
      rows.add((id: id, display: display, commit: commit));
    }
    return rows;
  }

  /// A cut-select drag step stated on the track's GLOBAL FRAME axis — the
  /// timeline's range grammar, cuts as the blocks. Dragging from anywhere
  /// inside one cut to anywhere inside another selects both whole, and a
  /// span that only crosses a gap selects nothing there.
  ///
  /// This is the ONLY cut-select entry point: the storyboard's cut row now
  /// mounts the shared range gesture, which speaks frames, so the ordinal
  /// form it used to need is gone.
  ///
  /// [trackId] names the row the drag is on; omitting it means the selected
  /// track (the panel always knows, the session's own callers rarely do).
  /// [anchorRow] is the row the span runs from where it is not the cut row —
  /// a Shift press's, from the row the panel stands on (🗣️I-182).
  void updateStoryboardCutSelectionByFrame({
    required int anchorGlobalFrame,
    required int headGlobalFrame,
    TrackId? trackId,
    TimelineRowAddress? anchorRow,
    List<TimelineRowAddress> spanRows = const [],
  }) {
    final row = trackId ?? _selection.selectedTrackId;
    updateTrackRangeSelection(
      trackId: row,
      anchorRow: anchorRow ?? TrackRowAddress(row),
      anchorGlobalFrame: anchorGlobalFrame,
      headGlobalFrame: headGlobalFrame,
      spanRows: spanRows,
    );
  }

  /// THE track-axis select-drag step, whichever storyboard row started it.
  ///
  /// The span snaps against EVERY row it covers at once (the union snap):
  /// reaching a cut row expands the range to whole cuts, reaching an SE row
  /// expands it to whole sounds, and a drag across both gets the union —
  /// which is what makes "the selection covers these rows" a single fact
  /// rather than one per row.
  void updateTrackRangeSelection({
    required TrackId trackId,
    required TimelineRowAddress anchorRow,
    required int anchorGlobalFrame,
    required int headGlobalFrame,
    List<TimelineRowAddress> spanRows = const [],
  }) {
    // The span IS the display slice the panel handed over — every drag the
    // rail makes, from a lane (C②) or from a row's cells (H20), lane rows
    // included — and none is the anchor alone. ↩️R9 #25: the panel handed
    // a head ADDRESS (a row DELTA before that, which mis-counted every row
    // of a different size — "V행에서 위로 끌면 S1에서 막힘") and the span
    // was cut here off a rail list of the model's own, which can name no
    // lane: a sweep into S1's lanes held S1 alone.
    final spanned = spanRows.isNotEmpty ? spanRows : [anchorRow];

    final axis = _projectSettings.axisForTrack(trackId);
    final lanes = <RangeBlock? Function(int)>[
      for (final row in spanned) ..._rowSpans.trackRowSnapLanes(row, axis),
    ];
    // 🚨No `lanes.isEmpty ? null` short-circuit. A span made only of LANE
    // rows has no block lane to snap against — the lane domain's own rule
    // is raw cells — and treating "nothing to snap to" as "nothing to
    // select" made a selection that stayed inside one fx group vanish as
    // it was drawn. [snapSpanToBlocks] with no lanes IS the raw span,
    // which is exactly the right answer here.
    final span = snapSpanToBlocks(
      lanes: lanes,
      anchorIndex: anchorGlobalFrame,
      headIndex: headGlobalFrame,
    );
    // A span that only crosses a GAP still selects: these are frame-block
    // rows like any other, and an empty cell is selectable on every one of
    // them. It simply covers no blocks, so the verbs that act on them find
    // nothing to act on — what an empty selection means everywhere else.
    if (span == null) {
      _selection.trackFrameRangeSelection.value = null;
      return;
    }
    // THE ONE-SELECTION LAW — see [claimSelection].
    claimSelection(TimelineSelectionKind.cuts);
    _selection.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: trackId,
      anchorRow: anchorRow,
      // Single-row drags leave this empty, which is what `spanRows` reads
      // as "the anchor alone" — no caller has to special-case the common
      // case.
      rows: spanned.length > 1 ? spanned : const [],
      startFrame: span.startIndex,
      endFrameExclusive: span.endIndexExclusive,
    );
  }

  /// A select-drag step on a TRACK-OWNED rail row of the storyboard — an SE
  /// lane or the transition row — stated on the track's GLOBAL frame axis.
  ///
  /// The SAME selection the cut row paints — one axis, several rows. It
  /// cannot be the timeline's cut-local selection: the display clone the
  /// timeline shows is WINDOWED to the active cut, so a sound two cuts away
  /// has no cut-local address to be selected by. The snap runs on the
  /// GLOBAL layer, which is also the layer any edit would commit against.
  ///
  /// 🚨The owner lookup asks [_trackSe.isTrackOwnedRailLayerId]'s question, not "is it
  /// an SE row" — that substitution is what left the transition row the one row
  /// of this rail a range drag could not touch (user 2026-08-11:
  /// 「선택범위… 트랜지션레이어만 작동안하니까 공통 규칙 그대로」). Selecting is
  /// reading; what a selection may then CHANGE is each verb's own question.
  void updateTrackRowRangeSelectionByFrame({
    required LayerId layerId,
    required int anchorGlobalFrame,
    required int headGlobalFrame,
    TimelineRowAddress? anchorRow,
    List<TimelineRowAddress> spanRows = const [],
  }) {
    // The anchor row names its own track: gating on the ACTIVE track's row
    // list (and stating the selection on [selectedTrackId]) killed every
    // drag that anchored on an unselected track's row — the rail lookup
    // missed, so a cross-row reach collapsed to the anchor alone.
    final owner = _trackSe.trackOwnedRailOwner(layerId);
    if (owner == null) {
      return;
    }
    // The SAME path the cut row takes — one select-drag step for the rail,
    // not one per row kind. [anchorRow]/[spanRows] are the escalated
    // lane-anchor form (C②): the PANEL hands the sliced span of the rows
    // it drew, exactly as the timeline's grids hand theirs.
    updateTrackRangeSelection(
      trackId: owner.id,
      anchorRow: anchorRow ?? LayerRowAddress(layerId),
      anchorGlobalFrame: anchorGlobalFrame,
      headGlobalFrame: headGlobalFrame,
      spanRows: spanRows,
    );
  }

  /// A lane-band select-drag step (raw cells — lane keys are points, no
  /// block snap). Starting a lane selection clears the cell selection
  /// (mutual exclusion, the F4 rule).
  ///
  /// R26 #3 — the cells' grammar on lane rows: the lane row under the
  /// pointer spans the selection across the layer's lane group in display
  /// order, and the group HEADER as anchor selects every member lane — the
  /// rail slices that span out of the rows it drew and hands it over as
  /// [spanLaneIds]. Starting on ANOTHER layer's lanes activates that layer
  /// (선택하면 액티브 레이어가 바뀜); lanes of the active layer leave it
  /// unchanged — the fx-row selection rides ALONGSIDE the active layer.
  /// [panel] is the panel the drag is on, and it says two things the panel
  /// already decides. WHICH AXIS the surface counted in — the same question
  /// `BlockShift.shiftAnchorFor` asks for the frame-shift verbs: the
  /// storyboard's strips ARE the track's global axis; a cut panel's are its
  /// window, and a track-SE row's span is translated onto the global axis on
  /// the way in, because that is where the selection lives. And what
  /// "activates that layer" means there: on the storyboard it is the rail's
  /// row, never the drawing target (유저 2026-07-27). ↩️It was a flag,
  /// `framesAreGlobal`, which answered only the first — so an S row's lane
  /// dragged on the storyboard made that S row the timeline's drawing target
  /// and handed the flip to the timeline.
  void updateLaneRangeSelectionDrag({
    required LayerId layerId,
    required String laneId,
    required int anchorIndex,
    required int headIndex,
    required List<String> spanLaneIds,
    WorkingPanel panel = WorkingPanel.timeline,
  }) {
    final carrierTrackId = trackIdOfTransformLaneCarrier(layerId);
    if (carrierTrackId != null) {
      // The V track's lanes (R4b): the carrier id routes the selection
      // onto the TRACK's lanes — global frame indexes, no layer to
      // activate. Selecting the row keeps the rail's answer honest,
      // without promoting a cut (the drag is about keys, not cuts).
      if (_project.trackById(carrierTrackId) == null) {
        return;
      }
      _selectTrackRow(carrierTrackId);
    } else {
      if (_project.layerById(layerId) == null) {
        // A REAL track row that just is not the ACTIVE track's (its lane
        // law cannot hold the span here — the pre-existing gate): an
        // escalated track-axis selection this drag painted must not
        // FREEZE on the retreat, so the honest step still drops it (C②
        // review; the same press-drops-selection rule as R5 #12).
        if (_trackSe.trackSeAnywhere(layerId) != null) {
          _selection.clearStoryboardCutSelection();
        }
        return;
      }
      switch (panel) {
        case WorkingPanel.timeline when _selection.activeLayerId != layerId:
          // selectLayer first: it drops the OLD selection (a different
          // layer's), then the fresh span lands for the new active layer.
          _selectLayer(layerId);
        case WorkingPanel.storyboard
            when _selection.storyboardStandingRow.owningLayerId !=
                _storyboardRowIdOf(layerId):
          // The rail's row, the way the V track's lanes above take theirs.
          _standOnRow(
            LayerRowAddress(_storyboardRowIdOf(layerId)),
            panel: WorkingPanel.storyboard,
          );
        case WorkingPanel.timeline || WorkingPanel.storyboard:
          break;
      }
    }
    // THE ONE-SELECTION LAW — see [claimSelection].
    claimSelection(TimelineSelectionKind.lanes);
    final toGlobal = panel == WorkingPanel.storyboard
        ? 0
        : _project.rowAxisOffset(layerId);
    final start = math.max(0, math.min(anchorIndex, headIndex)) + toGlobal;
    final endExclusive = math.max(anchorIndex, headIndex) + 1 + toGlobal;
    if (endExclusive <= start) {
      return;
    }
    // 🚨★★★THE SPAN COMES FROM THE RAIL, NOT FROM A FAMILY.
    //
    // 절대명령 2 (유저, 반복): 「**선택범위는 레이어 불문 자유롭게**. 행의
    // 종류로 막지 않는다」.
    //
    // ⛔This used to try three per-family walks in a `??` chain —
    // `effectLaneSpan`, then `seNameTagLaneSpan`, then `transformLaneSpan`.
    // Each knew only its own order list, so a drag whose ends sat in
    // DIFFERENT groups matched none and collapsed to the anchor alone: the
    // selection stopped at a boundary the user never drew. They were also
    // the same code three times (get an order, index both ends, slice).
    //
    // ⇒ The rail slices the span out of the rows it ACTUALLY DREW
    // ([laneSpanOverDrawnRows]) and hands it here. A collapsed group draws
    // no members so they cannot be swept, and a group opened between two
    // others joins without this method learning its name.
    //
    // 🗣️유저 2026-11-20 (a-folded-base-row-leaves-its-attach-rows-out-of-the-
    // transform-box Q1): 「지금대로 — 레일에 보이는 행만 옮긴다」 — a folded
    // base row draws no attach rows, so a transform box over it lifts its own
    // pictures alone; opened and swept with it, they go along.
    final span = spanLaneIds;
    _selection.laneRangeSelection.value = TimelineLaneSelection(
      layerId: layerId,
      laneId: laneId,
      startIndex: start,
      endIndexExclusive: endExclusive,
      laneIds: span.length <= 1 ? const [] : span,
    );
  }

  /// The row of the storyboard's rail [layerId] is drawn on: the projection
  /// row that shows it, for a layer of the active cut one does (its camera,
  /// a row of its conte group — I-73 ④ⓔ, whose lanes the rail twirls down
  /// under that row), and its own row for every other layer.
  LayerId _storyboardRowIdOf(LayerId layerId) {
    final cut = _project.activeCutOrNull;
    return (cut == null
            ? null
            : projectionRowIdOf(_selection.selectedTrackId, cut, layerId)) ??
        layerId;
  }

  void clearLaneRangeSelection() {
    if (_selection.laneRangeSelection.value != null) {
      _selection.laneRangeSelection.value = null;
    }
  }

  /// Whether [layerId] can take part in a RANGE selection (UI-R20 #2:
  /// cells are cells — EVERY layer row selects, camera and instruction
  /// included; what a selection can DO stays kind-gated at each op's
  /// seam). Attach rows stand down until the ghost-snap rework lets
  /// their all-ghost mirrors join (P3b).
  bool rangeSelectionEligible(LayerId layerId) {
    // EVERY row selects now — synced attach mirrors included (P3b: the
    // ghost snap covers them; their mirror snaps to the base's blocks).
    if (_project.isTrackSeLayerId(layerId)) {
      return _project.trackSeGlobalLayerById(layerId) != null;
    }
    return _project.layerById(layerId) != null;
  }

  /// A range-select drag step: [anchorIndex] is where the drag started,
  /// [headIndex] where the pointer is now (both cut-local cell indices).
  /// Rows that cannot range-edit (attach/camera rows) stay unselectable;
  /// SE rows joined in UI-R18 #1.
  ///
  /// [headLayerId] (UI-R17 #8, Excel-style): the row under the pointer —
  /// the selection spans every ELIGIBLE layer between anchor and head in
  /// display order, and the frame range grows until it covers whole
  /// blocks on every spanned layer.
  ///
  /// 🗣️ONE BAND (유저 2026-10-25, conte-sweep-leaves-the-lanes-out-Q1:
  /// 「띠 하나로 — 레인 선택을 따로 세우지 않는다(타임라인도)」): a drag that
  /// runs from a layer's cells down into its own lanes stops at the hovered
  /// lane — R27 #14's 「A셀부터 오파시티까지만」 — as ONE band whose rows are
  /// what it swept, and each verb answers its rows kind by kind (08-12).
  /// ↩️It stood a lane selection beside the band, from the first transform
  /// lane to the hovered one, and the verbs that read lanes first took that
  /// and left the band's cells: ＋ keyed the lanes and filled no gap, copy
  /// took the keys alone, and auto name had nothing to number.
  ///
  /// 🚨★★★ [spanRows] — what the drag SWEPT, straight off the rail's own row
  /// list ([resolveSelectionSpanOverAddresses]).
  ///
  /// The span used to be re-derived here, out of `cut.layers + seLayers`, and
  /// three kinds of on-screen row are not in that walk: the track-owned
  /// transition clone, lane rows, group headers. So an anchor on one of them
  /// missed and the span collapsed to a single row, while crossing one
  /// stepped over it. ⛔**Do not reintroduce a model walk here.** The surface
  /// that DRAWS the rows is the only thing that knows what is on screen; if
  /// this list is empty the caller had no rows in reach (the storyboard cut
  /// axis), and the anchor row alone is the honest answer.
  void updateFrameRangeSelectionDrag({
    required LayerId layerId,
    required int anchorIndex,
    required int headIndex,
    LayerId? headLayerId,
    List<TimelineRowAddress> spanRows = const [],
  }) {
    if (!rangeSelectionEligible(layerId) ||
        _project.rangeLayerById(layerId) == null) {
      return;
    }
    // THE ONE-SELECTION LAW — see [claimSelection].
    claimSelection(TimelineSelectionKind.cells);
    // The layer half of what was swept, in display order — derived from the
    // rows rather than rebuilt, so the two can never disagree.
    // Deduped in display order: a layer row and its own lane rows are
    // several rows of ONE layer. Asking the ADDRESS which layer it belongs
    // to (rather than testing its type) is what keeps a span that runs
    // cell → lane → lane → cell from losing the rows in the middle.
    //
    // ↩️🚨F-87 (유저 2026-10-18): the address is asked WHOSE BLOCKS the row
    // holds ([TimelineRowAddress.blockLayerId]) — a lane holds its keys,
    // never its layer's blocks. Asked which layer it belongs to, a band over
    // an fx row alone held that layer's frames: the delete took them, and
    // with none it went grey.
    final blockIds = spanRows.isEmpty
        ? _selectionSpanLayerIds(layerId, headLayerId ?? layerId)
        : <LayerId>[
            ...{for (final row in spanRows) ?row.blockLayerId},
          ];
    // Union-snap over those rows alone, from the raw span: no swept row's
    // block is cut. A lane's keys are points — raw cells, the lane domain's
    // own rule — so a span of lanes alone IS the raw span.
    final span = snapSpanToRowsBlocks(
      rows: _blockRowsOf(blockIds),
      anchorIndex: anchorIndex,
      headIndex: headIndex,
    );
    if (span == null) {
      _selection.frameRangeSelection.value = null;
      return;
    }
    final (startIndex: start, endIndexExclusive: end) = span;
    _selection.frameRangeSelection.value = TimelineFrameRangeSelection(
      // The row a single-row flow reads: the drag's own when its blocks were
      // swept, else the first row whose were. A span of lanes alone keeps
      // the drag's — it holds no blocks ([spanLayerIds] is empty).
      layerId: blockIds.isEmpty || blockIds.contains(layerId)
          ? layerId
          : blockIds.first,
      startIndex: start,
      endIndexExclusive: end,
      layerIds: blockIds.length > 1 ? blockIds : const [],
      rows: spanRows,
    );
  }

  /// The display-ordered ELIGIBLE layers between [anchor] and [head]
  /// (inclusive) — the SECTIONED order the grids render (drawing rows,
  /// then the SE section with the track rows, then camera/instruction),
  /// so a cross-row drag spans exactly the rows it visually crosses.
  /// Ineligible rows inside the span are skipped; cross-KIND moves stay
  /// blocked at the move seam (UI-R18 #1 safety).
  List<LayerId> _selectionSpanLayerIds(LayerId anchor, LayerId head) {
    final ordered = sectionedLayerOrder([
      ..._project.activeCutOrNull?.layers ?? const <Layer>[],
      ..._selection.activeTrack.seLayers,
    ]);
    final eligible = [
      for (final layer in ordered)
        if (rangeSelectionEligible(layer.id)) layer.id,
    ];
    final anchorIndex = eligible.indexOf(anchor);
    final headIndex = eligible.indexOf(head);
    if (anchorIndex == -1 || headIndex == -1) {
      return [anchor];
    }
    final low = math.min(anchorIndex, headIndex);
    final high = math.max(anchorIndex, headIndex);
    return eligible.sublist(low, high + 1);
  }

  void clearFrameRangeSelection() {
    if (_selection.frameRangeSelection.value != null) {
      _selection.frameRangeSelection.value = null;
    }
  }

  /// THE selection resolved to real block starts per layer, in COMMIT
  /// keys; null when neither selection holds real blocks anywhere.
  ///
  /// Whichever axis the live selection is in: the cut-local one maps its
  /// display starts onto the global axis for track-SE rows (UI-R18 #1),
  /// the track-global one is already stated in commit keys. The two are
  /// mutually exclusive, so at most one answers.
  ///
  /// THE COMMA's form: a row whose timing is not its own is passed over
  /// ([cutRowWithTimingOfItsOwn]) — the answer the cursor's half of the
  /// press reads too.
  Map<LayerId, List<int>>? selectionBlockStartsByLayer() =>
      _bandBlockStartsByLayer(passesOver: _ownsNoTiming);

  /// [layerId]'s row in the cut, when its blocks are its own to give a
  /// length: a SYNCED attach row owns no timing (a free one retimes like
  /// any row), and an image row's one cel is pinned by the covering
  /// normalization.
  ///
  /// ⛔Two of the retime law's three ([RetimeLaw.standsDownFromRetime]),
  /// and the third is left out on purpose. A movie kept as a reference
  /// reshapes never — no split, no gap, no squeeze — but a comma on its
  /// one block is none of those: it is the END TRIM the video spec gives
  /// that block.
  ///
  /// 🗣️F-283-Q1 (유저 2026-10-07): 「코마 = 끝 트림」 — 「서 있든 선택했든,
  /// 참조 동영상 블록에 코마를 누르면 끝 엣지를 그 길이까지 끈 것과
  /// 같아집니다」. ↩️The press's halves answered apart: the cursor's rung
  /// asked this and gave the block its length, the selection's collector
  /// asked the whole retime law and passed the block over, its buttons dark
  /// (🧪measured 2026-10-06).
  Layer? cutRowWithTimingOfItsOwn(LayerId layerId) {
    final layer = _project.rangeLayerById(layerId);
    return layer == null || _ownsNoTiming(layer) ? null : layer;
  }

  /// The rows [cutRowWithTimingOfItsOwn] passes over, asked of the row
  /// itself — wherever it lives, so a band over another cut's rows asks it
  /// too (I-73-cross-cut-sweep).
  static bool _ownsNoTiming(Layer layer) =>
      isSyncedAttachedLayer(layer) || layer.kind.holdsSingleCel;

  /// The blocks a DELETE takes across the live selection — and the ones
  /// 링크 독립 reads its runs off.
  ///
  /// ⛔Not [selectionBlockStartsByLayer]: that one passes over every row
  /// whose TIMING is not its own, the image row among them, and an image
  /// row's block — pinned where it stands — is still the row's own to
  /// delete (F-98, 유저 2026-09-12 · 10-04: 「이미지 레이어도 프레임이 없는
  /// 상태는 존재함 … 삭제가능하도록」). ↩️Both verbs read the one collector,
  /// so the retime law was answering the delete's question too.
  ///
  /// The row passed over here is the one holding no blocks of its own, a
  /// SYNCED attach row: its blocks are its base's, and what a delete takes
  /// from it — band or none, one answer — is their pictures
  /// ([FrameClipboard.picturesADeleteEmptiesUnderTheBand], H101-Q1).
  Map<LayerId, List<int>>? selectionBlocksToDeleteByLayer() =>
      _bandBlockStartsByLayer(passesOver: isSyncedAttachedLayer);

  /// THE live band's real block starts per row, in commit keys, over the
  /// rows [passesOver] does not name — whichever axis the band is in, each
  /// row asked as itself. ↩️The track's band asked its rows nothing: the
  /// two axes answered a verb's question by two laws.
  Map<LayerId, List<int>>? _bandBlockStartsByLayer({
    required bool Function(Layer layer) passesOver,
  }) =>
      _cutLocalBlockStartsByLayer(passesOver: passesOver) ??
      _trackBlockStartsByLayer(passesOver: passesOver);

  /// The cut-local selection's real block starts per row, in commit keys,
  /// over the rows [passesOver] does not name.
  ///
  /// SYNCED attach rows hold no editable blocks of their own — their mirror
  /// blocks are non-ghost now (the synced-block UI), so without passing
  /// them over a mirror-only selection would light up delete/comma verbs
  /// that then no-op against the stored-empty row. The comma passes over
  /// the SINGLE-CEL (image) rows with them — see [cutRowWithTimingOfItsOwn].
  Map<LayerId, List<int>>? _cutLocalBlockStartsByLayer({
    required bool Function(Layer layer) passesOver,
  }) {
    final selection = _selection.frameRangeSelection.value;
    return selection == null
        ? null
        : _blockStartsIn(
            _cutBandRows(selection),
            passesOver: passesOver,
            keyed: (layer, starts) => [
              for (final start in starts)
                _trackSe.commitBlockStart(layer.id, start),
            ],
          );
  }

  /// The block starts each of [rows] holds over its frames
  /// ([selectionBlockStarts]), by row, as [keyed] states them — the rows
  /// [passesOver] names passed by, and a row none is left on; null where no
  /// row holds one.
  Map<LayerId, List<int>>? _blockStartsIn(
    Iterable<BandRow> rows, {
    required bool Function(Layer layer) passesOver,
    List<int> Function(Layer layer, List<int> starts)? keyed,
  }) {
    final byLayer = <LayerId, List<int>>{};
    for (final (:layer, :start, :endExclusive) in rows) {
      if (passesOver(layer)) {
        continue;
      }
      final starts = selectionBlockStarts(layer, start, endExclusive);
      final stated = keyed == null ? starts : keyed(layer, starts);
      if (stated.isNotEmpty) {
        byLayer[layer.id] = stated;
      }
    }
    return byLayer.isEmpty ? null : byLayer;
  }

  /// The cut's band [inCut] over each row it spans, as the cut shows it.
  List<BandRow> _cutBandRows(TimelineFrameRangeSelection inCut) => [
    for (final id in inCut.spanLayerIds)
      if (_project.rangeLayerById(id) case final layer?)
        (
          layer: layer,
          start: inCut.startIndex,
          endExclusive: inCut.endIndexExclusive,
        ),
  ];

  /// The track's band [onTrack] over each row it spans that holds blocks
  /// ([TrackFrameRangeSelection.spanRows]' block layers) — a conte row's in
  /// each cut it reaches ([_rowPieces]) — or over its conte rows alone
  /// where [conteOnly].
  ///
  /// The row's OWNING layer (C3-lane-move): a lane row is one of its
  /// layer's rows. ↩️F-87: the layer whose BLOCKS the row holds — a swept
  /// lane holds its keys (the lane verbs take those), never its layer's
  /// sounds; keyed by the owner, a band over an S row's lane deleted them.
  List<BandRow> _trackBandRows(
    TrackFrameRangeSelection onTrack, {
    bool conteOnly = false,
  }) => [
    for (final row in onTrack.spanRows)
      if (row.blockLayerId case final id?
          when !conteOnly || trackConteRowOf(id) != null)
        ..._rowPieces(onTrack, id),
  ];

  /// The storyboard's selection resolved the same way. Its LAYER rows are
  /// the track-SE rows, whose global layer is the commit layer AND the one
  /// the range is stated against — so there is nothing to translate here.
  /// (Its track row's blocks are cuts; deleting those is
  /// [CutVerbs.deleteSelectedCuts]'s job, not a layer edit.)
  Map<LayerId, List<int>>? trackSelectionBlockStartsByLayer() =>
      _trackBlockStartsByLayer(passesOver: (_) => false);

  Map<LayerId, List<int>>? _trackBlockStartsByLayer({
    required bool Function(Layer layer) passesOver,
  }) {
    final selection = _selection.trackFrameRangeSelection.value;
    return selection == null
        ? null
        : _blockStartsIn(_trackBandRows(selection), passesOver: passesOver);
  }

  /// The layers [selection]'s row [rowLayerId] holds blocks in, each with
  /// the band's frames on it in its own keys: an S row's one global layer
  /// over the band as it stands, and a conte row's layer in each cut the
  /// band reaches, over the frames of it the band covers
  /// ([conteRowPieces], I-73-cross-cut-sweep).
  List<BandRow> _rowPieces(
    TrackFrameRangeSelection selection,
    LayerId rowLayerId,
  ) {
    if (trackConteRowOf(rowLayerId) case (:final trackId, :final seat)
        when trackId == selection.trackId) {
      return [
        for (final piece in conteRowPieces(
          _projectSettings.axisForTrack(trackId).entries,
          seat: seat,
          start: selection.startFrame,
          endExclusive: selection.endFrameExclusive,
        ))
          (
            layer: piece.layer,
            start: piece.start,
            endExclusive: piece.endExclusive,
          ),
      ];
    }
    final layer = _project.trackSeGlobalLayerById(rowLayerId);
    return layer == null
        ? const []
        : [
            (
              layer: layer,
              start: selection.startFrame,
              endExclusive: selection.endFrameExclusive,
            ),
          ];
  }

  /// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록
  /// 선택범위작동하게 한다는거 싹 다 가능하게 … 진짜 일반 어태치행이랑
  /// 가까워지도록」) — THE live CELL band's rows: the cut's band over its rows
  /// as the cut shows them, else the track's band over a conte row's layer
  /// in each cut it reaches ([_rowPieces]). The band verbs — X, the marks,
  /// 자동 이름 지정 — read their rows here, so a band over two cuts' conte
  /// does in each cut what a band over that cut alone does there.
  /// ↩️They read the cut's band alone, and the conte's band is the track's
  /// now.
  List<BandRow> cellBandRows() {
    if (_selection.frameRangeSelection.value case final inCut?) {
      return _cutBandRows(inCut);
    }
    final onTrack = _selection.trackFrameRangeSelection.value;
    return onTrack == null
        ? const []
        : _trackBandRows(onTrack, conteOnly: true);
  }

  /// The pieces [band]'s row [rowLayerId] holds when it is a conte row —
  /// its layer in each cut the band reaches ([_rowPieces]) — and null for
  /// every other row: what the clipboard reads a conte line by
  /// (I-73-cross-cut-sweep).
  List<BandRow>? conteLinePieces(
    TrackFrameRangeSelection band,
    LayerId rowLayerId,
  ) => switch (trackConteRowOf(rowLayerId)) {
    (:final trackId, seat: _) when trackId == band.trackId => _rowPieces(
      band,
      rowLayerId,
    ),
    _ => null,
  };

  /// Whether a CELL band is live — the press's subject
  /// ([CellVerbs.cellSelectionClaimsSubject]): the cut's band, or the
  /// track's over a conte row, whose blocks are each cut's own layer's
  /// cells (I-73-cross-cut-sweep). ↩️The cut's band alone: the conte's
  /// band was the cut's.
  bool get cellBandIsLive =>
      _selection.frameRangeSelection.value != null ||
      (_selection.trackFrameRangeSelection.value?.spanRows.any(
            (row) => switch (row.blockLayerId) {
              final id? => trackConteRowOf(id) != null,
              null => false,
            },
          ) ??
          false);

  /// THE live band, held for an edit that can move the blocks it holds so
  /// the band follows them wherever the edit puts them ([HeldBand]) — null
  /// when there is no band. Whether the edit [actsOnIt] is how they are
  /// found again ([HeldRun]): counted from the row's ends when it does, by
  /// the drawings they show when it is an edit beside them.
  ///
  /// Its blocks are every row's own, in COMMIT keys — the ones a delete
  /// takes ([selectionBlocksToDeleteByLayer]): a row whose timing an edit
  /// leaves alone still has blocks the band reaches over. Each row is read
  /// in its commit form and its span brought back onto the band's own axis.
  /// ↩️The comma read the row the panel SHOWS: a track-owned S row past the
  /// first cut holds no key as large as its commit starts there, so nothing
  /// matched and the comma press let the selection go (F-283, 🧪measured
  /// 2026-10-06 — the same axis the cursor's half missed).
  ///
  /// Whichever axis the band is in, and over the rows it swept. ↩️A band
  /// swept on the TRACK's axis was left where it stood, so the second comma
  /// press found only the blocks still starting inside it (🧪measured the
  /// same day: three sounds on ones, pressed 2 then 1, left the third on
  /// twos); and the cut's band came back naming its layers alone, so a lane
  /// it had swept was let go by the press.
  HeldBand? holdBand({required bool actsOnIt}) {
    final rows = <LayerId, HeldRun>{
      for (final MapEntry(key: id, value: starts)
          in (selectionBlocksToDeleteByLayer() ?? const {}).entries)
        if (_project.rowWrittenById(id) case final layer?)
          id: ?heldRunOn(layer, starts),
    };
    final find = actsOnIt ? heldSpanOn : keptSpanOn;
    if (_selection.frameRangeSelection.value case final inCut?) {
      final cut = _project.activeCutId;
      return HeldBand(
        band: (start: inCut.startIndex, endExclusive: inCut.endIndexExclusive),
        rows: rows,
        find: find,
        behind: _project.rowAxisOffset,
        committed: _project.commitLayerById,
        write: (span) {
          // A cut's band stands in its cut: an edit that took the cut away
          // — a lead edge pulled back past it (I-179) — leaves it nowhere,
          // and another cut's rows are not its rows.
          if (_project.activeCutId == cut) {
            _selection.frameRangeSelection.value = inCut.spanning(span);
          }
        },
      );
    }
    if (_selection.trackFrameRangeSelection.value case final onTrack?) {
      return HeldBand(
        band: (
          start: onTrack.startFrame,
          endExclusive: onTrack.endFrameExclusive,
        ),
        rows: rows,
        find: find,
        // An S row keys the track's own axis — nothing lies behind it — and
        // a cut's conte layer its cut's own (I-73-cross-cut-sweep).
        behind: (id) => _behindOnTrack(onTrack.trackId, id),
        committed: _project.rowWrittenById,
        write: (span) =>
            _selection.trackFrameRangeSelection.value = onTrack.spanning(span),
        within: () => _lineShownBy(onTrack.trackId, rows.keys),
      );
    }
    return null;
  }

  /// The frames of [trackId]'s conte lines the cuts whose layers [ids] are
  /// show, as the cuts lie now: from the first such cut's start to the last
  /// one's end — the track's first cut reaching back and its last on, as
  /// the lines do (`ConteTrackLines`). Null when one of [ids] is no cut's
  /// conte layer: a row keyed on the track, bounded by no cut.
  FrameSpan? _lineShownBy(TrackId trackId, Iterable<LayerId> ids) {
    final entries = _projectSettings.axisForTrack(trackId).entries.toList();
    int? first;
    int? last;
    for (final id in ids) {
      final at = entries.indexWhere(
        (entry) => conteSeatOf(entry.cut, id) != null,
      );
      if (at < 0) {
        return null;
      }
      first = math.min(first ?? at, at);
      last = math.max(last ?? at, at);
    }
    if (first == null || last == null) {
      return null;
    }
    return (
      start: first == 0 ? -_unbounded : entries[first].startFrame,
      endExclusive: last == entries.length - 1
          ? _unbounded
          : entries[last].endFrame,
    );
  }

  /// A frame past any line's end, either way.
  static const _unbounded = 1 << 40;

  /// How far [id]'s keys run ahead of [trackId]'s axis, as its cuts lie
  /// now: a cut's conte layer counts from the cut's conte
  /// ([conteRowGlobalFrameOf]), and every other row of a track's band is
  /// keyed on the track itself.
  int _behindOnTrack(TrackId trackId, LayerId id) {
    for (final entry in _projectSettings.axisForTrack(trackId).entries) {
      if (conteSeatOf(entry.cut, id) != null) {
        return -conteRowGlobalFrameOf(entry, 0);
      }
    }
    return 0;
  }

  /// [edit], one that can push the band's blocks without acting on them,
  /// with the band following them ([holdBand]) — after everything the edit
  /// does, a cut's refresh that lets the band go among it.
  void followTheBandThrough(void Function() edit) {
    final band = holdBand(actsOnIt: false);
    edit();
    band?.follow();
  }

  /// THE band a shove left standing, grown over the blocks it holds now —
  /// on the rows it swept, whichever axis it is in: a cut's cells, an S
  /// row's sounds, the cut row's cuts. The shared snap ([snapSpanToBlocks])
  /// is asked, and only its END is taken: the start is the shove's anchor
  /// and stays where it stands.
  ///
  /// 🗣️F-264 (유저 2026-10-08): 「선택범위는 당기고 갱신됨 … 자기 위치에
  /// 갱신된다해야하나? 왜냐면 블록이 범위안에 들어오면 선택범위가
  /// 커져야하니까」. A block pulled back past the start still reaches into
  /// the band, and the snap grows the start over it; taken, the anchor would
  /// go after the block and the pull would never run out.
  void growOverTheBlocksItHolds() {
    final held = _bandOverTheBlocksItHolds(cutRows: _blockRowsOf);
    if (held == null) {
      return;
    }
    final (:band, :snapped, :write) = held;
    if (_endPast(snapped, band.endExclusive) case final end?) {
      write((start: band.start, endExclusive: end));
    }
  }

  /// THE band a move let go, standing on the whole blocks it holds as the
  /// write laid them — the shared snap ([snapSpanToBlocks]) taken at both
  /// ends: the band is the moved blocks, no anchor.
  ///
  /// The move puts its band where its steps carried it, the blocks' own
  /// frames; the write can lay a block longer than it was carried, and
  /// earlier — a panel landed on the conte runs to the next division, the
  /// first back to the conte's start (the covering grammar,
  /// `cutWithCoveringStoryboardRow`) — and the band stood over its first
  /// cell alone, half a block (🐞검증/서피스 2026-12-03, card
  /// a-conte-block-dragged-to-another-row-moves-one-row-only: a one-cell
  /// block carried onto the conte showed 1–24 under a band of one cell, and
  /// the next press on its frame 5 swept a new band instead of carrying it).
  ///
  /// Each row of the band by its own blocks ([_ownBlockRowsOf]).
  void standOnTheBlocksItHolds() {
    final held = _bandOverTheBlocksItHolds(cutRows: _ownBlockRowsOf);
    if (held == null) {
      return;
    }
    final (:band, :snapped, :write) = held;
    final whole = (
      start: snapped.startIndex,
      endExclusive: snapped.endIndexExclusive,
    );
    if (whole != band) {
      write(whole);
    }
  }

  /// THE live band — the cut's or the track's — where it stands, the shared
  /// snap ([snapSpanToBlocks]) of it over the blocks its rows hold now,
  /// whichever axis it is in: a cut's cells, an S row's sounds, the cut
  /// row's cuts, a conte row's panels — and how a span is written back to
  /// it. Null when there is no band, or it covers nothing. A cut's band
  /// snaps over the rows [cutRows] names for the rows it swept.
  ({FrameSpan band, RangeSpan snapped, void Function(FrameSpan span) write})?
  _bandOverTheBlocksItHolds({
    required List<({Layer layer, List<({int start, int endExclusive})> runs})>
    Function(Iterable<LayerId> swept)
    cutRows,
  }) {
    if (_selection.frameRangeSelection.value case final inCut?) {
      final snapped = snapSpanToRowsBlocks(
        rows: cutRows(inCut.spanLayerIds),
        anchorIndex: inCut.startIndex,
        headIndex: inCut.endIndexExclusive - 1,
      );
      return snapped == null
          ? null
          : (
              band: (
                start: inCut.startIndex,
                endExclusive: inCut.endIndexExclusive,
              ),
              snapped: snapped,
              write: (span) =>
                  _selection.frameRangeSelection.value = inCut.spanning(span),
            );
    }
    final onTrack = _selection.trackFrameRangeSelection.value;
    if (onTrack == null) {
      return null;
    }
    final axis = _projectSettings.axisForTrack(onTrack.trackId);
    final snapped = snapSpanToBlocks(
      lanes: [
        for (final row in onTrack.spanRows)
          ..._rowSpans.trackRowSnapLanes(row, axis),
      ],
      anchorIndex: onTrack.startFrame,
      headIndex: onTrack.endFrameExclusive - 1,
    );
    return snapped == null
        ? null
        : (
            band: (
              start: onTrack.startFrame,
              endExclusive: onTrack.endFrameExclusive,
            ),
            snapped: snapped,
            write: (span) => _selection.trackFrameRangeSelection.value =
                onTrack.spanning(span),
          );
  }

  /// Where [snapped] ends, when that is past [endExclusive]; null when it
  /// ends there.
  static int? _endPast(RangeSpan? snapped, int endExclusive) =>
      switch (snapped?.endIndexExclusive) {
        final end? when end > endExclusive => end,
        _ => null,
      };

  /// The rows of [ids] a band snaps over — each with the runs its members
  /// make, the folder case ([snapSpanToRowsBlocks]).
  List<({Layer layer, List<({int start, int endExclusive})> runs})>
  _blockRowsOf(Iterable<LayerId> ids) => [
    for (final id in ids)
      if (_project.rangeLayerById(id) case final layer?)
        (layer: layer, runs: _rowSpans.aggregateRunsForRow(layer)),
  ];

  /// The rows of [ids], each by the blocks it owns — a folder's row none:
  /// the rows it carried ride by the move's delta, as the band does, so the
  /// band stands on them as it is (F-311, `rowsHeldByFolderRowsOf`).
  ///
  /// 🚨NOT A FOLDER'S BLOCK (master red 2026-12-03, a_folder_block_is_
  /// what_its_rows_hold_test): what a folder's rows make together joins a
  /// block the move put down to one it left where it stood, where the two
  /// come to touch, and the band stood over both — a's run at 8, another
  /// run, touched b's block moved to 4..8, and a band of 2..8 landed 2..10.
  List<({Layer layer, List<({int start, int endExclusive})> runs})>
  _ownBlockRowsOf(Iterable<LayerId> ids) => [
    for (final id in ids)
      if (_project.rangeLayerById(id) case final layer?)
        (layer: layer, runs: const []),
  ];

  /// D40: whether the standing row has an authored span for
  /// [selectRowSpanForCurrentRow] to select (one resolver for the pair —
  /// T25).
  bool get canSelectRowSpanForCurrentRow => _rowSpanForCurrentRow() != null;

  /// D40: selects the standing row's WHOLE authored span — first authored
  /// cell through last — through the range-select entry point, so the
  /// block snap and the ONE-SELECTION claim come with it.
  void selectRowSpanForCurrentRow() {
    final target = _rowSpanForCurrentRow();
    if (target == null) {
      return;
    }
    updateFrameRangeSelectionDrag(
      layerId: target.layerId,
      anchorIndex: target.first,
      headIndex: target.lastExclusive - 1,
    );
  }

  /// The standing row's RANGE layer and its authored extremes, or null
  /// when the row has nothing to select. Lane rows fall back to their
  /// owning layer — the lane address's own law: standing on a property
  /// never costs you the layer.
  ///
  /// The extremes are read off the SAME three lanes the range snap uses
  /// ([snapSpanToRowsBlocks]): exposure blocks (ghosts are derived
  /// projections, not authored cells), instruction chips, and a folder
  /// row's aggregate runs — so the gate answers true exactly where a drag
  /// would select something (T25).
  ({LayerId layerId, int first, int lastExclusive})? _rowSpanForCurrentRow() {
    final rowLayerId = switch (_currentRow()) {
      // The storyboard's projection rows are no cut's layer: each stands on
      // the layer it has in hand — a conte seat's, the camera's — or on
      // nothing (I-73); and a lane of one falls back to it, as every lane
      // falls back to its row.
      final row when projectionRowUnder(row) != null => projectedLayerInHand(
        row: projectionRowUnder(row),
        cut: _project.activeCutOrNull,
        activeLayerId: _selection.activeLayerId,
      )?.id,
      LayerRowAddress(:final layerId) => layerId,
      LaneRowAddress(:final layerId) => layerId,
      TrackRowAddress() => _selection.activeLayerId,
    };
    if (rowLayerId == null || !rangeSelectionEligible(rowLayerId)) {
      return null;
    }
    final layer = _project.rangeLayerById(rowLayerId);
    if (layer == null) {
      return null;
    }
    int? first;
    var lastExclusive = 0;
    void widen(int start, int endExclusive) {
      if (first == null || start < first!) {
        first = start;
      }
      if (endExclusive > lastExclusive) {
        lastExclusive = endExclusive;
      }
    }

    for (final entry in layer.timeline.entries) {
      if (entry.value.ghost) {
        continue;
      }
      widen(entry.key, entry.key + entry.value.length!);
    }
    for (final entry in layer.instructions.entries) {
      widen(entry.key, entry.key + entry.value.length);
    }
    for (final run in _rowSpans.aggregateRunsForRow(layer)) {
      widen(run.start, run.endExclusive);
    }
    final start = first;
    if (start == null) {
      return null;
    }
    return (layerId: rowLayerId, first: start, lastExclusive: lastExclusive);
  }

  /// Selection-tool interactions (marquee/move/transform drags) — counted
  /// so overlapping holds nest. What they hold is the prerender's warming,
  /// as a stroke does.
  ///
  /// ↩️F-196 (유저 2026-09-27, 「잠그는 기능을 싹 다 빼고 필요한거만」): they
  /// held the PLAYHEAD too (R15-⑤) and no longer do — a seek carries the
  /// selection session to the next cel and a float writes nothing until it
  /// lands (`EditorSessionManager.strokeInFlight` says which lock stayed and why).
  int _selectionInteractionHolds = 0;

  void beginSelectionInteraction() {
    _selectionInteractionHolds += 1;
    _playbackRig.prerenderScheduler.beginInputHold();
  }

  void endSelectionInteraction() {
    if (_selectionInteractionHolds > 0) {
      _selectionInteractionHolds -= 1;
      _playbackRig.prerenderScheduler.endInputHold();
    }
  }
}
