import 'package:collection/collection.dart'
    show IterableIntegerExtension;
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../controllers/timeline_controller.dart'
    show SpliceRider, SpliceRun;
import '../../models/camera_instruction.dart' show InstructionEvent;
import '../../models/attach_picture_paste.dart';
import '../../models/attached_layer_resolve.dart';
import '../../models/audio_clip.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_stamp_image.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/cel_pictures.dart';
import '../../models/cut.dart' show Cut;
import '../../models/exposure_instruction.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/timeline_coverage.dart' show coveringDrawingBlockAt;
import '../../models/timeline_exposure.dart';
import '../../models/timeline_row_address.dart';
import '../../models/timeline_repeat.dart' show ghostFreeTimeline;
import '../../models/timeline_splice.dart';
import '../../models/storyboard_timeline_layout.dart' show cutSpansOf;
import '../../models/track.dart';
import '../../models/track_frame_range.dart';
import '../../models/track_projection_row.dart'
    show bandRowShowing, projectedRowOf;
import '../../models/transition_geometry.dart'
    show TransitionSpan, transitionEditableInCut, transitionSpanFires;
import '../../models/working_panel.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/canvas_selection_shape.dart';
import '../../services/cut_piece_lift.dart' show readCutPieceAhead;
import '../../services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds;
import '../../services/brush_frame_store.dart'
    show CopiedPicture, LaidOnItsCanvas;
import '../../services/command.dart' show WorkAhead;
import '../../services/commands/cel_picture_replace_command.dart';
import '../../services/editing/cut_duplicate_helpers.dart'
    show MirrorCopies, mirrorCopiesFor;
import '../../services/media/media_preset_sync.dart' show blocksShowing;
import '../../services/project_lookup.dart'
    show attachedMirrorGroupOf, celBankLanesOf, cutIdOfLayer;
import '../storyboard_layer_policy.dart' show ConteWordsBlock;
import '../text/app_strings.dart';
import '../widgets/cursor_notice.dart' show cursorNotices;
import 'render_caches.dart';
import 'active_cut_controllers.dart';
import 'cels_in_one.dart';
import 'conte_words.dart';
import 'drags/exposure_edge_drag.dart' show commitSpliceKeepingTheCutOnItsRow;
import 'frame_verbs.dart'
    show blocksLandAsPicturesOn, rowTakesCopiesOf, rowTakesNewCels;
import 'independent_clip_mint.dart';
import 'lane_homes.dart' show KeyCopy, LaneKeys, LanesAlone;
import 'lane_verbs.dart';
import 'pixel_editing.dart';
import 'row_written_by_id.dart';
import 'session_roles.dart';
import 'transition_range_hold.dart';
import 'transitions.dart' show Transitions;
import 'what_a_copy_brings.dart';

/// The FRAME CLIPBOARD — the frame the user copied, and pasting it back
/// linked or independent, on one row or the rows beside it — as its own
/// object.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: two fields of its own and
/// nineteen session members touched. It names the roles it needs in
/// its constructor.
///
/// ⛔The LAYER board left in G0-2 (2026-09-06): see [LayerClipboard]. Two
/// payloads, two sets of verbs, one object holding both is not a reason.
class FrameClipboard implements BringsMedia {
  FrameClipboard({
    required FrameBoard board,
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required FrameIds frameIds,
    required ActiveCutControllers controllers,
    required RenderCaches renderCaches,
    required CelsInOne celsInOne,
    required PixelEditing pixelEditing,
    required MediaCrossing crossing,
    required LaneVerbs laneVerbs,
    required Transitions transitions,
    required ConteWords conteWords,
    required List<({Layer layer, int start, int endExclusive})>? Function(
      TrackFrameRangeSelection band,
      LayerId row,
    )
    conteLineOf,
  }) : _board = board,
       _project = project,
       _selection = selection,
       _changes = changes,
       _frameIds = frameIds,
       _controllers = controllers,
       _renderCaches = renderCaches,
       _celsInOne = celsInOne,
       _pixelEditing = pixelEditing,
       _crossing = crossing,
       _held = HeldArrival(crossing),
       _laneVerbs = laneVerbs,
       _transitions = transitions,
       _conteWords = conteWords,
       _conteLineOf = conteLineOf;

  /// A track band's conte row as the line of its cuts' layers — their
  /// pieces under the band — and null for every other row
  /// ([RangeSelections.conteLinePieces]).
  final List<_Piece>? Function(TrackFrameRangeSelection band, LayerId row)
  _conteLineOf;

  /// The cut [row] is a layer of, wherever the press stands — else the
  /// active cut, a track-owned row having none of its own. A band over two
  /// cuts' conte reads and writes each cut's row in that cut
  /// (I-73-cross-cut-sweep). ↩️The active cut's was asked of every row.
  Cut? _cutHolding(LayerId row) => switch (cutIdOfLayer(
    _project.repository.requireProject(),
    row,
    standing: _project.activeCutId,
  )) {
    final cut? => _project.cutById(cut),
    null => _project.activeCutOrNull,
  };

  /// What a band holds on its lane rows, and the keys a copy of it takes
  /// and puts back beside its cells (one-band-no-lane-tail-Q1).
  final LaneVerbs _laneVerbs;

  /// The track's transition row: the spans a band over it holds, and the
  /// writer a cut and a paste of them go through (F-715-Q1).
  final Transitions _transitions;

  /// The words on the conte's panels, which the track's words row shows.
  final ConteWords _conteWords;

  /// The panels whose words a copy — or a cut — at [place] takes
  /// ([ConteWords.taken]): the storyboard's, the one panel that draws the
  /// row they are on.
  List<ConteWordsBlock> _wordsUnder(ClipboardPlace place) =>
      place._panel == WorkingPanel.storyboard ? _conteWords.taken : const [];

  /// The words a paste of [copied] on [place] lays, each on the panel that
  /// takes it: the first on the panel shown where the paste starts
  /// ([_trackStartOf]), the next on the one after it, until the words, the
  /// panels or the selection run out — as a paste hangs pictures in the
  /// blocks of a synced row (F-545, [picturesHungInBlocks]).
  ///
  /// On the words row wherever the press stands, as a transition span goes
  /// to its row and a lane's keys to theirs (F-715) — in the panel that
  /// draws it.
  Iterable<(ConteWordsBlock, String)> _wordsLaidBy(
    ClipboardPlace place,
    List<String> copied,
  ) {
    if (copied.isEmpty || place._panel != WorkingPanel.storyboard) {
      return const [];
    }
    final start = _trackStartOf(place);
    final blocks = _conteWords.meantBy(
      _selection.activeTrack.id,
      from: start,
      until: switch (place._band) {
        final band? => start + band.length,
        null => null,
      },
    );
    return [
      for (final (index, block) in blocks.take(copied.length).indexed)
        (block, copied[index]),
    ];
  }

  /// What [place]'s band holds of the transition rows, by row: the starts
  /// of the spans the range delete takes and the range move rides
  /// ([TransitionRangeHold.transitionStartsHeldBy]) — a copy takes the
  /// same, and a cut lifts them as the delete does. None with no band.
  ///
  /// 🗣️F-715-Q1 (유저 2026-12-16 → 「담는다」): 「범위 복사 · 잘라내기가
  /// 트랜지션 스팬도 담고, 붙여넣기는 그 자리(트랙 축)에 다시 놓는다. 붙일
  /// 곳에서 안 맞는 스팬(O.L 인데 컷 경계가 없음 등)은 무시」. ↩️No board
  /// took them: a cut of a band over the row left them where they stood.
  Map<LayerId, Set<int>> _transitionHoldOf(ClipboardPlace place) =>
      place._band == null
      ? const {}
      : _transitions.transitionStartsHeldBy(
              inCut: _selection.frameRangeSelection.value,
              onTrack: _selection.trackFrameRangeSelection.value,
            ) ??
            const {};

  /// The spans of [_transitionHoldOf], by their start on the track's axis.
  Map<int, InstructionEvent> _transitionsUnder(ClipboardPlace place) => {
    for (final MapEntry(key: row, value: starts)
        in _transitionHoldOf(place).entries)
      if (_transitions.trackTransitionOwner(row) case final track?)
        for (final at in starts) at: ?track.transitionLayer.instructions[at],
  };

  /// Where on the track's axis what [place] copies or pastes starts: its
  /// band's first frame — over the open cut's cells, the cut's media start
  /// on, as a span made over them starts
  /// ([Transitions.transitionSpanCreationOrNull]) — else the playhead.
  int _trackStartOf(ClipboardPlace place) =>
      place._band?.trackStart ?? _selection.editingGlobalFrame;

  /// The track's [frame] on [row]'s own axis: itself on a row the track
  /// owns, the cut's own frame there on a row of the cut stood in.
  ///
  /// ↩️The track's frame was read as it was on every row but the conte's:
  /// keys copied off the camera, pasted stood on the storyboard's
  /// transition row in a cut after the first, went down past the cut's end
  /// (12-24).
  int _onItsOwnAxis(int frame, LayerId row) =>
      frame -
      _project.activeCutMediaStartFrame +
      _project.rowAxisOffset(row);

  /// The road what a copy names takes to another project, and what a paste
  /// here lands with comes by.
  final MediaCrossing _crossing;

  /// What a wait held for the next paste of the board's copy.
  final HeldArrival _held;

  /// The app's frame board ([FrameBoard]) — every open project's clipboard
  /// reads and writes the same one (I-7).
  final FrameBoard _board;
  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final FrameIds _frameIds;
  final ActiveCutControllers _controllers;
  final RenderCaches _renderCaches;
  final CelsInOne _celsInOne;

  /// What hangs a pasted picture in a synced row's cel — null until a canvas
  /// has built one, and with none a paste there stands down, as a pixel
  /// verb does.
  final PixelEditing _pixelEditing;

  /// The rows a panel draws, top to bottom — the lists its ↑/↓ walk steps
  /// along — handed over by the window that draws both panels; null with no
  /// window up, and a paste with no band then lands on the row stood on
  /// alone ([_pasteSeatsOf]).
  List<TimelineRowAddress> Function(WorkingPanel panel)? rowsDrawnIn;

  _CopiedFrameReference? get _copiedFrame => _board._copy;

  /// The rows the last copy BANKED, as layer ids in the order they were
  /// taken — empty when the frame board holds nothing.
  ///
  /// ⛔The board's own row records stay private: a caller that could see
  /// them could re-resolve the band and disagree with what was banked,
  /// which is exactly the disagreement 결정 14 ②ⓐ forbids. It asks the
  /// clipboard which rows it took, and gets only that.
  List<LayerId> get bankedRowLayerIds => [
    for (final row in _copiedFrame?.rows ?? const <_CopiedRow>[]) row.layerId,
  ];

  // --- WHERE a press acts (F-281) -----------------------------------------
  //
  // Every verb below is said of a PLACE — a row, the cursor on that row's
  // own axis, THE selection — and each panel answers only where its press
  // stands. The `…AtCurrentFrame` members are the timeline's doors.

  /// The TIMELINE's place: the cut's active row, at the cut's playhead —
  /// null while the timeline stands on a LANE, as [storyboardPlace] is.
  ///
  /// 🗣️F-388 (유저 2026-10-17): 「해당 fx에 서있으면 지금 캔버스 조작이 그 행
  /// 기준으로 작동할텐데 복붙은 그 fx의 주인인 레이어행을 기준으로 작동함.
  /// 제대로 서있는곳에서 작동하도록」. Standing on a lane seats its owner as
  /// the active layer, and this place read the owner's cel there. A lane row
  /// is its own subject (R10 #19 · F-87 — Delete's rung); its keys are the
  /// key board's ([KeyClipboard]) — but where a band claims the press as
  /// cells ([LaneVerbs.cellBandTakesThePressFromLanes]), the lane is its row's, and the
  /// band's lanes ride with its cells (one-band-no-lane-tail-Q1).
  ///
  /// A row that holds no cels — the transition row, the camera row, a
  /// folder's — is a place too, with no cel ([_rowPressedOn]): a band's
  /// keys and spans go where its cels do, and a paste stood there lays
  /// them (🗣️F-715 「선택범위 안 잘라내기는 자유롭게」).
  /// ↩️Null there, as [storyboardPlace] was on its transition row (F-281,
  /// 2026-11-04) — and before that a place whose verbs all stood down.
  ClipboardPlace? get timelinePlace => timelinePlaceIn(WorkingPanel.timeline);

  /// [timelinePlace] for a press in [panel]: the conte panel's projection
  /// row stood on is the timeline's cell (I-73), and the rows below it are
  /// the ones THAT panel draws ([_rowsBelow]).
  ClipboardPlace? timelinePlaceIn(WorkingPanel panel) {
    if (_selection.timelineStandingRow is LaneRowAddress &&
        !_laneVerbs.cellBandTakesThePressFromLanes) {
      return null;
    }
    final active = _selection.activeLayer;
    if (active == null) {
      return null;
    }
    final band = _band;
    final row = _rowPressedOn(active, band);
    return ClipboardPlace._(
      row: row,
      panel: panel,
      stoodAt: switch (panel) {
        WorkingPanel.timeline => LayerRowAddress(row.id),
        WorkingPanel.storyboard => _selection.storyboardStandingRow,
      },
      cel: identical(row, active) ? _selection.selectedFrame : null,
      index:
          _controllers.timelineController.currentFrameIndex +
          _project.rowAxisOffset(row.id),
      band: band,
    );
  }

  /// The row a press on [active] works on: the seat [band] gives it, or —
  /// stood on a row the band holds that takes no cels, the camera's or the
  /// transition's — the band's first row that does; else [active] itself,
  /// whatever it takes: its cels are none, and the press takes and puts
  /// down what else it holds — keys on lanes, transition spans.
  ///
  /// 🗣️F-715 (유저 2026-12-16): 「선택범위 안 잘라내기는 자유롭게」 — a band
  /// swept down from the camera row cuts what one swept up to it does.
  /// ↩️The row stood on had to take cels: a sweep begun on the camera row
  /// sat dark over the drawings it held; a band holding no cel row at all —
  /// the camera's and the transition's — copied and cut nothing while
  /// Delete took both, and a paste stood on the camera row put down none of
  /// the camera's keys (검증/메인PC 2026-12-16).
  Layer _rowPressedOn(Layer active, _ClipboardBand? band) =>
      switch ((band, band?.seatOf(active))) {
        (_, final seat?) when seat.kind.takesAuthoredCels => seat,
        (final band?, _?) =>
          band.rows.map((id) => _celRowOf(band, id)).nonNulls.firstOrNull ??
              active,
        _ => active,
      };

  /// [id]'s row as a band seats it ([_seatsOf]) — a conte line by its first
  /// piece — where it takes cels; else null.
  Layer? _celRowOf(_ClipboardBand band, LayerId id) =>
      switch (band.lineOf[id]?.first.layer ?? _project.rangeLayerById(id)) {
        final row? when row.kind.takesAuthoredCels => row,
        _ => null,
      };

  /// The STORYBOARD's place: the track's S row its rail stands on, at the
  /// track's playhead — the row and the frame as the row itself keys them,
  /// so it answers inside a cut and parked in a gap alike (H11, 유저
  /// 2026-08-22: 「각 행들은 독립적인 글로벌행이라 뭐든 가능해야함」) — or
  /// its transition row, whose spans a band takes and a paste puts down
  /// (F-715-Q1), though no cel — or its words row, which holds the words on
  /// the conte's panels ([_wordsUnder]). Null where that rail stands on the
  /// V row or a lane — save a lane under a band that claims the press as cells,
  /// which is its row's, as [timelinePlace] says.
  ///
  /// ↩️The transition row was no place: a band over it alone copied and cut
  /// nothing while Delete took its spans (F-715, 2026-12-16).
  ClipboardPlace? get storyboardPlace {
    final row = switch (_selection.storyboardStandingRow) {
      LayerRowAddress(:final layerId) =>
        _project.trackSeGlobalLayerById(layerId) ??
            _transitions.trackTransitionOwner(layerId)?.transitionLayer ??
            ConteWords.rowOf(layerId),
      LaneRowAddress(:final layerId) when _laneVerbs.cellBandTakesThePressFromLanes =>
        _project.trackSeGlobalLayerById(layerId),
      _ => null,
    };
    final index = _selection.editingGlobalFrame;
    if (row == null || index < 0) {
      return null;
    }
    final shown = coveringDrawingBlockAt(row.timeline, index)?.frameId;
    return ClipboardPlace._(
      row: row,
      panel: WorkingPanel.storyboard,
      stoodAt: _selection.storyboardStandingRow,
      cel: shown == null ? null : row.frameById(shown),
      index: index,
      band: _band,
    );
  }

  /// THE selection as a press reads it, whichever axis it was swept on (the
  /// two are mutually exclusive, so at most one answers) — the rows it
  /// names, and where it starts on each row's OWN axis.
  ///
  /// The cut's band is a run of CELLS — 「the range means exactly its
  /// cells」 — so it moves by the row's axis offset. ⛔Not
  /// `TrackSeDisplay.commitBlockStart`: that names the BLOCK a display start
  /// stands for, and at 0 over a block spilling in from an earlier cut it
  /// answered that block's start there (F-115). The track's band is stated
  /// on the track's axis, which is the axis its rows key.
  ///
  /// ↩️Only the cut's band was read. One swept on the storyboard's S rows
  /// was no selection to this board at all: a copy there banked the one
  /// cell under the cursor, and a paste went in beside the band instead of
  /// replacing it (F-281).
  _ClipboardBand? get _band {
    final inCut = _selection.frameRangeSelection.value;
    if (inCut != null) {
      return _ClipboardBand(
        rows: inCut.spanLayerIds,
        length: inCut.lengthFrames,
        trackStart: _project.activeCutMediaStartFrame + inCut.startIndex,
        startOn: (row) => inCut.startIndex + _project.rowAxisOffset(row),
        clear: _selection.clearFrameRangeSelection,
      );
    }
    final onTrack = _selection.trackFrameRangeSelection.value;
    if (onTrack == null) {
      return null;
    }
    // A conte row is the line of its cuts' layers (I-73-cross-cut-sweep):
    // named by its first piece, every piece kept under its own layer.
    final rows = <LayerId>[];
    final lineOf = <LayerId, List<_Piece>>{};
    final lineOn = <LayerId, List<_Piece>>{};
    for (final row in onTrack.spanRows) {
      if (row is! LayerRowAddress) {
        continue;
      }
      final line = _conteLineOf(onTrack, row.layerId);
      if (line == null) {
        rows.add(row.layerId);
      } else if (line.isNotEmpty) {
        rows.add(line.first.layer.id);
        lineOn[row.layerId] = line;
        for (final piece in line) {
          lineOf[piece.layer.id] = line;
        }
      }
    }
    final cut = _project.activeCutOrNull;
    return _ClipboardBand(
      rows: rows,
      length: onTrack.lengthFrames,
      onTrack: true,
      trackStart: onTrack.startFrame,
      startOn: (row) =>
          lineOf[row]?.firstWhere((piece) => piece.layer.id == row).start ??
          _onItsOwnAxis(onTrack.startFrame, row),
      lineOf: lineOf,
      lineThrough: (stood) => switch (cut) {
        final cut? => lineOn[bandRowShowing(
          onTrack,
          track: _selection.activeTrack.id,
          cut: cut,
          row: stood,
        )],
        null => null,
      },
      clear: _selection.clearStoryboardCutSelection,
    );
  }

  bool get canCopyFrameAtCurrentFrame => canCopyAt(timelinePlace);

  bool canCopyAt(ClipboardPlace? place) {
    // 복사 and 잘라내기 are ONE pair by the user's own definition
    // (「복사=원본 남기고 클립 저장 · 잘라내기=원본 지우고 클립 저장」) and
    // share a resolver — [cutAt] literally calls this one. So they must
    // agree about the subject.
    //
    // ⛔The exemption written next to the cut standdown, "COPY is left lit:
    // it only reads", does not survive contact with what copy does: it
    // WRITES the clipboard, which is user state, and under a band naming
    // other rows it wrote the wrong row's run — the same wrong subject
    // that standdown was added for, banked for a later paste.
    if (place == null || place._bandMissesTheRow) {
      return false;
    }
    // 🗣️F-715 (유저 2026-12-16): 「선택범위에 있는건 잘라내기 가능하면 다
    // 잘라내고 붙여넣을때 불가능한 행이나 상황이면 무시되도록. 즉 선택범위 안
    // 잘라내기는 자유롭게 가능해야하는게 규칙」. A band takes what it holds —
    // a drawing, keys on the lanes it sweeps (the camera's among them), or
    // a transition span on the track's row (F-715-Q1).
    // ↩️A drawing was asked of the band, the standing copy's gate (2026-07):
    // a band of keys and empty cells sat dark, the camera's keys in it.
    return _drawingNamedAt(place) != null || _holdsBesidesCels(place);
  }

  /// Whether [place] holds what a copy takes besides cels — keys on a lane
  /// its band sweeps, a transition span ([_transitionsUnder]), words on the
  /// conte's panels ([_wordsUnder]) — which a copy banks and a cut lifts
  /// with no cel row under it (F-715).
  bool _holdsBesidesCels(ClipboardPlace place) =>
      (place._band != null && _laneVerbs.bandHoldsKeys) ||
      _transitionsUnder(place).isNotEmpty ||
      _wordsUnder(place).any((block) => block.words.isNotEmpty);

  /// The drawing a copy — or a cut — at [place] names: standing, the one
  /// the cursor's cell shows; under THE selection, one the band holds, on
  /// the row the press stands on first and then on each row it sweeps.
  ///
  /// 🗣️F-556 (유저 2026-11-04): 「빈공간에서 시작한 선택범위는 블록에 닿아도
  /// 잘라내기 동작등이 작동안됨. 순서를 반대로해서 블록에서 시작해서
  /// 빈공간까지 선택범위하면 잘라내기 잘 동작하는데. 뭘 어떻게 선택하든
  /// 선택범위로 선택하면 동작하도록 하는게 규칙」. ↩️The cursor's cell
  /// answered under a band too. A sweep leaves the cursor where it began, so
  /// one begun on an empty cell named no drawing: copy and cut sat dark over
  /// the drawings it swept, and their keys banked nothing. That gate was the
  /// standing copy's (2026-07), kept when the band came — no one asked for
  /// where the sweep began to decide.
  ///
  /// The rows a band names it from are its seats ([_seatsOf]) — the rows a
  /// copy takes. ↩️Every row the band names was read, and one that holds no
  /// cels is none the cut's timeline holds: a band over the transition row
  /// threw as it was swept (2026-11-04).
  Frame? _drawingNamedAt(ClipboardPlace place) {
    final band = place._band;
    if (band == null) {
      return place._cel;
    }
    final stoodOn = place._row.id;
    final seats = _seatsOf(place);
    for (final row in [
      ...seats.where((seat) => seat.id == stoodOn),
      ...seats.where((seat) => seat.id != stoodOn),
    ]) {
      final run = _bandRunOf(row, band);
      if (_celsCarriedOn(_layersOf(row, band), run).firstOrNull
          case final drawing?) {
        return drawing;
      }
    }
    return null;
  }

  /// The drawings a copy — or a cut — at [place] takes, each on its row:
  /// standing, the one the cursor's cell shows; under a band, every one its
  /// run holds on each row it seats ([_seatsOf]) — the wait window's
  /// measure (`reachesManyBlocks`).
  Iterable<(LayerId, FrameId)> drawingsTakenAt(ClipboardPlace? place) sync* {
    if (place == null || place._bandMissesTheRow) {
      return;
    }
    final band = place._band;
    if (band == null) {
      if (place._cel case final cel?) {
        yield (place._row.id, cel.id);
      }
      return;
    }
    for (final row in _seatsOf(place)) {
      for (final (layer: piece, :start, :endExclusive) in band.piecesOf(row)) {
        final run = _runCopiedOff(
          piece,
          index: start,
          count: endExclusive - start,
        );
        for (final exposure in run.exposures.values) {
          if (exposure.frameId case final cel?) {
            yield (piece.id, cel);
          }
        }
      }
    }
  }

  /// The pictures a copy — or a cut — at [place] reads
  /// ([_picturesCarriedBy]), thawed ahead of it ([picturesShownAhead]).
  WorkAhead takeAheadAt(ClipboardPlace? place) =>
      _aheadOf(drawingsTakenAt(place));

  WorkAhead _aheadOf(Iterable<(LayerId, FrameId)> drawings) =>
      picturesShownAhead(
    store: _renderCaches.brushFrameStore,
    drawings: [
      for (final (row, cel) in drawings)
        if (_cutHolding(row) case final cut?) (cut: cut, row: row, cel: cel),
    ],
    keyOf: _project.brushFrameKeyForCut,
  );

  /// The drawings a paste at [place] lays down — linked or not — each on
  /// the row it lands on ([_landingsOn]).
  Iterable<Object> drawingsPastedAt(ClipboardPlace? place) sync* {
    final copied = _copiedFrame;
    if (place == null || copied == null || place._bandMissesTheRow) {
      return;
    }
    // The independent paste's seats: they hold the linked one's.
    for (final landing in _landingsOn(place, copied, independent: true)) {
      for (final cel in landing.cels) {
        yield (landing.target.id, cel.id);
      }
    }
  }

  bool get canPasteLinkedFrameAtCurrentFrame =>
      canPasteLinkedAt(timelinePlace);

  bool canPasteLinkedAt(ClipboardPlace? place) {
    // Same law as its independent twin: this lands on the rows the press
    // stands on and serves only a band that covers it ([_pasteRun]'s
    // `replaced`).
    if (place == null || place._bandMissesTheRow) {
      return false;
    }
    final copiedFrame = _copiedFrame;
    if (copiedFrame == null ||
        // 🚨I-7 — a link is 「the same cel」, and no cel of another project
        // is a cel of this one: its ids were minted THERE, so the same
        // spelling here names another drawing, or nothing (유저 2026-09-26:
        // 「레이어 id가 다른거?라던가 … 알아서 조심하고」). From another
        // project the copy pastes independent only.
        !identical(copiedFrame.from, this)) {
      return false;
    }
    // 🗣️F-556: every row the paste lands on answers, as its independent
    // twin's do. An IMAGE row a selection leaves holding its picture lands
    // nothing ([_landingsOn]): once it stands, a second exposure has no
    // place on it. ↩️Every image row was turned away, by kind; one standing
    // EMPTY takes its picture back (image-row-cut-paste, 유저 2026-10-04 —
    // the cut's other half, [canCutRunAtCurrentFrame]).
    final landings = _landingsOn(place, copiedFrame, independent: false);
    return landings.any((landing) => _linksTheCopy(landing, copiedFrame)) ||
        _laysBesidesCells(place, copiedFrame, landings);
  }

  /// Whether [landing]'s row takes its row of [copied] by a 링크 붙여넣기.
  bool _linksTheCopy(_PasteLanding landing, _CopiedFrameReference copied) {
    final row = landing.target;
    if (!rowHoldsLinks(row)) {
      return false;
    }
    // 🗣️I-71 — on a row the copy was NOT taken from, the link is by NAME
    // ([_keepsNamesOn]). ↩️Every other row was turned away here: 「is that
    // cel in THIS row」 was the whole of what a link could mean.
    if (row.id != copied.layerId) {
      return _keepsNamesOn(landing) && _onRoomFor(landing);
    }

    // 🚨T3 — the clipboard may be holding cels the layer no longer has: a
    // 잘라내기 lifted them out and orphaned them. They come BACK on the
    // paste (same ids, so it is the same cel), and gating on "the layer
    // still has it" would have made cut-then-paste-back impossible while
    // the button sat lit. A band that held no drawing has none to link
    // (F-715): its room is all it asks.
    final anchor = copied.frameId;
    if (anchor == null || copied.cels.any((cel) => cel.id == anchor)) {
      return _onRoomFor(landing);
    }

    return _controllers.timelineController.canPasteLinkedFrameAt(
      layer: row,
      frameIndex: landing.at.index,
      copiedFrameId: anchor,
    );
  }

  String get copiedFrameStatusText {
    final copiedFrame = _copiedFrame;
    if (copiedFrame == null) {
      return 'Copy: -';
    }

    final label =
        celNumberOf(copiedFrame.frameName) ??
        copiedFrame.frameId?.value ??
        '-';
    return 'Copy: $label';
  }

  String get linkedFrameUsesStatusText {
    final layer = _selection.activeLayer;
    final frame = _selection.selectedFrame;
    if (layer == null || frame == null) {
      return 'Links: -';
    }

    final uses = _controllers.timelineController.linkedUseCountForLayerFrame(
      layer: layer,
      frameId: frame.id,
    );
    return 'Links: $uses';
  }

  /// 결정 14 ②ⓐ — the clipboard entry for [row], a row [band] seats
  /// besides the one the press stands on ([_seatsOf]): its run of the band.
  ///
  /// ⚠️Same rows a paste would accept ([_seatsOf]): a row that cannot
  /// receive a clip has no business putting one on the board, and a cut
  /// must not lift what a paste could never put back.
  _CopiedRow _bandRowOf(Layer row, _ClipboardBand band) => _copiedRowFor(
    row,
    _bandRunOf(row, band),
    band: band,
    keys: _laneVerbs.bandKeysOf(row.id),
  );

  /// [row]'s run under [band] — or, [row] one cut's piece of a track's
  /// conte line, the line's: every piece's cells in turn, each read off its
  /// own cut's row (I-73-cross-cut-sweep, 유저 2026-12-01: 「다른컷간 블록
  /// 선택범위작동하게 … 싹 다」). The line is one row on the panel, and a
  /// copy takes what that row shows.
  TimelineClipRow _bandRunOf(Layer row, _ClipboardBand band) => _joined([
    for (final (layer: piece, :start, :endExclusive) in band.piecesOf(row))
      _runCopiedOff(piece, index: start, count: endExclusive - start),
  ]);

  /// [runs] one after another, as one run.
  static TimelineClipRow _joined(List<TimelineClipRow> runs) {
    if (runs.length == 1) {
      return runs.single;
    }
    var at = 0;
    final exposures = <int, TimelineExposure>{};
    for (final run in runs) {
      for (final MapEntry(key: offset, value: exposure)
          in run.exposures.entries) {
        exposures[at + offset] = exposure;
      }
      at += run.length;
    }
    return TimelineClipRow(exposures: exposures, length: at, timed: true);
  }

  /// The rows [row] stands for under [band]: a track's conte line, every
  /// cut's piece of it in turn — else [row] itself.
  static List<Layer> _layersOf(Layer row, _ClipboardBand? band) =>
      switch (band?.lineOf[row.id]) {
        final line? => [for (final piece in line) piece.layer],
        null => [row],
      };

  /// The cels [clip] carries off [layers] ([_celsCarriedBy]) — each once:
  /// cuts that share a cel bank (a link) hold the one cel under one id.
  List<Frame> _celsCarriedOn(List<Layer> layers, TimelineClipRow clip) {
    final cels = <FrameId, Frame>{};
    for (final layer in layers) {
      for (final cel in _celsCarriedBy(layer, clip)) {
        cels.putIfAbsent(cel.id, () => cel);
      }
    }
    return [...cels.values];
  }

  /// The sounds [cels] carry on [layers] ([_soundsCarriedBy]).
  List<AudioClip> _soundsCarriedOn(List<Layer> layers, List<Frame> cels) => [
    for (final layer in layers) ..._soundsCarriedBy(layer, cels),
  ];

  /// The cels [clip] carries: the ones [row] holds that its cells actually
  /// point at. The clipboard travels BY VALUE, so what the run exposes has
  /// to come with it — a paste onto another row has no source in
  /// `layer.frames` by definition.
  ///
  /// Each as the row PRINTS it ([_namePrintedOn]): the name a block shows is
  /// the name a linked paste keeps.
  List<Frame> _celsCarriedBy(Layer row, TimelineClipRow clip) {
    final ids = <FrameId>{
      for (final exposure in clip.exposures.values)
        if (exposure.frameId != null) exposure.frameId!,
    };
    final printed = _namePrintedOn(row);
    return [
      for (final cel in row.frames)
        if (ids.contains(cel.id))
          if (printed == null) cel else cel.copyWith(name: printed(cel.id)),
    ];
  }

  /// The name a SYNCED attach row prints each of its drawings with — its
  /// BASE's (UI-R24 #2: a mirror's own cels are unnamed, and its blocks read
  /// the base cel they mirror); null for a row whose drawings wear their own.
  ///
  /// 🗣️I-71 (유저 2026-10-05): 「싱크레이어의 프레임블록이라도 복사는
  /// 가능하도록 … 링크면 이름유지된채로 붙여넣고 독립이면 모두 이름 리셋」.
  /// The name kept is the one on screen.
  String? Function(FrameId cel)? _namePrintedOn(Layer row) {
    if (!isSyncedAttachedLayer(row)) {
      return null;
    }
    final base = attachedBaseOf(row, _cutHolding(row.id)?.layers ?? const []);
    return (cel) => switch (attachedBaseFrameIdOf(row, cel)) {
      final baseCel? => base?.frameById(baseCel)?.name,
      null => null,
    };
  }

  /// [count] cells off [row] from [index], read off the row AS IT IS SHOWN.
  ///
  /// A synced attach row stores no timeline — it shows its base's blocks
  /// with its own drawings in them ([attachedRowAsShown]) — so the stored
  /// row every other copy reads ([TimelineController.copyRunForLayer]) came
  /// back empty for one: the button was lit, and the paste laid nothing
  /// (I-71, 🧪measured 2026-10-06).
  ///
  /// A row that takes no cels — the camera's, the transition's, the words
  /// row — has none for a clip to hold: [count] empty cells.
  TimelineClipRow _runCopiedOff(
    Layer row, {
    required int index,
    required int count,
  }) {
    if (!row.kind.takesAuthoredCels) {
      return TimelineClipRow(
        exposures: const {},
        length: count,
        timed: true,
      );
    }
    final cut = _cutHolding(row.id);
    if (cut == null || !isSyncedAttachedLayer(row)) {
      return _controllers.timelineController.copyRunForLayer(
        layerId: row.id,
        index: index,
        count: count,
      );
    }
    // Ghost-free, like the stored row's copy (F-134).
    return captureTimelineRun(
      timeline: ghostFreeTimeline(attachedRowAsShown(row, cut.layers)),
      index: index,
      count: count,
    );
  }

  /// [row]'s entry of the board: [clip] and what it carries — and [keys],
  /// what a band holds on the row's lanes beside its cells.
  ///
  /// Under [band], what [row] stands for ([_layersOf]): a conte line's
  /// every piece, each its own cut's pictures and handwriting.
  _CopiedRow _copiedRowFor(
    Layer row,
    TimelineClipRow clip, {
    _ClipboardBand? band,
    KeyCopy? keys,
  }) {
    final layers = _layersOf(row, band);
    final cels = _celsCarriedOn(layers, clip);
    return _CopiedRow(
      layerId: row.id,
      linkable: row.kind.isDrawingCel,
      playsSound: row.kind.playsSound,
      clip: clip,
      keys: keys,
      cels: cels,
      sounds: _soundsCarriedOn(layers, cels),
      pictures: {
        for (final layer in layers) ..._picturesCarriedBy(layer, cels),
      },
      handwriting: {
        for (final layer in layers)
          if (_cutHolding(layer.id) case final cut?)
            ...conteHandwritingShownBy(
              store: _renderCaches.conteInkRowStore,
              cut: cut.id,
              exposures: clip.exposures.values,
            ),
      },
    );
  }

  /// The pictures [cels] show on [row], as they are NOW ([picturesShownBy])
  /// — taken at the copy, for the reason [_celsCarriedBy] gives.
  ///
  /// Of [cels], those [row] holds — in the cut it is in.
  Map<PictureId, CopiedPicture> _picturesCarriedBy(
    Layer row,
    List<Frame> cels,
  ) {
    final cut = _cutHolding(row.id);
    if (cut == null) {
      return const {};
    }
    return picturesShownBy(
      store: _renderCaches.brushFrameStore,
      cels: [
        for (final cel in cels)
          if (row.frameById(cel.id) != null) cel,
      ],
      keyOf: (picture) => _project.brushFrameKeyForCut(cut, row.id, picture),
    );
  }

  /// The sounds [cels] carry on [row] — BY VALUE for the reason
  /// [_celsCarriedBy] gives, and one more: a 잘라내기 takes a lifted
  /// instance's sound out of the row with it (REC1-A), so a board that did
  /// not hold it would paste the block back silent (F-115).
  List<AudioClip> _soundsCarriedBy(Layer row, List<Frame> cels) {
    final ids = {for (final cel in cels) cel.id};
    return [
      for (final sound in row.audioClips)
        if (ids.contains(sound.frameId)) sound,
    ];
  }

  /// 🚨T3 신설 — 잘라내기: the same lift the paste does, with the clip going
  /// to the clipboard instead of a row.
  ///
  /// 유저 확정 2026-08-13: 「잘라내기 버튼을 공용 알약에 신설 — 복사 버튼
  /// 왼쪽. 복사=원본 남기고 클립 저장 · 잘라내기=원본 지우고 클립 저장」.
  ///
  /// ★It is literally copy followed by the lift half of `spliceTimeline`,
  /// which is why it needs no rules of its own. What is cut has to be able
  /// to come BACK (the paste's T3 note), and on every row that holds
  /// drawings it can.
  ///
  /// ↩️A SINGLE-CEL (image) row was the ONE exception, for two reasons in
  /// turn:
  /// · the delete gate's (D22) — the covering normalization rebuilt the
  ///   block from the same write, so the press cost a phantom undo entry.
  ///   F-98 gave the image row its empty state and the DELETE was lit;
  /// · then that both pastes stood down there — 「the picture would leave
  ///   for a clipboard no image row takes it from … the cut waits for a
  ///   paste that can land on an image row」.
  /// That paste lands now (image-row-cut-paste, 유저 2026-10-04: a row
  /// standing empty takes the clip's first picture — 「첫장만」,
  /// [_pasteRun]), so the picture row's block is cut by the law every
  /// drawing row's is.
  bool get canCutRunAtCurrentFrame => canCutAt(timelinePlace);

  bool canCutAt(ClipboardPlace? place) {
    // 잘라내기 resolves its run on the row it stands on, so under a band
    // naming other rows it lifts a block the user never swept — and being
    // the destructive half of the clipboard pair, it did so while Delete sat
    // dark one button away on the same pill. No band rung to serve, so
    // the band ends the ladder — and so does COPY, its documented twin:
    // "it only reads" was wrong, since it writes the clipboard.
    if (place == null || place._bandMissesTheRow) {
      return false;
    }
    // 🚨F-107 (유저 2026-09-12: 「불가능한 버튼 비활성화 … 그 외도 있나
    // 확인」) — made STANDING, a cut lifts the block under the playhead, the
    // one Delete takes from the same press. Where none stands — the hold
    // past a block, a synced mirror's borrowed cell — it lifted nothing:
    // the button sat lit, and its press left the row as it was with the
    // drawing copied to the board and the undo stack one step heavier.
    // Measured on a picture row's hold cell, where opening the cut
    // (image-row-cut-paste) would have put that press on every frame but
    // the first. A copy is lit there, and is what that press was.
    //
    // ⚠️Asked AFTER the copy's gate: that one answering yes is what says the
    // row is a row the controller edits — it throws on any other.
    final layer = place._row;
    if (!canCopyAt(place)) {
      return false;
    }
    // 🗣️H101 (유저 2026-11-27): 「싱크레이어 블록도 잘라내기 가능하게. 블록
    // 그림교체랑 비슷한규칙 … 싱크 잘라내기는 그림교체 규칙대로 블록의 그림만
    // 없애고 잘라낸다거나 … 붙여넣기하면 블록 생기는거라던가」. A SYNCED attach
    // row's blocks are its BASE's, shown again — it has none of its own to
    // lift — so what a cut takes out of it is the PICTURES in the blocks
    // the press names ([_picturesACutEmpties]): lit where one of them shows
    // something, selected or stood on.
    // ↩️It was dark there (I-71, 🧪2026-10-06): the press lifted nothing,
    // let the selection go and banked the copy — a 복사 wearing the cut's
    // name. It still is where no picture is there to take.
    //
    // And so is the conte's panel on the words row: what a cut takes out of
    // it is its words.
    final band = place._band;
    if (band == null &&
        !isSyncedAttachedLayer(layer) &&
        _wordsUnder(place).isEmpty) {
      return _controllers.timelineController.blockStandsOn(
        layer.id,
        at: place._index,
      );
    }
    // What else the band holds, it lifts with no cel row under it (F-715).
    return _seatsOf(place).any((seat) => !isSyncedAttachedLayer(seat)) ||
        _picturesACutEmpties(place).isNotEmpty ||
        _holdsBesidesCels(place);
  }

  /// The pictures a cut at [place] empties, cels by row: on the SYNCED
  /// attach rows it seats ([_seatsOf]), those of the blocks the press names
  /// there ([_picturesShownOn]) — the band's, or standing, the one under
  /// the cursor.
  Map<LayerId, List<FrameId>> _picturesACutEmpties(ClipboardPlace place) {
    final band = place._band;
    return _picturesShownOn([
      for (final seat in _seatsOf(place))
        if (band == null)
          (layer: seat, start: place._index, endExclusive: place._index + 1)
        else
          ...band.piecesOf(seat),
    ]);
  }

  /// The pictures a DELETE takes out of the SYNCED attach rows THE
  /// selection names, cels by row — wherever the cursor stands, as a
  /// selection's blocks go (UI-R17 #2). None with no selection.
  ///
  /// 🗣️H101-Q1 (유저 2026-11-30): 「켠다 — 싱크 행의 지우기 = 그 블록의 그림
  /// 비우기」 — the cut's emptying without its bank: the same blocks, the
  /// same cels ([_picturesShownOn]), left the same blank ([emptyPictures]).
  /// ↩️A delete passed such a row over and, standing on one, sat dark — by
  /// a note of the first attach rows (「cel removal is out of v1 scope」)
  /// that no one had decided.
  Map<LayerId, List<FrameId>> get picturesADeleteEmptiesUnderTheBand {
    final band = _band;
    return band == null
        ? const {}
        : _picturesShownOn([
            for (final id in band.rows)
              if (band.lineOf[id]?.first.layer ?? _project.rangeLayerById(id)
                  case final row?)
                ...band.piecesOf(row),
          ]);
  }

  /// And with no selection: those of the block the timeline's cursor stands
  /// on ([timelinePlace]).
  Map<LayerId, List<FrameId>> get picturesADeleteEmptiesStanding {
    final place = timelinePlace;
    return place == null
        ? const {}
        : _picturesShownOn([
            (
              layer: place._row,
              start: place._index,
              endExclusive: place._index + 1,
            ),
          ]);
  }

  /// And of the cel [cel] of the synced attach row [row], wherever its base's
  /// blocks show it.
  Map<LayerId, List<FrameId>> picturesADeleteEmptiesOf(
    Layer row,
    FrameId cel,
  ) => _picturesShownOn([
    for (final MapEntry(key: start) in blocksShowing(row, cel))
      (layer: row, start: start, endExclusive: start + 1),
  ]);

  /// The cels whose pictures a press over [pieces] — each a row and the
  /// cells of it pressed, on its own axis, in the cut it is in — empties on
  /// the SYNCED attach rows among them, by row: the ones in the blocks it names there — those a paste over the
  /// same span hangs pictures in ([celsOfBlocksIn]) — that show something.
  /// Asked of the store's own word for an empty cel, which thaws none. None
  /// where no canvas stands to take a picture out of a cel, as none is hung
  /// without one ([_picturesTakenOn]); a row with none is not in the answer.
  Map<LayerId, List<FrameId>> _picturesShownOn(Iterable<_Piece> pieces) {
    if (_pixelEditing.coordinator == null) {
      return const {};
    }
    final store = _renderCaches.brushFrameStore;
    final shown = <LayerId, List<FrameId>>{};
    for (final (layer: row, :start, :endExclusive) in pieces) {
      final cut = _cutHolding(row.id);
      if (cut == null || !isSyncedAttachedLayer(row)) {
        continue;
      }
      final cels = [
        for (final cel in celsOfBlocksIn(
          attachedRowAsShown(row, cut.layers),
          from: start,
          until: endExclusive,
        ).toSet())
          if (_project
              .keysOfCel(cut, row.id, cel)
              .any(store.celHasRenderableContent))
            cel,
      ];
      if (cels.isNotEmpty) {
        shown[row.id] = cels;
      }
    }
    return shown;
  }

  /// Takes the [pictures] out of their cels, by row — each left a blank, as
  /// a copy of a blank block hangs one (F-545 ④, [_hangPicturesOn]) — in
  /// one undo step named [description]. The blocks, their cels, names and
  /// exposures stay: they are the base's.
  void emptyPictures(
    Map<LayerId, List<FrameId>> pictures, {
    required String description,
  }) {
    final coordinator = _pixelEditing.coordinator;
    if (coordinator == null) {
      return;
    }
    _project.historyManager.runAsOneStep(description, () {
      for (final MapEntry(key: row, value: cels) in pictures.entries) {
        // In the cut the row is in (I-73-cross-cut-sweep).
        final cut = _cutHolding(row);
        if (cut == null) {
          continue;
        }
        for (final key in cels.expand(
          (cel) => _project.keysOfCel(cut, row, cel),
        )) {
          _project.historyManager.execute(
            CelPictureReplaceCommand(
              coordinator: coordinator,
              frameKey: key,
              picture: _blankPictureAt(cut.canvasSize),
              cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
              description: description,
            ),
          );
        }
      }
    });
  }

  /// A picture with nothing on it, at [canvas]: what a copy of a blank block
  /// hangs in a synced row's cel (F-545 ④) and what a cut or a delete
  /// leaves in one (H101).
  CopiedPicture _blankPictureAt(CanvasSize canvas) =>
      (surface: BitmapSurface(canvasSize: canvas), notAsSaved: false);

  void cutRunAtCurrentFrame() => cutAt(timelinePlace);

  void cutAt(ClipboardPlace? place) {
    if (place == null || !canCutAt(place)) {
      return;
    }
    final frame = _drawingNamedAt(place);
    final clip = _clipToBank(place, frame);
    if (clip == null) {
      return;
    }
    final layer = place._row;
    // Asked of a row the copy banked alone: the words row, which banks
    // none, is no row the controller edits.
    late final run = _runAt(place);
    // ↩️F-277 (유저 2026-10-04): 「프레임 복사 붙여넣기시, 선택하지 않은채로
    // 그냥 블록에 선 채로 복사하면 붙여넣을때 1코마로 붙여넣는거처럼, 잘라내기도
    // 선택안하고 동일한 상황에서 잘라내면 1코마로 붙여넣도록」 — the cut banks
    // the clip a copy banks from the same press ([_clipToBank]): a
    // selection's run, or standing, ONE comma of the drawing.
    //
    // It read: 「⛔NOT copyFrameAtCurrentFrame: standing, a copy banks ONE
    // comma now (F-152) while this lifts the whole block — banking less than
    // it lifts would make it a delete (결정 14 ②ⓐ). A cut banks exactly what
    // it lifts.」 What 결정 14 ②ⓐ guards still stands where it was decided:
    // every ROW lifted is banked (below), and the DRAWING a standing cut
    // lifts is on the board, to come back. What stays behind is the block's
    // commas — as they do when the same block is copied.
    // What the cut empties on the rows whose blocks are their base's — read
    // off the row as the press found it, before anything is lifted.
    final emptied = _picturesACutEmpties(place);
    _bank(place: place, frame: frame, clip: clip);
    // 🚨결정 14 ②ⓐ — the lift takes every row the copy just banked, in ONE
    // undo. ⛔It reads the CLIPBOARD's rows rather than re-resolving the
    // band: the two must not be able to disagree about which rows were
    // taken, because a row lifted but not banked is work that cannot come
    // back — 「클립보드가 담지 않은 것을 들어내면 그건 삭제지 잘라내기가
    // 아니다」.
    final band = place._band;
    final banked = bankedRowLayerIds;
    // The spans it banked off the transition rows (F-715-Q1), read as the
    // press found them — lifted as the range delete lifts them.
    final spansTaken = _transitionHoldOf(place);
    final wordsTaken = _wordsUnder(place);
    var refreshOwed = false;
    // ONE undo for the cells and the keys beside them (one-band-no-lane-
    // tail-Q1) — each lane's keys lifted as the copy banked them.
    _project.historyManager.runAsOneStep('Cut frames', () {
      // 🗣️H75 ❌ (검증 2026-12-04): THE LIFT IS WRITTEN AS A DELETE IS —
      // the rows alone, NOT by the cut's law ([_splice], F-352). A lift
      // with nothing going back in leaves a hole ([spliceTimeline]: 「a
      // plain lift is a delete that happens to keep what it took」), and a
      // conte has none in its world: its write hands the frames to a
      // neighbour, as a delete's does. ↩️Committed by the cut's law, the
      // conte's first or last block cut drew its cut in (24 → 12) — the
      // row's end, or its first division, had moved with the hole — and
      // the first pulled the second panel's picture twelve frames ahead of
      // every other row, where the same blocks deleted kept the cut whole
      // (H75: 「제발 이런거 별개규칙 만들지않고 통일」).
      _controllers.timelineController.spliceRunsForLayers(
        runs: [
          for (final bankedLayerId in banked)
            // A conte line's every piece, each in its own cut — what its
            // row of the board holds (I-73-cross-cut-sweep).
            if (band?.lineOf[bankedLayerId] case final line?)
              for (final piece in line)
                (
                  layerId: piece.layer.id,
                  index: piece.start,
                  liftCount: piece.endExclusive - piece.start,
                  clip: null,
                  bornFrames: const <Frame>[],
                  bornSounds: const <AudioClip>[],
                )
            else
              (
                layerId: bankedLayerId,
                index: bankedLayerId == layer.id
                    ? run.index
                    : band!.startOn(bankedLayerId),
                liftCount: bankedLayerId == layer.id
                    ? run.count
                    : band!.length,
                clip: null,
                bornFrames: const <Frame>[],
                bornSounds: const <AudioClip>[],
              ),
          // ↩️An arm lifted the row stood on where the board came back with
          // no row — never, while a bank always took its anchor row (its
          // mutant survived, 2026-09-07). A band of keys and spans alone
          // banks none now (F-715), and that arm would lift the camera's
          // row, banked by nothing: 결정 14 ②ⓐ, a row lifted but not banked
          // is work that cannot come back. The rows lifted are the rows
          // banked.
        ],
        description: 'Cut frames',
      );
      // And the pictures of a row whose blocks are its base's (H101) — of
      // the rows banked alone, by the same law.
      // A conte line's pieces are banked under its row
      // (I-73-cross-cut-sweep).
      final bankedRows = {
        for (final id in banked) ...[
          id,
          for (final piece in band?.lineOf[id] ?? const <_Piece>[])
            piece.layer.id,
        ],
      };
      final taken = {
        for (final MapEntry(key: row, value: cels) in emptied.entries)
          if (bankedRows.contains(row)) row: cels,
      };
      if (taken.isNotEmpty) {
        emptyPictures(taken, description: 'Cut frames');
        refreshOwed = true;
      }
      if (band != null) {
        for (final row in _copiedFrame?.rows ?? const <_CopiedRow>[]) {
          if (row.keys case final keys?) {
            _laneVerbs.liftKeysOnRow(
              row.layerId,
              keys,
              start: band.startOn(row.layerId),
            );
          }
        }
        // And what it held on lanes alone, from the layers it was taken
        // off (Q3).
        for (final lanes in _copiedFrame?.lanesAlone ?? const <LanesAlone>[]) {
          _laneVerbs.liftKeysOnRow(
            lanes.layerId,
            lanes.keys,
            start: band.startOn(lanes.layerId),
          );
        }
      }
      _transitions.removeTransitionSpans(spansTaken);
      _conteWords.empty(wordsTaken, description: 'Cut frames');
    });
    band?.clear();
    if (refreshOwed) {
      _changes.refreshAfterCutCommand();
    }
    _changes.notifyChanged();
  }

  /// The track's transition row once [copied]'s spans are put down from
  /// where a paste on [place] starts on the track's axis ([_trackStartOf]),
  /// as far from it as they were from the band's first frame — over a band
  /// that sweeps the row, in place of the spans it holds there (「선택이
  /// 있으면 갈아끼우기」). Null where the paste changes nothing of it.
  ///
  /// 🗣️F-715-Q1: 「붙일 곳에서 안 맞는 스팬(O.L 인데 컷 경계가 없음 등)은
  /// 무시」 — a span is left out where it would not fire
  /// ([transitionSpanFires]: an O.L crossing no cut's boundary, a fade
  /// reaching past its own cut's), where it would lie over a span standing
  /// there, and pasted in the open cut where the cut may not edit it (an
  /// O.L, 유저 2026-09-26). The rest go down; the row is not moved. How many
  /// were left out is said with the rest of what had no place
  /// ([_leftWithNoRow]).
  _SpansPasted? _transitionRowPastedOn(
    ClipboardPlace place,
    Map<int, InstructionEvent> copied,
  ) {
    if (copied.isEmpty) {
      return null;
    }
    final track = _selection.activeTrack;
    final replaced = _transitionsUnder(place);
    final row = {
      for (final MapEntry(key: at, value: event)
          in track.transitionLayer.instructions.entries)
        if (!replaced.containsKey(at)) at: event,
    };
    final start = _trackStartOf(place);
    final inTheCut =
        place._band?.onTrack != true && place._panel == WorkingPanel.timeline;
    final laid = <int, InstructionEvent>{};
    for (final MapEntry(key: offset, value: event) in copied.entries) {
      final at = start + offset;
      final span = _transitions.transitionSpanOf(MapEntry(at, event));
      if ((!inTheCut || transitionEditableInCut(span.mark)) &&
          _firesOn(track, span) &&
          !_overlapsAny(at, event.length, row)) {
        laid[at] = event;
      }
    }
    return laid.isEmpty && replaced.isEmpty
        ? null
        : (row: {...row, ...laid}, leftOut: copied.length - laid.length);
  }

  /// Whether [span] fires for a cut of [track] ([transitionSpanFires]).
  static bool _firesOn(Track track, TransitionSpan span) =>
      cutSpansOf(track).any(
        (cut) => transitionSpanFires(
          span: span,
          cutStart: cut.startFrame,
          cutEnd: cut.endFrame,
        ),
      );

  /// Whether `[at, at + length)` overlaps a span of [row].
  static bool _overlapsAny(
    int at,
    int length,
    Map<int, InstructionEvent> row,
  ) => row.entries.any(
    (span) => frameRangesOverlap(
      span.key,
      span.key + span.value.length,
      at,
      at + length,
    ),
  );

  /// Whether [row] holds blocks of its own — all but a SYNCED attach row,
  /// which shows its base's.
  bool _ownsItsBlocks(LayerId row) => switch (_project.rowWrittenById(row)) {
    final layer? => !isSyncedAttachedLayer(layer),
    null => true,
  };

  void copyFrameAtCurrentFrame() => copyAt(timelinePlace);

  void copyAt(ClipboardPlace? place) {
    if (place == null || !canCopyAt(place)) {
      return;
    }
    final frame = _drawingNamedAt(place);
    if (_clipToBank(place, frame) case final clip?) {
      _bank(place: place, frame: frame, clip: clip);
    }
  }

  /// The clip a copy — or a 잘라내기 (F-277) — of [frame] on [layer] banks.
  ///
  /// 🚨★★WHAT A COPY BANKS DEPENDS ON WHETHER SOMETHING IS SELECTED
  /// (F-152, 유저 2026-09-16): 「프레임 복붙할때 그냥 그곳에 서있을떄
  /// 복사한거면 … 붙혀넣을때 1콤마로서 붙혀넣게. 해당 블록을 선택해서
  /// 복사하면 콤마 유지되도록」.
  ///
  /// • SELECTED — the selection's run, commas and gaps and all. That is
  ///   T3's rule (「프레임만 복붙이 아니라 코마까지 포함해서 블록 자체를
  ///   복붙한다는 느낌」), and selecting the block is how it is asked for.
  /// • STANDING — ONE cell of the drawing the cell SHOWS.
  ///
  /// ⚠️That second line is also F-140 (유저 2026-09-16: 「복사버튼이
  /// 작동하는건 좋은데 지금 붙여넣기해도 아무일 안일어나니까」). Standing on a
  /// hold's GHOST, the run was the ghost's span read off the GHOST-FREE row
  /// (F-134) — every cell of it empty — so the copy banked nothing while
  /// its button, lit by the drawing on screen, promised that drawing.
  /// [_oneCellOf] banks what is shown, a real cell, wherever it came from.
  ///
  /// ⚠️One comma of the DRAWING, not of the block: the memo, the dots and
  /// the edge properties are the BLOCK's ([TimelineExposure.memo] — 「re-
  /// exposing the same drawing gets its own」), and a hold edge riding
  /// along would ghost the paste past the one comma it was asked to be.
  ///
  /// ⛔The gate leaves no third case: a selection that misses this row
  /// stood the press down ([canCopyAt]) — null only standing on no drawing,
  /// which the gate stands down too.
  TimelineClipRow? _clipToBank(ClipboardPlace place, Frame? frame) =>
      switch ((place._band, frame)) {
        (final band?, _) => _bandRunOf(place._row, band),
        (null, final frame?) => _oneCellOf(
          frame.id,
          saying: _sayingOf(place._row, frame.id),
        ),
        // The words row's panel, stood on: its words, and no cell.
        (null, null) when _holdsBesidesCels(place) => _runCopiedOff(
          place._row,
          index: place._index,
          count: 1,
        ),
        (null, null) => null,
      };

  /// One comma of [frameId] — the whole clip a copy or a cut with nothing
  /// selected banks — [saying] what the drawing's blocks say.
  ///
  /// 🗣️I-72-direction-link: on a direction row that is the DRAWING's, not
  /// only the block's — it names the drawing (`linkNameOfWriting`), and a
  /// drawing's blocks say one thing. Banked bare, a linked paste laid a
  /// block saying nothing on a drawing saying A → B, and a copy of its own
  /// lost what it says with its ends (Q1's note: 「시작이름 끝이름만
  /// 없음으로 태어나게」 — the ends only).
  static TimelineClipRow _oneCellOf(
    FrameId frameId, {
    ExposureInstruction? saying,
  }) => TimelineClipRow.untimed(_commaOf(frameId, saying: saying));

  static TimelineExposure _commaOf(
    FrameId frameId, {
    required ExposureInstruction? saying,
  }) => TimelineExposure.drawing(frameId, length: 1, instruction: saying);

  /// [cels] of [row], each one comma and one after the other, in a run of
  /// [cells] — [timed] unless it is the one cel a copy takes in all, which is
  /// then the copy of it stood on ([_oneCellOf]).
  static TimelineClipRow _celsInTurn(
    Layer row,
    List<FrameId> cels, {
    required int cells,
    required bool timed,
  }) => TimelineClipRow(
    exposures: {
      for (final (at, cel) in cels.indexed)
        at: _commaOf(cel, saying: _sayingOf(row, cel)),
    },
    length: cells,
    timed: timed,
  );

  /// The rows a copy of [cels] takes, as a band over them would: from the
  /// first that holds one to the last, in the order the timeline draws them,
  /// each with those of its own in the order its blocks show them.
  ///
  /// 🗣️F-765-Q15 b (유저 2027-01-01): 「고른 셀을 한 코마씩 차례로」 — 「이거도
  /// 되네 싶은 느낌이 들도록 다양한 동작을 직관적으로 가능하게만드는게 목표」.
  /// A cel box has no time of its own, so each is one comma; all else — where
  /// it lands, what is there already, the rows under the one stood on — is
  /// the paste's own law, the clip being one a band could have taken.
  /// ↩️The one pressed was copied, whatever was selected with it.
  List<({Layer row, List<FrameId> cels})> _rowsOfCels(
    Iterable<CelNodeHeld> cels,
  ) {
    final held = <LayerId, Set<FrameId>>{};
    for (final (:row, :cel, at: _) in cels) {
      (held[row] ??= {}).add(cel);
    }
    if (held.isEmpty) {
      return const [];
    }
    final drawn = {
      for (final row
          in rowsDrawnIn?.call(WorkingPanel.timeline) ??
              const <TimelineRowAddress>[])
        ?row.blockLayerId,
    }.toList();
    final at = [for (final row in held.keys) drawn.indexOf(row)]..sort();
    final rows = at.first < 0
        ? held.keys
        : drawn.sublist(at.first, at.last + 1);
    return [
      for (final id in rows)
        if (_project.rangeLayerById(id) case final row?
            when row.kind.takesAuthoredCels)
          (
            row: row,
            cels: [
              for (final shown in celsFirstShownIn(row))
                if (held[id]?.contains(shown.cel) ?? false) shown.cel,
            ],
          ),
    ];
  }

  /// The drawings a copy of [cels] takes ([drawingsTakenAt]).
  List<(LayerId, FrameId)> drawingsOfCels(Iterable<CelNodeHeld> cels) => [
    for (final (:row, cels: own) in _rowsOfCels(cels))
      for (final cel in own) (row.id, cel),
  ];

  /// The pictures it reads ([takeAheadAt]).
  WorkAhead takeAheadOfCels(Iterable<CelNodeHeld> cels) =>
      _aheadOf(drawingsOfCels(cels));

  bool canCopyCels(Iterable<CelNodeHeld> cels) =>
      drawingsOfCels(cels).isNotEmpty;

  /// Copies [cels], each itself ([_rowsOfCels]).
  void copyCels(Iterable<CelNodeHeld> cels) {
    final taken = _rowsOfCels(cels);
    final each = [for (final it in taken) it.cels.length];
    final rows = [
      for (final (:row, cels: own) in taken)
        _copiedRowFor(
          row,
          _celsInTurn(row, own, cells: each.max, timed: each.sum > 1),
        ),
    ];
    final first = taken.indexWhere((it) => it.cels.isNotEmpty);
    if (first < 0) {
      return;
    }
    _hold(
      rows[first],
      frame: taken[first].row.frameById(taken[first].cels.first),
      rows: rows,
    );
  }

  /// What the blocks of [drawing] on [row] say — one thing, as the drawing
  /// is (`Instructions.upsertInstructionEventAt` says it on all of them).
  static ExposureInstruction? _sayingOf(Layer row, FrameId drawing) {
    for (final entry in row.timeline.values) {
      if (!entry.ghost && entry.frameId == drawing) {
        return entry.instruction;
      }
    }
    return null;
  }

  /// Puts [clip] on the board as the copy of [frame] on [layer] — the
  /// half a copy and a 잘라내기 share, clip and all ([_clipToBank]).
  /// ↩️The clip used to differ: a cut banked the whole run it lifts (결정 14
  /// ②ⓐ — 「클립보드가 담지 않은 것을 들어내면 그건 삭제지 잘라내기가
  /// 아니다」) where a standing copy banked one comma. F-277 made the two one
  /// ([cutRunAtCurrentFrame]).
  void _bank({
    required ClipboardPlace place,
    required Frame? frame,
    required TimelineClipRow clip,
  }) {
    final layer = place._row;
    final taken = _copiedRowFor(
      layer,
      clip,
      band: place._band,
      keys: _laneVerbs.bandKeysOf(layer.id),
    );
    // 🚨결정 14 ②ⓐ — the board takes EVERY swept row, in the band's order
    // ([_seatsOf]), and each the keys the band holds on its lanes
    // (one-band-no-lane-tail-Q1).
    final rows = [
      for (final seat in _seatsOf(place))
        if (seat.id == layer.id) taken else _bandRowOf(seat, place._band!),
    ];
    _hold(
      taken,
      frame: frame,
      rows: rows,
      besides: (
        beganOverItsRows: switch (place._band) {
          final band? when band.rows.isNotEmpty =>
            _celRowOf(band, band.rows.first) == null,
          _ => false,
        },
        lanesAlone: _laneVerbs.bandKeysBesides({
          for (final row in rows) row.layerId,
        }),
        transitions: {
          for (final MapEntry(key: at, value: event)
              in _transitionsUnder(place).entries)
            at - _trackStartOf(place): event,
        },
        words: [for (final block in _wordsUnder(place)) block.words],
      ),
    );
  }

  /// Puts [rows] in the hand as the copy of [frame] on the row of [taken],
  /// one of them where that row takes cels, with what was copied [besides]
  /// them.
  void _hold(
    _CopiedRow taken, {
    required Frame? frame,
    required List<_CopiedRow> rows,
    _BesidesTheRows besides = _noneBesides,
  }) {
    _board._take(_CopiedFrameReference(
      from: this,
      layerId: taken.layerId,
      frameId: frame?.id,
      frameName: frame?.name,
      inOne: switch (_cutHolding(taken.layerId)) {
        final cut? when frame != null =>
          (_celsInOne..askAgain()).of(cut, taken.layerId, frame.id),
        _ => null,
      },
      clip: taken.clip,
      cels: taken.cels,
      sounds: taken.sounds,
      rows: rows,
      beganOverItsRows: besides.beganOverItsRows,
      lanesAlone: besides.lanesAlone,
      transitions: besides.transitions,
      words: besides.words,
      names: _crossing.namesOf(
        media: {
          for (final row in rows)
            for (final sound in row.sounds) sound.filePath,
        },
        terms: termsSpelledBy([
          for (final row in rows) ...row.clip.exposures.values,
        ]),
      ),
    ));
    _changes.notifyChanged();
  }

  /// Whether a paste here must first HOLD the bytes of media the copy
  /// carries from another project — the UI's cue for its wait window
  /// (F-53: every wait has one).
  @override
  bool get pasteMustHoldMedia =>
      _held.mustHold(_copiedFrame);

  /// Holds them — as carries of THIS project's own, staged before anything
  /// records them ([MediaCrossing.holdCarried]) — for the next paste of the
  /// copy.
  @override
  Future<void> holdWhatThePasteBrings() => _held.hold(_copiedFrame);

  /// ㉕: the copied cel's content here, as a cel of its own.
  ///
  /// 🚨★★★ 유저 #4 (2026-08-14): 「프레임블록 복사하고 **다른 애니메이션행 등
  /// 이동가능한행에 붙혀넣기 불가.** 이런 붙혀넣기같은건 **같은 섹션 등
  /// 허용되는곳이라면 가능하도록**」.
  ///
  /// ⛔It used to delegate to the LINKED gate, which asks 「is that cel in
  /// THIS row」 — and for a link that question is the right one, because a
  /// link means *the same cel* and a cel belongs to a layer. This verb
  /// MINTS a cel, so the question does not apply to it: it asks whether
  /// this row can hold an authored drawing at all, which is what
  /// 「허용되는곳」 names.
  ///
  /// ⚠️Reachable only because the clipboard carries its cels by value
  /// (유저 #3's fix) — a cross-row paste has no source in `layer.frames` by
  /// definition, so this and that are one change made in two steps.
  ///
  /// ⛔The stand-downs are the AUTHORING ones and are shared with
  /// [FrameVerbs.canCreateDrawingAtCurrentFrame] deliberately; what is NOT shared is
  /// its block-start refusal, which exists because there is nothing there
  /// to divide — a paste inserts rather than divides.
  ///
  /// ↩️"Shared" was four conditions spelled a second time here, and the
  /// copy had gone stale: F-98 let a picture row standing EMPTY be authored
  /// into ([rowTakesNewCels]) while this door kept turning every image row
  /// away by kind. It asks the one answer now, which is what opens
  /// image-row-cut-paste (유저 2026-10-04): an empty picture row takes a
  /// paste — the clip's first picture ([_pasteRun]).
  bool get canPasteIndependentFrameAtCurrentFrame =>
      canPasteIndependentAt(timelinePlace);

  bool canPasteIndependentAt(ClipboardPlace? place) {
    // The paste lands on the row the press stands on, and its band rung
    // serves only a band that covers that row (`replaced` in [_pasteRun] —
    // 「복붙은 선택하고 붙여넣기가 기본」). A band naming other rows makes it
    // a plain insert on a row the user never swept, and the highlight then
    // stays put, because the clear runs on the replacing path alone.
    if (place == null || place._bandMissesTheRow) {
      return false;
    }
    final copied = _copiedFrame;
    if (copied == null) {
      return false;
    }
    // 🗣️F-556: every row the paste lands on answers ([_landingsOn]), not the
    // one the sweep began on — the paste lands on them all. ↩️The row stood
    // on answered for the band, so a band begun on a synced row went dark
    // over a cel row that takes the copy.
    final landings = _landingsOn(place, copied, independent: true);
    return landings.any(_takesTheCopy) ||
        _laysBesidesCells(place, copied, landings) ||
        _wordsLaidBy(place, copied.words).isNotEmpty;
  }

  /// Whether a paste of [copied] on [place] puts down anything besides its
  /// cells — keys on lanes ([_keysLaidBy]), transition spans
  /// ([_transitionRowPastedOn]): what lights it where no row takes the
  /// cells, as on a board of keys and spans alone, or stood on the
  /// camera's row.
  ///
  /// 🗣️F-715: 「붙여넣을때 불가능한 행이나 상황이면 무시」 — the cells are
  /// what is ignored there, not the paste. ↩️Only where no row was a
  /// landing at all (my call, 2026-12-16): a row refusing the cells once
  /// a landing — a reference row's, one under a conte's floor — went dark
  /// where one refused before, holding its picture, lit; one refusal
  /// answered two ways, and no pin told them apart (mutant Q3).
  bool _laysBesidesCells(
    ClipboardPlace place,
    _CopiedFrameReference copied,
    List<_PasteLanding> landings,
  ) =>
      _keysLaidBy(place, copied, landings).isNotEmpty ||
      _transitionRowPastedOn(place, copied.transitions) != null;

  /// Whether [landing]'s row takes its row of the board by an independent
  /// paste.
  bool _takesTheCopy(_PasteLanding landing) {
    // A row a paste makes no cel on takes the copy's pictures in the blocks
    // it shows (F-545 · F-593, [blocksLandAsPicturesOn]).
    if (landing.hangsPictures) {
      return _picturesTakenOn(landing).isNotEmpty;
    }
    // The row's half of every door that makes a cel ([rowTakesNewCels]): a
    // direction row pastes blocks like every cel row (its span rides the
    // block it is, R27); a reference row's picture comes from the library;
    // an IMAGE row standing empty takes ONE cel. ↩️One holding its picture
    // took one where a selection lifted it ([_onceLifted]) — it hangs the
    // picture now, lifted or not.
    return rowTakesNewCels(landing.target) && _onRoomFor(landing);
  }

  /// The cells a selection lifts out of [landing]'s row — null with none up.
  static ({int index, int count})? _liftOf(_PasteLanding landing) =>
      landing.at.liftCount == 0
      ? null
      : (index: landing.at.index, count: landing.at.liftCount);

  /// Whether a cel may land where [landing] puts the clip on its row, on
  /// that row's own axis: at or past the row's floor — a conte's held-back
  /// のりしろ is no room (F-339, [layerBlockFloor]). ↩️Asked of the cursor
  /// on the row stood on, for every row a band held (F-556).
  static bool _onRoomFor(_PasteLanding landing) =>
      landing.at.index >= layerBlockFloor(landing.target);

  void pasteIndependentFrameAtCurrentFrame() =>
      pasteIndependentAt(timelinePlace);

  void pasteIndependentAt(ClipboardPlace? place) {
    final copiedFrame = _copiedFrame;
    if (place == null ||
        copiedFrame == null ||
        !canPasteIndependentAt(place)) {
      return;
    }
    _pasteRun(place: place, copied: copiedFrame, independent: true);
  }

  /// 링크 붙여넣기. Null when it pasted, or had nothing to do.
  ///
  /// 🗣️I-71 (유저 2026-10-05): 「해당행동시 기존에 이름 존재한다면 링크시킬지
  /// 묻는것도 띄우고」. On a row the copy was not taken from, a pasted block
  /// whose name the row already holds shows the row's OWN drawing of that
  /// name and the copied picture is not brought ([ClipLanding.sameNames]) —
  /// so where that would happen and [joinTakenNames] was not given, this
  /// writes NOTHING and hands back what it would join, for the caller to ask
  /// about once. The rename's own contract ([FrameVerbs.renameSelectedFrame]:
  /// the conflict comes back 「without mutating so the caller can offer to
  /// link instead」).
  LinkedPasteJoins? pasteLinkedFrameAtCurrentFrame({
    bool joinTakenNames = false,
  }) => pasteLinkedAt(timelinePlace, joinTakenNames: joinTakenNames);

  LinkedPasteJoins? pasteLinkedAt(
    ClipboardPlace? place, {
    bool joinTakenNames = false,
  }) {
    final copiedFrame = _copiedFrame;
    if (place == null || copiedFrame == null || !canPasteLinkedAt(place)) {
      return null;
    }
    if (!joinTakenNames) {
      final joins = _joinsOf(place, copiedFrame);
      if (joins.isNotEmpty) {
        return joins;
      }
    }
    _pasteRun(place: place, copied: copiedFrame, independent: false);
    return null;
  }

  /// Whether a 링크 붙여넣기 has anything to do with [landing]'s row of the
  /// board on its row, one it was NOT copied from — the name-keeping paste
  /// (I-71).
  ///
  /// It makes drawings there, so the row has to take them
  /// ([rowTakesNewCels]) and to WEAR the copy's names ([wearsNamesOf]): a
  /// direction row's are written by what its blocks say, every other row's
  /// by a hand. And the copy has to be one of NAMED drawings — with no name
  /// to keep, the press would be the independent paste under another
  /// button, and that button alone is lit (F-115, said of the SE row:
  /// 「링크붙여넣기의 차이점이 없기때문」).
  /// ↩️A direction row wore none (유저 2026-09-12: 「이름없으면
  /// 독립적인거니까」) until its blocks linked by what they say
  /// (I-72-direction-link).
  ///
  /// F-556: the board's row that lands here is asked, as the paste asks it
  /// ([_linkLandingOf]). ↩️The row the copy's sweep began on was.
  bool _keepsNamesOn(_PasteLanding landing) {
    final row = _onceLifted(landing.target, _liftOf(landing));
    return rowTakesNewCels(row) &&
        landing.linkable &&
        landing.cels.any((cel) => cel.name != null) &&
        wearsNamesOf(row, landing.cels);
  }

  /// 결정 14 ②ⓐ×③ⓐ — EVERY ROW a paste on [layer] lands on, each with the
  /// row of the board it receives.
  ///
  /// A ONE-row clip goes to every target (③ⓐ: 「모든 행에 같은 것을」). A
  /// clip that already holds several rows pairs with them IN ORDER — there
  /// is no other reading that preserves what was copied — and the pairing
  /// stops when the board runs out, because a target with no row to receive
  /// has nothing to be given.
  List<_PasteLanding> _landingsOn(
    ClipboardPlace place,
    _CopiedFrameReference copied, {
    required bool independent,
  }) {
    final board = copied.rows;
    final band = place._band;
    final landings = <_PasteLanding>[];
    for (final (i, target) in _pasteSeatsOf(place, copied).indexed) {
      if (board.length > 1 && i >= board.length) {
        break;
      }
      // The board's rows meet the seats in the band's order ([_seatsOf]) —
      // the pictures live on rows.
      final mine = board[board.length <= 1 ? 0 : i];
      // A row that does not take what was copied keeps its seat and takes
      // nothing — a sound's blocks on a picture's row, or a picture's on a
      // sound's (F-609, [rowTakesCopiesOf]) — as does a row stood on that
      // takes no cels ([_pasteSeatsOf]).
      if (target == null ||
          !rowTakesCopiesOf(target, playsSound: mine.playsSound)) {
        continue;
      }
      // A picture row the selection leaves holding its picture has no room
      // for a block — it keeps its SEAT, [i], and a link lands nothing
      // there. Asked of the anchor too: its gate asked the same
      // ([canPasteLinkedAt]). An independent paste lays no block on it: it
      // hangs the clip's picture in the one it holds (F-593).
      // A band over two cuts' conte line: the clip goes into each cut's
      // piece of it ([_landingsOnLine], Q5).
      final line = band?.lineOf[target.id];
      if (line != null && line.length > 1) {
        landings.addAll(
          _landingsOnLine(line, mine, copied, independent: independent),
        );
        continue;
      }
      final lift = _liftOn(band, target);
      final hangs = independent && blocksLandAsPicturesOn(target);
      if (!hangs && _holdsAPictureOnceLifted(target, lift)) {
        continue;
      }
      // ⛔A selection REPLACES what it covers; with none, nothing comes out.
      // 「뭘 선택하든 덮어써버리면 선택범위를 조절하는 의미가 통째로 사라지잖아」
      //
      // F-115: with nothing selected the clip goes in at the cursor ON THE
      // ROW'S OWN AXIS ([ClipboardPlace]) — a track-owned SE row keys the
      // track's frames, and the cut-local index landed it on an earlier
      // cut's. Each row places the band's start on ITS OWN axis ([_band]):
      // two rows swept together need not key the same frames.
      landings.add(
        mine._landingOn(
          target,
          copied,
          at: lift == null
              ? (index: _startOn(place, target.id), liftCount: 0)
              : (index: lift.index, liftCount: lift.count),
          hangs: hangs,
        ),
      );
    }
    return independent ? landings : _theSameDrawingsFirst(landings);
  }

  /// [landings] of a link, the same drawings come back first: a row linked
  /// with theirs finds them under their names, and makes none of its own.
  static List<_PasteLanding> _theSameDrawingsFirst(
    List<_PasteLanding> landings,
  ) => [
    for (final first in const [true, false])
      for (final landing in landings)
        if ((_linkLandingOf(landing) == ClipLanding.sameDrawings) == first)
          landing,
  ];

  /// What [band] lifts off [target]: its frames on the row's own axis, or
  /// — on a conte line's one piece — that piece (I-73-cross-cut-sweep).
  /// Null with no band.
  static ({int index, int count})? _liftOn(
    _ClipboardBand? band,
    Layer target,
  ) {
    if (band == null) {
      return null;
    }
    return switch (band.lineOf[target.id]) {
      [final piece] => (
        index: piece.start,
        count: piece.endExclusive - piece.start,
      ),
      _ => (index: band.startOn(target.id), count: band.length),
    };
  }

  /// [mine] landing on a conte [line] of more than one piece — a band over
  /// two cuts' conte that it replaces.
  ///
  /// 🗣️I-73-cross-cut-sweep-Q5 (유저 2026-12-02 → a): 「경계 자리 그대로
  /// 나눠 넣는다」 — each piece takes as many of the clip's cells as it
  /// covers, from where it starts in the band, and the last the rest: a clip
  /// as long as the band leaves every cut its length and its boundary where
  /// it was. A block across a boundary is cut there, as a copy cuts a block
  /// across its band's edge ([captureTimelineRun]).
  List<_PasteLanding> _landingsOnLine(
    List<_Piece> line,
    _CopiedRow mine,
    _CopiedFrameReference copied, {
    required bool independent,
  }) {
    final landings = <_PasteLanding>[];
    var from = 0;
    for (final (index, piece) in line.indexed) {
      final count = piece.endExclusive - piece.start;
      final landing = mine._landingOn(
        piece.layer,
        copied,
        at: (index: piece.start, liftCount: count),
        hangs: independent && blocksLandAsPicturesOn(piece.layer),
      );
      if (!landing.hangsPictures &&
          _holdsAPictureOnceLifted(
            piece.layer,
            (index: piece.start, count: count),
          )) {
        continue;
      }
      final whole = landing.clip;
      final takes = index == line.length - 1
          ? (whole.length - from).clamp(0, whole.length)
          : (whole.length - from).clamp(0, count);
      landings.add(
        _partOf(
          landing,
          from == 0 && takes == whole.length
              ? whole
              : captureTimelineRun(
                  timeline: whole.exposures,
                  index: from,
                  count: takes,
                ),
          line: line,
          first: index == 0,
        ),
      );
      from += count;
    }
    return landings;
  }

  /// [landing] taking [part] of its clip — its cels and sounds the ones
  /// [part] shows — on a piece of the conte [line] ([first] its first).
  ///
  /// A link lands the SAME drawings where the piece holds every one the part
  /// shows, as on the row they were copied from; where another piece of the
  /// line holds one, the part is a copy from that row ([_linkLandingOf]). A
  /// drawing is its row's — a cut's conte row never shows another cut's.
  static _PasteLanding _partOf(
    _PasteLanding landing,
    TimelineClipRow part, {
    required List<_Piece> line,
    required bool first,
  }) {
    final shown = {
      for (final exposure in part.exposures.values) ?exposure.frameId,
    };
    final heldElsewhere = line
        .where(
          (piece) =>
              piece.layer.id != landing.target.id &&
              piece.layer.frames.any((cel) => shown.contains(cel.id)),
        )
        .firstOrNull;
    final fromTheLine = line.any((piece) => piece.layer.id == landing.source);
    return (
      target: landing.target,
      row: landing.row,
      at: landing.at,
      hangsPictures: landing.hangsPictures,
      source: !fromTheLine
          ? landing.source
          : heldElsewhere?.layer.id ?? landing.target.id,
      linkable: landing.linkable,
      keys: first ? landing.keys : null,
      clip: part,
      cels: [
        for (final cel in landing.cels)
          if (shown.contains(cel.id)) cel,
      ],
      sounds: [
        for (final sound in landing.sounds)
          if (shown.contains(sound.frameId)) sound,
      ],
      pictures: landing.pictures,
      handwriting: landing.handwriting,
    );
  }

  /// How [landing]'s row of the board lands by a 링크 붙여넣기: the SAME
  /// drawings on the row it was copied from; on any other, its names kept
  /// (I-71) — where the copy is one of drawings and the row wears names
  /// ([_keepsNamesOn]) — and else as drawings of the row's own.
  static ClipLanding _linkLandingOf(_PasteLanding landing) =>
      landing.target.id == landing.source
      ? ClipLanding.sameDrawings
      : landing.linkable && wearsNamesOf(landing.target, landing.cels)
      ? ClipLanding.sameNames
      : ClipLanding.ownDrawings;

  /// [cels] of the board as they land by [how]: as they were copied — the
  /// same drawings with the layers their pictures were left in
  /// ([ProjectRepository.layersLastHeldIn]).
  List<Frame> _celsLandingAs(ClipLanding how, List<Frame> cels) =>
      how != ClipLanding.sameDrawings
      ? cels
      : [
          for (final cel in cels)
            cel.copyWith(
              layers: _project.repository.layersLastHeldIn(cel.id),
            ),
        ];

  /// What a 링크 붙여넣기 of [copied] on [place] would JOIN, by row: the
  /// row's own drawings that already answer to a name being pasted
  /// ([drawingsHeldUnderTheNamesOf]) — and the names of the keys it puts on
  /// the row's lanes ([_keysLaidBy]) that they hold at another value
  /// ([LaneVerbs.keyNamesJoinedOnRow]). Empty when it links nothing by name.
  LinkedPasteJoins _joinsOf(
    ClipboardPlace place,
    _CopiedFrameReference copied,
  ) {
    final landings = _landingsOn(place, copied, independent: false);
    final banks = BanksAsTheyFill(_project);
    final held = {
      for (final landing in landings)
        landing.target.id: _heldOn(landing, banks),
    };
    final keyNames = <LayerId, Set<String>>{};
    for (final (:row, :keys, :at) in _keysLaidBy(place, copied, landings)) {
      (keyNames[row] ??= {}).addAll(
        _laneVerbs.keyNamesJoinedOnRow(row, keys, at: at),
      );
    }
    return [
      for (final row in {...held.keys, ...keyNames.keys})
        if ((held[row] ?? const []).isNotEmpty ||
            (keyNames[row] ?? const {}).isNotEmpty)
          (
            layerId: row,
            held: held[row] ?? const [],
            keyNames: keyNames[row] ?? const {},
          ),
    ];
  }

  /// The drawings of [landing]'s row a 링크 붙여넣기 would show under the
  /// names it pastes ([_joinsOf]) — none on a SYNCED row, which no link lands
  /// on ([rowHoldsLinks]).
  ///
  /// The row is asked as [banks] fills, and fills it. The very drawing pasted
  /// there, held on a row linked with its own or come in this press, is not
  /// told of: nothing is left out for it, as on its own row.
  List<FrameId> _heldOn(_PasteLanding landing, BanksAsTheyFill banks) {
    final how = _linkLandingOf(landing);
    if (!_ownsItsBlocks(landing.target.id) || how == ClipLanding.ownDrawings) {
      return const [];
    }
    final row = (clip: landing.clip, cels: landing.cels);
    final held = how == ClipLanding.sameNames
        ? drawingsHeldUnderTheNamesOf(banks.filled(landing.target), row)
        : const <FrameId, FrameId>{};
    banks.came(landing.target.id, celsShownIn(row), joining: held);
    return {
      for (final MapEntry(key: cel, value: holder) in held.entries)
        if (holder != cel) holder,
    }.toList();
  }

  /// Every row's keys a paste of [copied] on [place] lays: each landing's
  /// beside its cells ([landings]), and what the copy held on lanes alone
  /// on the row of the cut stood in that is theirs
  /// ([LaneVerbs.rowOfLanesAlone]) — from where the paste starts there, as
  /// far from it as they were from the band's first cell (🗣️
  /// one-band-no-lane-tail-Q3's option: 「띠 첫 칸에서의 간격 그대로」), the
  /// frames they span replaced: no cell of that row moves, so none of its
  /// keys past them does (타임라인/콘티's call, 2026-10-28 — a paste that
  /// put them in would push its keys off the cells they key). The same goes
  /// for a row a paste hangs pictures in, whose cells it moves none of
  /// ([blocksLandAsPicturesOn]).
  List<_KeysLanding> _keysLaidBy(
    ClipboardPlace place,
    _CopiedFrameReference copied,
    List<_PasteLanding> landings,
  ) => [
    for (final landing in landings)
      if (landing.keys case final keys?)
        (
          row: landing.target.id,
          keys: keys,
          at: _ownsItsBlocks(landing.target.id) && !landing.hangsPictures
              ? landing.at
              : (index: landing.at.index, liftCount: keys.length),
        ),
    for (final lanes in copied.lanesAlone)
      if (_laneVerbs.rowOfLanesAlone(lanes) case final row?)
        (
          row: row,
          keys: lanes.keys,
          at: (index: _startOn(place, row), liftCount: lanes.keys.length),
        ),
  ];

  /// Where a paste on [place] starts on [row]'s own axis: the band's start
  /// there, or the cursor.
  int _startOn(ClipboardPlace place, LayerId row) =>
      place._band?.startOn(row) ?? _onItsOwnAxis(_trackStartOf(place), row);

  /// The rows a paste at [place] of a clip [rows] rows deep lands on: a
  /// band's seats ([_seatsOf]); with none, the row stood on and the rows
  /// below it as its panel draws them ([_rowsBelow]), as many as the clip
  /// holds — the cell stood on is the clip's top left.
  ///
  /// 🗣️a-band-over-a-conte-row-and-its-sync-row-pastes-one-row-Q1 (유저
  /// 2026-12-03 → a): 「서 있는 행부터 아래로 펼친다」 — the clip's top row
  /// on the row stood on, the next on the row below, in screen order; each
  /// row takes it by its own law (a synced row hangs pictures, the conte
  /// keeps the conte's), and the clip stops where the rows do. Any row of
  /// either panel alike. ↩️The row stood on took the clip's first row alone:
  /// 「붙여넣기 하면 같은 행에서 복사한 것만」.
  ///
  /// ⚠️「Below」 is the ↑/↓ walk's: on the X-sheet that is the same stack
  /// turned (`adjacentDisplayedRow`) — my reading, not the user's words.
  ///
  /// A band's top row may hold no cels — swept from the camera row down, it
  /// is no row of the clip ([_CopiedFrameReference.beganOverItsRows]).
  /// Stood on such a row again, the clip's rows are all below it: the first
  /// on the first there that takes cels. ↩️The first was seated on the row
  /// stood on, which takes none, and every one after it a row too low — the
  /// camera's keys came down and the drawings under them did not, unsaid
  /// (card `a-band-from-the-camera-row-pasted-on-it-loses-its-drawings`).
  List<Layer?> _pasteSeatsOf(
    ClipboardPlace place,
    _CopiedFrameReference copied,
  ) {
    final rows = copied.rows.length;
    // A band's keys and spans banked with no cel row under it (F-715): a
    // clip no rows deep seats none.
    if (rows == 0) {
      return const [];
    }
    // A band that misses the row stood on never gets here
    // ([ClipboardPlace._bandMissesTheRow]).
    if (place._band != null) {
      return _seatsOf(place);
    }
    // The row stood on keeps the clip's top row's seat — and takes nothing
    // where it takes no cels ([_seatsOf]): the rows below take the rows
    // after it, as they would under a cel row.
    final stood = _seatsOf(place).firstOrNull;
    return stood == null && copied.beganOverItsRows
        ? _rowsBelow(place).take(rows).toList()
        : [stood, ..._rowsBelow(place).take(rows - 1)];
  }

  /// The rows under the one [place] stands on, as its panel draws them
  /// ([rowsDrawnIn]), that hold cels — the rows a band seats ([_seatsOf]):
  /// a lane, a folder or the V row takes no row of a clip.
  List<Layer> _rowsBelow(ClipboardPlace place) {
    final drawn = rowsDrawnIn?.call(place._panel) ?? const [];
    final stoodAt = place._stoodAt;
    final stood = stoodAt == null ? -1 : drawn.indexOf(stoodAt);
    return stood == -1
        ? const []
        : _celRowsAmong(drawn.skip(stood + 1), place._panel);
  }

  List<Layer> _celRowsAmong(
    Iterable<TimelineRowAddress> drawn,
    WorkingPanel panel,
  ) => [
    for (final row in drawn)
      if (_layerDrawnBy(panel, row) case final layer?
          when layer.kind.takesAuthoredCels)
        layer,
  ];

  /// The rows [panel] draws that hold cels, top to bottom — what a pixel
  /// clip's rows are laid down ([PixelVerbs]), as this clipboard's are
  /// ([_rowsBelow]).
  List<LayerId> celRowsDrawn(WorkingPanel panel) => [
    for (final layer in _celRowsAmong(
      rowsDrawnIn?.call(panel) ?? const [],
      panel,
    ))
      layer.id,
  ];

  /// The layer [row] of [panel] shows where the press stands: on the conte
  /// panel a projection row's layer of the cut stood in (I-73), else the
  /// row's own.
  Layer? _layerDrawnBy(WorkingPanel panel, TimelineRowAddress row) {
    final cut = _project.activeCutOrNull;
    if (panel == WorkingPanel.storyboard && cut != null) {
      if (projectedRowOf(cut, row) case final layer?) {
        return layer;
      }
    }
    return switch (row.blockLayerId) {
      final id? => _project.rangeLayerById(id),
      null => null,
    };
  }

  /// 🚨★★★ BOTH pastes, because they differ in ONE thing.
  ///
  /// 유저 확정: 「링크 붙여넣기 = 겸용(링크) 생성 · 독립 붙여넣기 = 그냥 복제」.
  /// That is the only difference — which cel the exposures end up pointing
  /// at — so the PLACEMENT is written once. Where the two used to share a
  /// private helper they now share the splice itself, and 「선택이 있으면
  /// 갈아끼우기, 없으면 끼워넣기」 is the same sentence for both.
  ///
  /// ⚠️A cel is minted PER SOURCE CEL, not per cell: a clip holding one
  /// drawing exposed three times pastes as one new drawing exposed three
  /// times. Minting per cell would quietly unlink a block from itself.
  /// 결정 14 ②ⓐ×③ⓐ — the rows a copy at [place] takes and a paste on it
  /// lands on, IN THE BAND'S ORDER: the row the press stands on where the
  /// band sweeps it, and every other row the band names minus the ones that
  /// cannot hold what is being pasted.
  ///
  /// The row stood on alone where no band covers it, which is what keeps
  /// the single-row copy and paste on the same code path instead of beside
  /// it.
  ///
  /// 🗣️F-556 (유저 2026-11-04): 「뭘 어떻게 선택하든 선택범위로 선택하면
  /// 동작하도록 하는게 규칙」. ↩️The row stood on came first and the rest
  /// after it — and a sweep stands the press on the row it began on. So a
  /// band copied from its lower row and pasted on one swept from its upper
  /// row paired each row's run with the other row: where the hand began
  /// decided which row got what.
  ///
  /// ↩️F-545: a SYNCED attach row was passed over, having no timing of its
  /// own — a paste's cells written into it are taken straight back out by
  /// the next normalize. It takes its seat now: a copy takes the pictures
  /// it shows, a paste hangs pictures in its cels ([_picturesTakenOn]).
  ///
  /// 🗣️image-row-cut-paste-Q1 (유저 2026-10-07): 「밴드도 이미지 행을
  /// 다룬다 — 그림이 있어도 갈아끼운다」 — a PICTURE row takes its seat
  /// like any cel row: a copy takes its picture, a cut lifts it, a paste
  /// hangs the clip's first in its block (F-593, [blocksLandAsPicturesOn])
  /// and a link lifts it and takes its place ([_landingsOn]). ↩️Every
  /// picture row was passed over, held or empty.
  ///
  /// ⛔By KIND alone, never by what a row holds: these are also the rows a
  /// copy TAKES ([_bank]), and the board pairs its rows with
  /// the targets IN ORDER ([_landingsOn]) — a filter that changed with what
  /// a row holds would pair a clip with another row's seat the moment the
  /// row was emptied or filled between the copy and the paste. A row with
  /// no room keeps its seat and takes nothing ([_holdsAPictureOnceLifted]).
  ///
  /// A row stood on that takes no cels — the camera's, the transition's,
  /// pressed where no cel row is in reach ([_rowPressedOn]) — is no seat:
  /// it is no row a copy's cells come off or go onto (F-715).
  List<Layer> _seatsOf(ClipboardPlace place) {
    final band = place._band;
    final stoodOn = place._row;
    final seated = stoodOn.kind.takesAuthoredCels ? stoodOn : null;
    if (band == null || !band.covers(stoodOn.id)) {
      return [?seated];
    }
    // A conte line's seat is the piece stood on, else its first
    // (I-73-cross-cut-sweep).
    return [
      for (final id in band.rows)
        ?(id == stoodOn.id || band.lineHolds(id, stoodOn.id)
            ? seated
            : _celRowOf(band, id)),
    ];
  }

  void _pasteRun({
    required ClipboardPlace place,
    required _CopiedFrameReference copied,
    required bool independent,
  }) {
    // A paste lands with what the copy names and this project lacks — its
    // media, its terms, spelled as this project spells them (I-7). From
    // another project that is what makes the row whole; at home it is, as a
    // rule, nothing ([HeldArrival]).
    final arrival = _held.arrivalFor(copied);
    final layer = place._row;
    // Where each row takes the clip is its landing's ([_landingsOn]).
    //
    // 🚨THE BAND ITSELF, NOT A BOOL THAT SAYS THERE IS ONE (I-57,
    // 2026-10-14): a value promoted through a bool and read inside a loop
    // is read past the bool by the AOT compiler, so a null one is read
    // through in a release build
    // (`a_value_checked_in_a_loop_is_read_through_a_local_test`).
    final band = place._band;
    final replaced = band != null && band.covers(layer.id) ? band : null;

    // 🚨결정 14 ③ⓐ (유저 확정 2026-08-22) — **THE CLIP LANDS ON EVERY SWEPT
    // ROW.**
    //
    // > 「지우기 눌렀다고해서 현재 행만 지우는게아니라 **선택된 모든게**
    // > 지워지는걸 말하는거임. **복사든 뭐든 마찬가지**」, and for the paste
    // > specifically: 한 행짜리 클립이 여러 행 밴드에 떨어지면 **모든 행에
    // > 같은 것을**.
    //
    // The clipboard still holds ONE row, so a band across three rows gets
    // that row three times. With no band the list is the active row alone,
    // which is why this is one path rather than a branch beside the old one.
    final runs = <SpliceRun>[];
    // Which minted cel came from which source, per row — the pictures move
    // across this after the splice (F-62). Empty for a LINKED paste, which
    // mints nothing.
    final mintedByLayer =
        <(LayerId, Map<FrameId, FrameId>, Map<PictureId, CopiedPicture>)>[];
    // Which handwriting each pasted block starts as a copy of, per row —
    // linked or not, a block writes on the conte for itself.
    final handwritten =
        <(LayerId, Map<String, String>, Map<String, CopiedPicture>)>[];
    final landings = _landingsOn(place, copied, independent: independent);
    // The cels it hangs pictures in are asked whether they read before
    // anything lands: once the step has begun, a refusal would leave the
    // paste half laid (an-edit-can-start-from-an-empty-cel-when-its-room-
    // file-misses-a-read). ⚠️Asked as the rows stand at the press — a synced
    // row whose base this same paste lays blocks on hangs in the base's new
    // cels after it, which are blank.
    if (independent &&
        !_pixelEditing.mayEdit([
          for (final landing in landings) ..._celsHungOn(landing),
        ])) {
      return;
    }
    final banks = BanksAsTheyFill(_project);
    for (final landing in landings) {
      final target = landing.target;
      // Its cells are its base's, or its one block is all it holds: it
      // takes pictures, below.
      if (!_ownsItsBlocks(target.id) || landing.hangsPictures) {
        continue;
      }
      // ⚠️ONCE per row. The independent branch MINTS inside here, so asking
      // twice would coin two sets of cels and reference only one of them —
      // the layer would carry orphans nothing points at.
      final how = independent
          ? ClipLanding.ownDrawings
          : _linkLandingOf(landing);
      final placed = placedClipFor(
        layer: banks.filled(target),
        row: (
          clip: _respelled(landing.clip, arrival.respell),
          cels: _celsLandingAs(how, landing.cels),
          sounds: landing.sounds,
        ),
        landing: how,
        ids: _frameIds,
      );
      banks.came(target.id, placed.born);
      if (placed.minted.isNotEmpty) {
        mintedByLayer.add((target.id, placed.minted, landing.pictures));
      }
      if (placed.handwriting.isNotEmpty) {
        handwritten.add((target.id, placed.handwriting, landing.handwriting));
      }
      runs.add((
        layerId: target.id,
        index: landing.at.index,
        liftCount: landing.at.liftCount,
        clip: placed.clip,
        bornFrames: placed.born,
        bornSounds: placed.bornSounds,
      ));
    }
    final description = independent ? 'Paste frames' : 'Paste linked frames';
    // ONE undo for the paste and what it brought — the keys a band's copy
    // carries among it, each row's on its own lanes beside its cells
    // (one-band-no-lane-tail-Q1), and those it held on lanes alone (Q3).
    var cutMoved = false;
    // Read as the press found the row, before the splice writes anything.
    final spans = _transitionRowPastedOn(place, copied.transitions);
    // Words are written on a panel, not linked to one: a link lays none, as
    // it hangs no picture in a synced row.
    final words = independent
        ? _wordsLaidBy(place, copied.words)
        : const <(ConteWordsBlock, String)>[];
    _project.historyManager.runAsOneStep(description, () {
      _crossing.land(arrival);
      cutMoved = _splice(runs: runs, description: description);
      for (final (:row, :keys, :at) in _keysLaidBy(place, copied, landings)) {
        _laneVerbs.pasteKeysOnRow(
          row,
          keys,
          at: at,
          keepNames: !independent,
          description: description,
        );
      }
      if (spans != null) {
        _transitions.writeTransitionRow(
          _selection.activeTrack,
          spans.row,
          description: description,
        );
      }
      _conteWords.writeEach(words, description: description);
      // After the splice: a base pasted beside its synced row has new cels
      // for that row to hang the pictures in. A link lands on no synced
      // row ([rowHoldsLinks]).
      if (independent) {
        landings.forEach(_hangPicturesOn);
      }
    });
    // 🔬F-615: ONE edit of the cels, as 링크 독립's copies are
    // ([unlinkRuns]) — S5_BA cut 352, a band of 341 drawings pasted over
    // 61 linked rows stood 2.6 s on the UI thread.
    //
    // Each in the cut its row is in (I-73-cross-cut-sweep) — none in a gap,
    // with no key to store a picture under.
    final store = _renderCaches.brushFrameStore;
    store.asOneEdit(() {
      for (final (targetId, minted, pictures) in mintedByLayer) {
        if (_cutHolding(targetId) case final cut?) {
          carryBakedPictures(
            project: _project,
            store: store,
            cut: cut,
            to: targetId,
            minted: minted,
            pictureOf: (source) => pictures[source],
          );
        }
      }
    });
    for (final (targetId, copies, handwriting) in handwritten) {
      if (_cutHolding(targetId) case final cut?) {
        carryConteHandwriting(
          store: _renderCaches.conteInkRowStore,
          cut: cut.id,
          copies: copies,
          handwritingOf: (inkId) => handwriting[inkId],
        );
      }
    }
    replaced?.clear();
    if (cutMoved) {
      _changes.refreshAfterCutCommand();
    }
    _changes.notifyChanged();
    final leftOut =
        _leftWithNoRow(copied, landings) +
        (spans?.leftOut ?? copied.transitions.length) +
        // Words no panel took — a row of them counts whole or not at all,
        // as a synced row's blocks do ([_leftWithNoRow]).
        (words.isEmpty ? copied.words.length : 0);
    if (leftOut > 0) {
      cursorNotices.show(AppText.strings.noticePasteLeftOut(leftOut));
    }
  }

  /// How many of [copied]'s blocks and keys had no row to go to among
  /// [landings], once they are laid: a row of the board none of them
  /// receives, or whose row shows no block there to hang its pictures in —
  /// and keys held on lanes alone, of a layer the cut stood in has not
  /// ([LaneVerbs.rowOfLanesAlone]).
  ///
  /// ⚠️Asked AFTER the step: a synced row whose base the same paste lays
  /// blocks on hangs its pictures in cels the step made.
  ///
  /// They are left out, as the user has it (F-715: 「붙여넣을때 불가능한
  /// 행이나 상황이면 무시」), and the paste says how many: what the app could
  /// not do it tells (유저 2026-12-16: 「투명화 원칙 생각해서 메시지떠야지」).
  /// ↩️Nothing was said, and a clip pasted a row too low lost its last row
  /// unseen (card `a-paste-says-what-found-no-row`).
  int _leftWithNoRow(
    _CopiedFrameReference copied,
    List<_PasteLanding> landings,
  ) {
    final received = {
      for (final landing in landings)
        if (!landing.hangsPictures || _picturesTakenOn(landing).isNotEmpty)
          landing.row,
    };
    return [
      for (final row in copied.rows)
        if (!received.contains(row)) row.blocksAndKeys,
      for (final lanes in copied.lanesAlone)
        if (_laneVerbs.rowOfLanesAlone(lanes) == null) _keysShownBy(lanes.keys),
    ].fold(0, (sum, held) => sum + held);
  }

  /// Which cels of [landing]'s row take which of the copy's drawings
  /// ([picturesHungInBlocks]) — none on a row a paste lays blocks on
  /// ([blocksLandAsPicturesOn]), and none of a copy of no drawings: an SE
  /// row's blocks hold no picture.
  ///
  /// ⚠️Mine, not the user's: 「어태치 싱크 레이어의 프레임블록」 was what they
  /// named, but a copy from any drawing row hangs the same way, the rule
  /// asking only what the copy shows.
  Map<FrameId, FrameId> _picturesTakenOn(_PasteLanding landing) {
    final cut = _cutHolding(landing.target.id);
    final row = _project.rangeLayerById(landing.target.id) ?? landing.target;
    if (cut == null ||
        _pixelEditing.coordinator == null ||
        !landing.linkable ||
        !landing.hangsPictures) {
      return const {};
    }
    final (:index, :liftCount) = landing.at;
    return picturesHungInBlocks(
      attachedRowAsShown(row, cut.layers),
      drawings: [
        for (final exposure in landing.clip.exposures.values) ?exposure.frameId,
      ],
      from: index,
      until: liftCount == 0 ? null : index + liftCount,
    );
  }

  /// Hangs what [landing] brings in the cels of its row — a drawing the copy
  /// found blank, as a blank — each at its cut's canvas, for the reason
  /// [carryBakedPictures] gives. A cel that already shows it takes no step.
  Iterable<BrushFrameKey> _celsHungOn(_PasteLanding landing) {
    final cut = _cutHolding(landing.target.id);
    return cut == null
        ? const []
        : [
            for (final (_, hung) in _picturesHungOn(landing))
              _project.brushFrameKeyForCut(cut, landing.target.id, hung),
          ];
  }

  /// Each picture of [landing]'s drawings, and the one it is hung as.
  List<(PictureId source, PictureId hung)> _picturesHungOn(
    _PasteLanding landing,
  ) => [
    for (final MapEntry(key: cel, value: drawing)
        in _picturesTakenOn(landing).entries)
      for (final picture
          in landing.cels
              .where((carried) => carried.id == drawing)
              .take(1)
              .expand(picturesOf))
        (picture, picture.of(cel)),
  ];

  /// Gives the cels [landing] hangs pictures in the layers those are held
  /// in ([StandingCelLayers.hangingStepOf]).
  ///
  /// ⛔The row as the project HOLDS it: a synced row is shown with its base's
  /// blocks, and written so it kept them as its own (2026-12-31).
  void _hangLayersOn(_PasteLanding landing) {
    final row = _cutHolding(landing.target.id)?.layers.byId(landing.target.id);
    if (row == null) {
      return;
    }
    final carried = {for (final cel in landing.cels) cel.id: cel.layers};
    final step = _project.standingCelLayers.hangingStepOf(
      _project.repository,
      row,
      {
        for (final MapEntry(key: cel, value: drawing)
            in _picturesTakenOn(landing).entries)
          cel: ?carried[drawing],
      },
    );
    if (step != null) {
      _project.historyManager.execute(step);
    }
  }

  void _hangPicturesOn(_PasteLanding landing) {
    final coordinator = _pixelEditing.coordinator;
    final cut = _cutHolding(landing.target.id);
    if (coordinator == null || cut == null) {
      return;
    }
    _hangLayersOn(landing);
    for (final (source, hung) in _picturesHungOn(landing)) {
      final key = _project.brushFrameKeyForCut(cut, landing.target.id, hung);
      final now = coordinator.currentSurfaceOf(key);
      final picture =
          (landing.pictures[source] ?? _blankPictureAt(cut.canvasSize))
              .laidOn(cut.canvasSize);
      if (identical(picture.surface, now) ||
          !picture.surface.showsSomething && !now.showsSomething) {
        continue;
      }
      _project.historyManager.execute(
        CelPictureReplaceCommand(
          coordinator: coordinator,
          frameKey: key,
          picture: picture,
          cacheInvalidationSink: _renderCaches.cacheInvalidationHub,
          description: 'Paste frames',
        ),
      );
      debugPicturesHung += 1;
    }
  }

  /// Test seam: how many pictures pastes have hung in cels they found
  /// ([_hangPicturesOn]) — none on a row a paste lays blocks on, whose new
  /// cels take the pictures as they are carried ([carryBakedPictures]).
  @visibleForTesting
  int debugPicturesHung = 0;

  /// THE ONE SPLICE ([TimelineController.splicedLayers]) committed by the
  /// cut's law ([commitSpliceKeepingTheCutOnItsRow]): a conte row the splice
  /// lengthens or shortens takes its cut's end line along (F-352). True
  /// when the cut moved — the cut command's refresh is owed.
  bool _splice({
    required List<SpliceRun> runs,
    required String description,
    List<SpliceRider> riders = const [],
  }) {
    final controller = _controllers.timelineController;
    return commitSpliceKeepingTheCutOnItsRow(
      project: _project,
      controller: controller,
      edits: controller.splicedLayers(runs: runs, riders: riders),
      description: description,
    );
  }

  /// The first drawing [clip] shows, as ONE comma — what a row that holds a
  /// single picture takes of a clip. A clip showing no drawing comes back as
  /// it is.
  ///
  /// The cels stay the board's: a cel is minted per drawing the clip SHOWS
  /// ([placedClipFor]), so the ones this leaves out mint nothing.
  static TimelineClipRow _firstPictureOf(TimelineClipRow clip) {
    for (final exposure in clip.exposures.values) {
      final id = exposure.frameId;
      if (exposure.isDrawing && id != null) {
        return _oneCellOf(id);
      }
    }
    return clip;
  }

  /// [clip] with every block's term spelled as [respell] says — a copy from
  /// another project spells its custom terms that project's way ([Arrival]).
  static TimelineClipRow _respelled(
    TimelineClipRow clip,
    Map<String, String> respell,
  ) {
    if (respell.isEmpty) {
      return clip;
    }
    return clip.withExposures({
      for (final MapEntry(key: index, value: exposure)
          in clip.exposures.entries)
        index: respelledExposure(exposure, respell),
    });
  }

  /// WHERE a copy, cut or paste acts on [place]'s row, in COMMIT keys.
  ///
  /// ★The one place the two halves of 「N칸을 들어내고 클립을 넣는다」 get
  /// their N: a live selection says its own range, and with none the verb
  /// means the block under the cursor. Copy, cut and paste all ask this,
  /// so they cannot disagree about what "the run" is — except that with
  /// nothing selected the BANK no longer asks: it holds one comma, a copy's
  /// (F-152) and a cut's (F-277) alike. The cut still asks it for what it
  /// LIFTS.
  ///
  /// ⚠️The ROW is the place's alone. T3's multi-row anchoring
  /// (「선택의 첫 행을 현재 행에 맞춘다」) needs a rail-display-order source
  /// the session does not have — [TimelineController.spliceRunsForLayers]
  /// already takes a list so the extension is additive, but nothing here
  /// pretends to do it yet.
  ///
  /// 🚨F-115 — BOTH halves answer on the ROW'S OWN axis (유저 2026-09-12:
  /// 「지금 붙여넣기하면 기존 블럭이 이상하게 움직일뿐 붙여넣어지지않음」). A
  /// selection's cells start where the band says on that row ([_band]);
  /// with nothing selected the controller answers from the row it edits
  /// ([TimelineController.runAtForLayer] — the block Delete takes from the
  /// same press). The unselected half used to come off the cut-local
  /// display clone, which on a track-owned SE row past the first cut read,
  /// lifted and inserted on an earlier cut's frames.
  ({int index, int count}) _runAt(ClipboardPlace place) {
    final row = place._row.id;
    final band = place._band;
    if (band != null && band.covers(row)) {
      return (index: band.startOn(row), count: band.length);
    }
    return _controllers.timelineController.runAtForLayer(row, place._index);
  }

  /// [row] as a link finds it once [lift] — the cells a selection replaces
  /// — is out of it: 「선택이 있으면 갈아끼우기」 is the lift and then the
  /// clip, so the room a row has is the room the lift leaves it. (An
  /// independent paste lays no block on a picture row holding its picture
  /// — it hangs one in it, F-593 — so it needs no room there.)
  ///
  /// ⚠️Lifted only for a PICTURE row, the one row whose room hangs on what
  /// it holds ([rowTakesNewCels]: ONE picture, a cel only while it stands
  /// empty); every other row's lift is the splice's to make.
  static Layer _onceLifted(Layer row, ({int index, int count})? lift) {
    if (lift == null || !row.kind.holdsSingleCel) {
      return row;
    }
    return row.copyWith(
      timeline: spliceTimeline(
        timeline: ghostFreeTimeline(row),
        index: lift.index,
        liftCount: lift.count,
      ),
    );
  }

  /// Whether [row] is a picture row still holding its picture once [lift]
  /// is out of it — no room for the block a link brings.
  ///
  /// 🗣️image-row-cut-paste-Q1 (유저 2026-10-07): 「그림이 있어도
  /// 갈아끼운다」 — a selection over the picture's block lifts it, and the
  /// link takes its place. One over the hold past it lifts nothing there:
  /// that cell is not the block, as it is not to the delete
  /// (image-row-cut-paste-Q2: 「블록이 있는 칸에서만」).
  static bool _holdsAPictureOnceLifted(
    Layer row,
    ({int index, int count})? lift,
  ) => row.kind.holdsSingleCel && rowHoldsABlock(_onceLifted(row, lift));

  // --- 링크 독립 (I-45): the frame-axis rung ------------------------------

  /// Of [runs], the cels also shown somewhere ELSE — per row, the ids a
  /// link-independent press gives copies of their own.
  ///
  /// Shown elsewhere is 「the same picture exposed again」, which is all a
  /// link is (F-115): a block of this row outside its run (a link paste,
  /// Ctrl+B), or a block of a row linked to this one (링크 복제 · 겸용컷 —
  /// one cel bank, so one id per picture — asked of them as every writer
  /// does, [celBankLanesOf]). ⛔Ghosts are not showings: a
  /// hold's ghost is its own block going on, not a second exposure. ⛔Nor is
  /// the row itself in its 동기컷's other cuts (I-150-Q3: 「실질 같은컷
  /// 취급」, [LayerLinkRegistry.linkedBeyondItsSync]): it shows every cel the
  /// row does, so every cel would read as shared, and a press would mint
  /// every one anew — unnamed — each time.
  Map<LayerId, Set<FrameId>> sharedCelsIn(List<UnlinkRun> runs) {
    final project = _project.repository.requireProject();
    final shared = <LayerId, Set<FrameId>>{};
    for (final run in runs) {
      // In the cut the row is in: a band over two cuts' conte names each
      // cut's (I-73-cross-cut-sweep).
      final cut = _cutHolding(run.layer.id);
      if (cut == null) {
        continue;
      }
      final end = run.index + run.count;
      final inRun = <FrameId>{};
      final elsewhere = <FrameId>{};
      for (final MapEntry(key: start, value: exposure)
          in run.layer.timeline.entries) {
        final id = exposure.frameId;
        if (id == null || exposure.ghost) {
          continue;
        }
        (start >= run.index && start < end ? inRun : elsewhere).add(id);
      }
      for (final lane in celBankLanesOf(
        project,
        cutId: cut.id,
        layerId: run.layer.id,
      ).others) {
        for (final exposure in lane.values) {
          if (exposure.frameId case final id? when !exposure.ghost) {
            elsewhere.add(id);
          }
        }
      }
      final both = inRun.intersection(elsewhere);
      if (both.isNotEmpty) {
        shared[run.layer.id] = both;
      }
    }
    return shared;
  }

  /// 🚨I-45 — 링크 독립 on the frame axis: every cel of [runs] that is also
  /// shown somewhere else gets a copy of its own, and its run points at the
  /// copy. ONE undo step for every row.
  ///
  /// ★It IS the independent paste of each run's own cells over themselves
  /// — the same capture, the same mint ([mintIndependentClip]), the same
  /// splice and the same carried pictures — except that only SHARED cels are
  /// minted. A cel nobody else shows is independent already, and minting it
  /// would only take its name away (a minted cel comes out unnamed: a name is
  /// the cel's identity, [placedClipFor]).
  ///
  /// ⚠️ONE run per row: the splice plans every run against the row as it was
  /// before the step, so two runs on one row would overwrite each other.
  void unlinkRuns(List<UnlinkRun> runs) {
    final shared = sharedCelsIn(runs);
    if (shared.isEmpty) {
      return;
    }
    final splices =
        <
          ({
            LayerId layerId,
            int index,
            int liftCount,
            TimelineClipRow? clip,
            List<Frame> bornFrames,
            List<AudioClip> bornSounds,
          })
        >[];
    final mintedByLayer = <(LayerId, Map<FrameId, FrameId>)>[];
    final riders = <SpliceRider>[];
    for (final run in runs) {
      final ids = shared[run.layer.id];
      if (ids == null) {
        continue;
      }
      final clip = _controllers.timelineController.copyRunForLayer(
        layerId: run.layer.id,
        index: run.index,
        count: run.count,
      );
      final copies = mintIndependentClip(
        clip: clip.withExposures({
          for (final entry in clip.exposures.entries)
            if (ids.contains(entry.value.frameId)) entry.key: entry.value,
        }),
        from: [(cels: run.layer.frames, sounds: run.layer.audioClips)],
        namesAreIdentity: run.layer.kind.celNameIsIdentity,
        mint: () => _frameIds.mintFrameId(run.layer.id),
      );
      splices.add((
        layerId: run.layer.id,
        index: run.index,
        liftCount: run.count,
        clip: clip.withExposures({
          ...clip.exposures,
          ...copies.clip.exposures,
        }),
        bornFrames: copies.born,
        bornSounds: copies.bornSounds,
      ));
      mintedByLayer.add((run.layer.id, copies.minted));
      // F-275: the synced attach rows riding this row keep their pictures of
      // the cels re-cut — born in the same step, carried by the same loop.
      for (final mirrors in _mirrorCopiesRiding(run.layer, copies.minted)) {
        riders.add((
          layerId: mirrors.layerId,
          bornFrames: mirrors.born,
          bornBaseLinks: mirrors.baseLinks,
        ));
        mintedByLayer.add((mirrors.layerId, mirrors.minted));
      }
    }
    // Each run keeps its length, so the row's end — and its cut — stays.
    _splice(runs: splices, description: 'Unlink frames', riders: riders);
    // 🔬F-615: the pictures the minted cels are given, after the
    // splice's step, are ONE edit of the cels as a step is
    // (`RepositoryStepScope` ⑤). Each copy announced its crossing alone,
    // to every listener of the cels' content: S5_BA cut 352, a band over
    // 61 linked rows — 274 copies, their announcements 1.6 s of a 1.8 s
    // step. Each in the cut its row is in (I-73-cross-cut-sweep).
    final store = _renderCaches.brushFrameStore;
    store.asOneEdit(() {
      for (final (layerId, minted) in mintedByLayer) {
        if (_cutHolding(layerId) case final cut?) {
          copyBakedPictures(
            project: _project,
            store: store,
            minted: minted,
            from: (cut: cut, row: layerId),
            to: (cut: cut, row: layerId),
          );
        }
      }
    });
    _changes.notifyChanged();
  }

  /// The mirrors [base]'s synced attach rows keep of the cels [minted]
  /// re-cut ([mirrorCopiesFor]) — each minted under its link group's row,
  /// as the settle mints them (F-278).
  List<MirrorCopies> _mirrorCopiesRiding(
    Layer base,
    Map<FrameId, FrameId> minted,
  ) {
    final cut = _cutHolding(base.id);
    if (cut == null) {
      return const [];
    }
    final project = _project.repository.requireProject();
    return mirrorCopiesFor(
      attachedRows: attachedLayersOf(
        base.id,
        cut.layers,
      ).where(isSyncedAttachedLayer),
      baseMinted: minted,
      mintedUnder: (attached) =>
          attachedMirrorGroupOf(
            project,
            cutId: cut.id,
            attached: attached,
          )?.mintedUnder ??
          attached.id,
    );
  }
}

/// One row's run for [FrameClipboard.unlinkRuns] — in the row's own COMMIT
/// keys, the ones [TimelineController.copyRunForLayer] reads.
typedef UnlinkRun = ({Layer layer, int index, int count});

/// What a 링크 붙여넣기 would JOIN, by row: on each row it lands on, the
/// row's own drawings that already answer to a name being pasted — the
/// drawings its blocks would show instead of the copied ones
/// ([FrameClipboard.pasteLinkedFrameAtCurrentFrame], I-71) — and the names
/// of the keys beside them its lanes hold at another value (F-388).
typedef LinkedPasteJoins = List<LinkedPasteJoin>;

/// One row of [LinkedPasteJoins].
typedef LinkedPasteJoin = ({
  LayerId layerId,
  List<FrameId> held,
  Set<String> keyNames,
});

/// One row a paste lands on, with the row of the board it receives: where
/// it takes it ([at] — the frame it goes in at, and how many from there it
/// replaces), where that was copied from ([source], [linkable]) and what it
/// carries.
typedef _PasteLanding = ({
  Layer target,
  _CopiedRow row,
  ({int index, int liftCount}) at,
  // Whether the paste hangs the clip's pictures in the blocks [target]
  // shows ([blocksLandAsPicturesOn]) — an independent one's, there — and
  // moves none of its cells.
  bool hangsPictures,
  LayerId source,
  bool linkable,
  KeyCopy? keys,
  TimelineClipRow clip,
  List<Frame> cels,
  List<AudioClip> sounds,
  Map<PictureId, CopiedPicture> pictures,
  Map<String, CopiedPicture> handwriting,
});

/// The track's transition row as a paste leaves it, and how many of the
/// copy's spans had no place on it ([FrameClipboard._transitionRowPastedOn]).
typedef _SpansPasted = ({Map<int, InstructionEvent> row, int leftOut});

/// How many keys [keys] are, as a row shows them: one a frame, on however
/// many of its lanes.
int _keysShownBy(KeyCopy? keys) => {
  for (final lane in keys?.lanes ?? const <LaneKeys>[]) ...lane.keys.keys,
}.length;

/// Keys a paste lays on [row]'s lanes ([FrameClipboard._keysLaidBy]): from
/// [at]'s frame, the frames there it replaces.
typedef _KeysLanding = ({
  LayerId row,
  KeyCopy keys,
  ({int index, int liftCount}) at,
});

/// Whether [layer] is a row a LINK can live on — the linked paste's gate and
/// 링크 독립's, stated once.
///
/// • F-115 (유저 2026-09-12): 「se 블록 복붙, 우선 복사하고나서는 독립
///   붙여넣기만 가능. 왜냐하면 링크붙여넣기의 차이점이 없기때문」. A link is
///   겸용 — the same PICTURE exposed again — and a row whose cels hold no
///   artwork has none to reuse.
/// • SYNCED attach rows own no timeline — linked reuse happens through the
///   BASE's links (link the base cel instead). Free attach rows author
///   normally (UI-R21 #3).
/// • ↩️An IMAGE row was turned away here too, for the linked paste's reason
///   — a second exposure on a row that holds one block (D22). That is the
///   PASTE's stand-down and it says so there
///   ([FrameClipboard.canPasteLinkedFrameAtCurrentFrame]); a link itself
///   lives on an image row like on any drawing row — its picture shared
///   with a 겸용 cut by name — and 링크 독립 gives it a copy of its own
///   (유저 2026-10-04: 「이미지레이어도 타임라인 링크독립버튼 가능하도록.
///   작동하면 애니메이션레이어와 동일하게 이름이 사라짐. 독립적인 개체로
///   돌아가는것」).
bool rowHoldsLinks(Layer layer) =>
    layer.kind.isDrawingCel && !isSyncedAttachedLayer(layer);

/// WHERE a clipboard press acts: the row a panel's cursor stands on, where
/// on that row's OWN axis, and THE selection.
///
/// 🗣️F-281 (유저 2026-10-04): 「se행의 복사,붙여넣기, 타임라인패널에선 되는데
/// 콘티패널에선 se블록을 복사가 안됨. 로컬이든 글로벌이든 가능하도록 통일.
/// 다른 로컬/글로벌 트랙 존재하는 행도 마찬가지 법 통일」.
///
/// ↩️The board read its place off the CUT's view — the active layer, the
/// cut's playhead, the cut's band — so the timeline was the only panel that
/// could press it. The storyboard stood on the very same sound, at the same
/// frame, and every button of the four was dark; parked in a gap, with no
/// cut to have an active layer, both panels' were (🧪measured 2026-10-06).
/// The verbs take the place now, and a panel answers only where it stands
/// ([FrameClipboard.timelinePlace] · [FrameClipboard.storyboardPlace]) — the
/// comma's shape (F-283).
///
/// Opaque outside this file: a panel hands one on, it does not read it.
class ClipboardPlace {
  const ClipboardPlace._({
    required Layer row,
    required WorkingPanel panel,
    required TimelineRowAddress? stoodAt,
    required Frame? cel,
    required int index,
    required _ClipboardBand? band,
  }) : _row = row,
       _panel = panel,
       _stoodAt = stoodAt,
       _cel = cel,
       _index = index,
       _band = band;

  final Layer _row;

  /// The panel the press is in — whose rows a paste spreads down
  /// ([FrameClipboard.rowsDrawnIn]).
  final WorkingPanel _panel;

  /// The row of [_panel] the press stands on — a projection row on the
  /// conte panel, whose layer is [_row].
  final TimelineRowAddress? _stoodAt;

  /// The drawing the cursor's cell SHOWS — a hold's ghost included (F-140).
  /// Null on an empty cell.
  final Frame? _cel;

  /// The cursor on [_row]'s own axis, in the keys its commit form stores.
  final int _index;

  final _ClipboardBand? _band;

  /// Whether THE selection names rows this press would MISS — the law
  /// [SelectionAccess.bandNamesRowsThisPressWouldMiss] states for the cut's
  /// band, asked of whichever band is up.
  bool get _bandMissesTheRow {
    final band = _band;
    return band != null && !band.covers(_row.id);
  }
}

/// THE selection as the clipboard reads it ([FrameClipboard._band]).
class _ClipboardBand {
  const _ClipboardBand({
    required this.rows,
    required this.length,
    required this.trackStart,
    required this.startOn,
    required this.clear,
    this.onTrack = false,
    this.lineOf = const {},
    this.lineThrough = _noLine,
  });

  static List<_Piece>? _noLine(LayerId stood) => null;

  /// Whether it is swept on the track's axis — the storyboard's — rather
  /// than over the open cut's cells: where a track-owned row it covers
  /// reads its frames.
  final bool onTrack;

  /// The cel rows it names, in the span's own order — a track's conte line
  /// by its first piece ([lineOf]).
  final List<LayerId> rows;

  /// How many cells it covers on each — on a conte line, all its pieces'.
  final int length;

  /// Where it starts on the track's axis.
  final int trackStart;

  /// Where it starts on a row, on that row's OWN axis.
  final int Function(LayerId row) startOn;

  /// Lets the selection go — a cut's and a replacing paste's last step.
  final void Function() clear;

  /// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록
  /// 선택범위작동하게 … 싹 다」) — a track's band over a conte row holds that
  /// row's layer in each cut it reaches, over the frames of it the band
  /// covers: the line's pieces, in its order, under every piece's layer.
  final Map<LayerId, List<_Piece>> lineOf;

  /// The line a press on the playhead's cut's layer [stood] stands on —
  /// the band's of the track's row the panels draw [stood] on
  /// ([bandRowShowing]) — where the band holds that row in other cuts.
  final List<_Piece>? Function(LayerId stood) lineThrough;

  bool covers(LayerId row) => rows.contains(row) || lineOf.containsKey(row);

  /// The row a press on [stood] stands on under this band: [stood] where
  /// the band covers it, else the first piece of the line it holds through
  /// [stood]'s row ([lineThrough]) — a line's seat is the piece stood on,
  /// else its first, as [FrameClipboard._seatsOf] seats it. Null where the
  /// band holds neither.
  Layer? seatOf(Layer stood) => covers(stood.id)
      ? stood
      : lineThrough(stood.id)?.first.layer;

  /// Whether [row] is a piece of the line [rows] names as [line].
  bool lineHolds(LayerId line, LayerId row) =>
      lineOf[line]?.any((piece) => piece.layer.id == row) ?? false;

  /// The cells it covers on [row], each piece on its own axis: a conte
  /// line's every piece, else [row] from where it starts there.
  List<_Piece> piecesOf(Layer row) =>
      lineOf[row.id] ??
      [
        (
          layer: row,
          start: startOn(row.id),
          endExclusive: startOn(row.id) + length,
        ),
      ];
}

/// A row and the cells of it a band covers, on the row's own axis.
typedef _Piece = ({Layer layer, int start, int endExclusive});

/// What a copy takes besides its rows' cells: whether its band began over
/// them ([_CopiedFrameReference.beganOverItsRows]), and the keys on lanes
/// alone, the spans and the words it held.
typedef _BesidesTheRows = ({
  bool beganOverItsRows,
  List<LanesAlone> lanesAlone,
  Map<int, InstructionEvent> transitions,
  List<String> words,
});

const _BesidesTheRows _noneBesides = (
  beganOverItsRows: false,
  lanesAlone: [],
  transitions: {},
  words: [],
);

/// 🚨결정 14 ②ⓐ (유저 확정 2026-08-22) — ONE ROW OF THE CLIPBOARD.
///
/// The board held a single row until copy learned the band. It holds a LIST
/// now, and this is one entry: which row it came from, the run of cells, and
/// the cels those cells point at.
class _CopiedRow {
  const _CopiedRow({
    required this.layerId,
    required this.linkable,
    required this.playsSound,
    required this.clip,
    this.keys,
    this.cels = const [],
    this.sounds = const [],
    this.pictures = const {},
    this.handwriting = const {},
  });

  final LayerId layerId;

  /// Whether the row this was copied off holds DRAWINGS — what a link names.
  /// Taken at the copy, like everything a row of the board holds: the paste
  /// may stand in a cut that row is not in (F-161).
  ///
  /// F-115 (유저 2026-09-12): an SE row's copy 「독립 붙여넣기만 가능.
  /// 왜냐하면 링크붙여넣기의 차이점이 없기때문」 — its cels hold no artwork,
  /// and their names (the dialogue) repeat. A synced attach row's copy is
  /// one of drawings (I-71), though the row itself takes no paste.
  final bool linkable;

  /// Whether the row this was copied off plays SOUND — what a row the paste
  /// lands on asks of it ([rowTakesCopiesOf], F-609). Taken at the copy for
  /// [linkable]'s reason: the paste may stand where that row is not.
  final bool playsSound;
  final TimelineClipRow clip;

  /// The keys the band held on the row's lanes, by their frame from its
  /// first — what a paste puts on the lanes of the same ids of the row it
  /// lands on, beside the cells (🗣️one-band-no-lane-tail-Q1, 유저
  /// 2026-10-27: 「칸과 키를 같이 든다」). Null for a copy made standing,
  /// and for a band that holds no key of the row.
  final KeyCopy? keys;

  /// Carried BY VALUE, for [_CopiedFrameReference.cels]'s reason: a
  /// 잘라내기 orphans what it lifted, and a clipboard that does not hold
  /// what was put on it is not one.
  final List<Frame> cels;

  /// The sounds those cels carry, BY VALUE for the same reason — a 잘라내기
  /// takes a lifted instance's sound out of the row with it (F-115).
  final List<AudioClip> sounds;

  /// The pictures those cels showed when they were copied, by cel id — BY
  /// VALUE so a paste in any cut brings the drawing (F-161). A cel with no
  /// picture of its own is simply absent.
  final Map<PictureId, CopiedPicture> pictures;

  /// The handwriting the clip's blocks showed on the conte when they were
  /// copied, by each block's id — BY VALUE for [pictures]' reason. A block
  /// never written on is simply absent.
  final Map<String, CopiedPicture> handwriting;

  /// How many blocks and keys it holds.
  int get blocksAndKeys => clip.exposures.length + _keysShownBy(keys);

  /// What [target] takes of this row of [copied]'s board, landing [at] —
  /// the copy's own run where the board holds this row alone, which is how
  /// a one-row clip goes to every target (결정 14 ③ⓐ).
  _PasteLanding _landingOn(
    Layer target,
    _CopiedFrameReference copied, {
    required ({int index, int liftCount}) at,
    required bool hangs,
  }) {
    final alone = copied.rows.length <= 1;
    final run = alone ? copied.clip : clip;
    return (
      target: target,
      row: this,
      at: at,
      hangsPictures: hangs,
      source: alone ? copied.layerId : layerId,
      linkable: linkable,
      keys: keys,
      // 🗣️image-row-cut-paste (유저 2026-10-04): 「첫장만」 — a row that
      // holds ONE picture takes the clip's first, as one comma. The write
      // lays that as the row's held block; a second cel minted beside it
      // would sit in the bank with nothing showing it.
      clip: target.kind.holdsSingleCel
          ? FrameClipboard._firstPictureOf(run)
          : run,
      cels: alone ? copied.cels : cels,
      sounds: alone ? copied.sounds : sounds,
      pictures: pictures,
      handwriting: handwriting,
    );
  }
}

/// What the app holds from the last FRAME copy — ONE board for every open
/// project (I-7, `AppClipboard`); each project's [FrameClipboard] reads and
/// writes it.
///
/// 🚨★★THE COPY IS ALWAYS IN HAND (F-161, 유저 2026-09-17): 「복붙은
/// 어디서든 가능하게 … 복사는 항상 언제든 들고있게. 컷2의 레이어에서
/// 붙여넣기 가능. 복사는 언제나 하나 들고있음. 보통 프로그램이 그러니까」.
/// F-152 (09-16) had asked it inside one cut first: 「복사하고 무언가
/// 붙혀넣는다고 해서 복사한게 사라지지않게. 복사한거는 들고있음」. Only the
/// next copy replaces it.
///
/// ↩️What threw it away: every cut switch, gap park and cut-command
/// refresh — so an UNDO after a paste emptied it too (measured, F-152).
/// That drop predates the board carrying its cels, its sounds and now its
/// PICTURES by value ([_CopiedRow.pictures]); nothing it holds names a
/// place in one cut any more, so no cut change can make it stale.
///
/// ↩️And the project replaced (I-7): the board was the session's and went
/// with the project it was copied in, back when the app held one project.
/// It is the app's now, and opening or closing a project leaves it where it
/// is — what it holds is by value, and [_CopiedFrameReference.from] says
/// which project its ids are ids of.
class FrameBoard {
  _CopiedFrameReference? _copy;

  /// What this board taking a copy lets go of: the pill's other board
  /// (`AppClipboard`, I-77).
  void Function()? onTake;

  void _take(_CopiedFrameReference copy) {
    _copy = copy;
    onTake?.call();
  }

  /// Lets go of what it holds: the hand took a copy of the other kind.
  void letGo() => _copy = null;

  /// The picture of the copy for the other programs: the cel it was made
  /// standing on, its layers one picture — of several, the first that holds
  /// a drawing. Null where none does.
  Future<BrushStampImage?> Function()? get pictureForOthers {
    final held = _copy?.inOne ?? _drawings.firstOrNull;
    if (held == null) {
      return null;
    }
    return () async {
      await held.toCome;
      final picture = held.surface;
      if (picture == null) {
        return null;
      }
      final read = await readCutPieceAhead(
        region: CanvasSelectionRegion.shape(
          CanvasSelectionShape.wholePicture(
            picture.pasteboard,
            bitmapSurfaceContentBounds(picture),
          ),
        ),
        surface: picture,
      );
      return read?.piece.image;
    };
  }

  /// The drawings the copy holds, every swept row's.
  Iterable<BitmapSurface> get _drawings => [
    for (final row in _copy?.rows ?? const <_CopiedRow>[])
      for (final picture in row.pictures.values) picture.surface,
  ];

  /// The pictures the copy holds, its blocks' handwriting among them — the
  /// memory census's to weigh.
  Iterable<BitmapSurface> get heldPictures => [
    ..._drawings,
    if (_copy?.inOne case CelInOne(:final surface?)) surface,
    for (final row in _copy?.rows ?? const <_CopiedRow>[])
      for (final writing in row.handwriting.values) writing.surface,
  ];
}

class _CopiedFrameReference implements BoardCopy {
  const _CopiedFrameReference({
    required this.from,
    required this.names,
    required this.layerId,
    required this.frameId,
    required this.frameName,
    required this.clip,
    this.inOne,
    this.cels = const [],
    this.sounds = const [],
    this.rows = const [],
    this.beganOverItsRows = false,
    this.lanesAlone = const [],
    this.transitions = const {},
    this.words = const [],
  });

  /// The cel [frameId] names as it stood at the copy, its layers one
  /// picture ([CelsInOne]) — what the other programs are handed
  /// ([FrameBoard.pictureForOthers]).
  final FxRowPicture? inOne;

  /// The transition spans the band held on the track's row, by how far
  /// each starts from the band's first frame on the track's axis — put
  /// back as far from where a paste starts (F-715-Q1,
  /// `FrameClipboard._transitionsUnder`).
  final Map<int, InstructionEvent> transitions;

  /// The words of the conte's panels the copy took off the track's words
  /// row, a panel's after another's — empty of the panels with none
  /// (`FrameClipboard._wordsUnder`).
  final List<String> words;

  /// The keys the band held on lane rows of layers whose cells [rows] does
  /// not hold — a layer swept only by its lanes, the camera row — each put
  /// back on its own layer (one-band-no-lane-tail-Q3,
  /// `LaneVerbs.bandKeysBesides`).
  final List<LanesAlone> lanesAlone;

  /// 🚨결정 14 ②ⓐ — EVERY swept row, in the band's order, the anchor where
  /// the band seats it (F-556 — ↩️the anchor first, which made the order the
  /// hand's).
  ///
  /// > 「지우기 눌렀다고해서 현재 행만 지우는게아니라 **선택된 모든게**
  /// > 지워지는걸 말하는거임. **복사든 뭐든 마찬가지**」
  ///
  /// ⚠️The scalar fields below still describe the ANCHOR — the status line
  /// and the paste gates read those. This is the whole board. A copy with no
  /// band writes ONE entry, so the single-row clipboard is this list of
  /// length one rather than a second shape standing beside it.
  final List<_CopiedRow> rows;

  /// Whether the band's top row held no cels — the camera's, the
  /// transition's — so that it is none of [rows], which all stood under it.
  final bool beganOverItsRows;

  /// The clipboard that banked it — the PROJECT whose ids [layerId], [frameId]
  /// and every cel below are. A linked paste serves only that project
  /// ([FrameClipboard.canPasteLinkedFrameAtCurrentFrame]).
  final FrameClipboard from;

  /// What the copy names in that project besides its ids — the media its
  /// sounds play, the terms its blocks spell — for a paste elsewhere.
  @override
  final CopiedNames names;

  final LayerId layerId;

  /// The ANCHOR cel — what the status line names and what the old one-cel
  /// paste gate asks about. It is the clip's first drawing, kept as its own
  /// field because "is there something to paste into this row" is a
  /// question about a cel belonging to a layer, not about a run. Null for a
  /// band that held no drawing — its keys alone (F-715).
  final FrameId? frameId;
  final String? frameName;

  /// 🚨T3 — the run that was copied, 코마째 — or, copied standing, one comma
  /// of [frameId] (F-152).
  final TimelineClipRow clip;

  /// 🚨The CELS the clip's exposures point at, carried by value.
  ///
  /// Without this a 잘라내기 is lossy: the lift orphans the cels it took
  /// out, the layer drops them, and pasting them back finds nothing to point
  /// at — cut-then-paste, the most ordinary thing anyone does with a
  /// clipboard, would silently do nothing. A clipboard that does not hold
  /// what was put on it is not one.
  ///
  /// ⛔Re-added only when MISSING. A copy leaves the originals where they
  /// are, and adding them again would put one cel in the layer twice.
  final List<Frame> cels;

  /// The sounds [cels] carry, BY VALUE (F-115): a 잘라내기 takes a lifted
  /// instance's sound out of the row with it (REC1-A), and an independent
  /// paste gives each new instance a copy of its source's.
  final List<AudioClip> sounds;
}
