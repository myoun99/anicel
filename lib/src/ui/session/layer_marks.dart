import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/attached_layer_resolve.dart';
import '../../models/block_marker.dart';
import '../../models/frame.dart' show InbetweenMark;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_mark.dart';
import '../../models/ruler_marker.dart' show RulerMarkerColor;
import '../../models/timeline_coverage.dart' show authoredDrawingBlockAt;
import '../timeline/timeline_drag_preview.dart' show TimelineDragPreview;
import 'active_cut_controllers.dart';
import 'active_cut_edits.dart';
import 'drags/block_marker_drag.dart';
import 'range_selections.dart';
import 'session_roles.dart';

/// A cell a block marker stands on: its row, and the frame on that row's own
/// axis (a track SE row's is the track's).
typedef MarkerCell = ({LayerId layerId, int frameIndex});

/// The LAYER MARKS — the mark a layer carries, the frames a selection can
/// mark, and toggling a mark at the current frame — as their own object.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Dry-run before cutting: the rest reads none of it.
class LayerMarks {
  LayerMarks({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required ActiveCutControllers controllers,
    required ActiveCutEdits activeCut,
    required RangeSelections rangeSelections,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
    required ({Layer shown, Layer? global}) Function(Layer row) previewFormsOf,
    required int? Function(int localFrame) transitionCellInCutAt,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _controllers = controllers,
       _activeCut = activeCut,
       _rangeSelections = rangeSelections,
       _dragPreview = dragPreview,
       _previewFormsOf = previewFormsOf,
       _transitionCellInCutAt = transitionCellInCutAt;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final ActiveCutControllers _controllers;
  final ActiveCutEdits _activeCut;
  final RangeSelections _rangeSelections;
  final ValueNotifier<TimelineDragPreview?> _dragPreview;

  /// A row's two preview forms (`TrackSeDisplay.previewFormsOf`, the
  /// transition row's `Transitions.previewFormsOf`).
  final ({Layer shown, Layer? global}) Function(Layer row) _previewFormsOf;

  /// The track's frame of the cell the cut's transition row shows on a
  /// frame of the cut, in a span the cut may edit
  /// (`Transitions.transitionCellEditableInCutAt`).
  final int? Function(int localFrame) _transitionCellInCutAt;

  /// Sets [layerId]'s organizational color mark. One undo step.
  void setLayerMark(LayerId layerId, LayerMark mark) =>
      _activeCut.onCutOfRowQuietly(
        layerId,
        (cutId) => _project.cutCommandCoordinator.setLayerMark(
          cutId: cutId,
          layerId: layerId,
          mark: mark,
        ),
      );

  /// 🚨결정 9 / R8-c (유저 확정 2026-08-22) — **THE MARK LEARNED THE BAND.**
  ///
  /// > 「지우기 눌렀다고해서 **현재 행만 지우는게아니라 선택된 모든게
  /// > 지워지는걸** 말하는거임. **복사든 뭐든 마찬가지**」
  ///
  /// The swept frames of the swept rows, or empty when no band is up. This
  /// is the rung the ● did not have: it used to END the ladder at a live
  /// band ([_selection.bandNamesRowsThisPressWouldMiss]) because dotting the active row
  /// while the highlight sat elsewhere would edit something nobody swept.
  /// Refusing was the honest answer for a verb that could only reach one
  /// row; now that it can reach the band, serving it is.
  ///
  /// ⚠️SYNCED attach and non-drawing rows are filtered HERE rather than in
  /// the controller, for the same reason the delete collector does it: the
  /// button and the dispatch have to read one answer, and three downstream
  /// copies of a filter is how they stop agreeing.
  Map<LayerId, List<int>> _markableFramesForSelection() =>
      _selection.bandRowsForSelection(
        _markable,
        (rows, span) => _controllers.timelineController.markableFramesInBand(
          layerIds: [for (final row in rows) row.id],
          startIndex: span.start,
          endIndexExclusive: span.endExclusive,
        ),
      );

  /// Whether [layer] carries cell marks of its own.
  ///
  /// ⛔ONE PREDICATE FOR THE BAND AND THE PLAYHEAD. SYNCED attach rows
  /// carry no cell marks (the base's sheet row does); free attach rows
  /// mark like normal (UI-R21 #3). ↩️A SINGLE-CEL row took them too, a
  /// mark being a flag on the cell — until F-662 (an image row's one cel
  /// has nothing in between, [LayerKind.takesInbetweenMarks]).
  ///
  /// 🗣️F-634 (유저 2026-12-01): 「se레이어는 셀이 아님」 — a row takes a mark
  /// where its blocks are cels ([LayerKind.takesInbetweenMarks]), the one
  /// answer the write holds them to. ↩️It asked [LayerKind.holdsDrawings],
  /// and an SE row took the ● and ○.
  static bool _markable(Layer layer) =>
      layer.kind.takesInbetweenMarks && !isSyncedAttachedLayer(layer);

  bool get canToggleMarkForSelection =>
      _markableFramesForSelection().isNotEmpty;

  bool get canToggleMarkAtCurrentFrame => _selection.bandOrActiveRow(
    canToggleMarkForSelection,
    _markable,
    (layer) => _controllers.timelineController.canToggleMarkAt(
      layer: layer,
      frameIndex: _controllers.timelineController.currentFrameIndex,
    ),
  );

  /// The press of [mark]'s button (I-130: ○ is mark 1, ● mark 2) — on the
  /// band's cells, else the active row's cell under the playhead.
  void toggleMarkAtCurrentFrame(InbetweenMark mark) {
    final banded = _markableFramesForSelection();
    if (banded.isNotEmpty) {
      _toggleMarksOf(banded, mark);
      return;
    }
    final layer = _selection.activeLayer;
    if (layer == null || !canToggleMarkAtCurrentFrame) {
      return;
    }

    _controllers.timelineController.toggleMarkForLayer(
      layerId: layer.id,
      mark: mark,
    );
    _changes.notifyChanged();
  }

  /// A mark's law over many cells — what a press of [mark] that toggles
  /// [frames] does to them, as ONE undo step. SET them one way, never toggle
  /// each: a mix would invert under the hand and hand back the complement
  /// of what was there. All wearing [mark] → clear; anything else → [mark]
  /// on them all.
  void _toggleMarksOf(Map<LayerId, List<int>> frames, InbetweenMark mark) {
    final timeline = _controllers.timelineController;
    timeline.setMarksForFrames(
      frames,
      mark: timeline.bandFramesAreAllMarked(frames, mark) ? null : mark,
    );
    _changes.notifyChanged();
  }

  /// 🗣️I-58 (유저 2026-10-01): 「중간나누기 마크 자동추가. 대상은 중간나누기
  /// 마크가 적용가능한 행의 선택된블록들or현재 인덱스 블록, 각자 현재 블록
  /// 안에서 블록이 끝날때까지, n코마마다 중간나누기 마크 추가 … 3적고
  /// 확인누르면 현재 블록에서 헤더부터 시작해서 3코마마다 점 찍음. 즉
  /// 1--------- 이렇게있으면, 1--.--.--.」
  ///
  /// 🗣️F-402 (유저 2026-10-19): 「선택된대상 블록이 있을때의 동작은 지금과
  /// 같음. 다만 선택된게 없는 상황에서, 지금 헤드부터 시작해서 마크
  /// 추가하는데, 그게아니라 현재 인덱스부터 시작해서 마크를 추가함. 참고로
  /// 현재 인덱스에도 마크찍도록. 즉 마크를 중간부터 일정하게 찍고싶을때 쓰는
  /// 동작」.
  ///
  /// The cells [every] koma apart, to the block's end, per row: in each
  /// block the band takes, from its head; with no band, in the block under
  /// the playhead, from the playhead's cell. It climbs the ● ladder
  /// ([canToggleMarkAtCurrentFrame]) in blocks rather than cells: the
  /// band's blocks on the rows that take marks — the blocks the comma
  /// press takes there ([RangeSelections.selectionBlockStarts]) — else the
  /// block under the playhead on the active row. A ghost is no block of
  /// its own. ↩️With no band it counted from the block's head too (I-58).
  Map<LayerId, List<int>> _framesEvery(int every) {
    final banded = _selection.bandRowsForSelection(
      _markable,
      (rows, band) => _withFrames({
        for (final layer in rows)
          layer.id: [
            for (final start in _rangeSelections.selectionBlockStarts(
              layer,
              band.start,
              band.endExclusive,
            ))
              ..._everyFrom(layer, start, from: start, every: every),
          ],
      }),
    );
    if (banded.isNotEmpty || _selection.bandNamesRowsThisPressWouldMiss) {
      return banded;
    }
    final layer = _selection.activeLayer;
    if (layer == null || !_markable(layer)) {
      return const {};
    }
    final here = _controllers.timelineController.currentFrameIndex;
    final block = authoredDrawingBlockAt(layer.timeline, here);
    if (block == null) {
      return const {};
    }
    return _withFrames({
      layer.id: [
        ..._everyFrom(layer, block.startIndex, from: here, every: every),
      ],
    });
  }

  /// The cells [every] koma apart from [from], to the end of [layer]'s
  /// block at [start] — held cells all, where a mark stands
  /// ([TimelineController.canToggleMarkAt]): the head, the drawing itself,
  /// is passed by when the count starts on it (F-402: 「현재 인덱스가
  /// 헤드면 자연스럽게 무시」).
  static Iterable<int> _everyFrom(
    Layer layer,
    int start, {
    required int from,
    required int every,
  }) sync* {
    final end = start + (layer.timeline[start]?.length ?? 1);
    for (var frame = from; frame < end; frame += every) {
      if (frame != start) {
        yield frame;
      }
    }
  }

  static Map<LayerId, List<int>> _withFrames(
    Map<LayerId, List<int>> byLayer,
  ) => {
    for (final MapEntry(key: id, value: frames) in byLayer.entries)
      if (frames.isNotEmpty) id: frames,
  };

  /// Lit while the press names a cell to dot — what a press of 1 would.
  bool get canMarkEvery => _framesEvery(1).isNotEmpty;

  /// Toggles the cells [_framesEvery] names by the ●'s law over many
  /// ([_toggleMarksOf]). One undo step.
  ///
  /// 🗣️F-402 (유저 2026-10-19): 「중간나누기 마크는 토글이기 때문에 마크가
  /// 존재하는 곳은 토글규칙에 따라서 마크 삭제」. ↩️It only added, keeping
  /// every mark the cells carried (I-58 「추가」).
  ///
  /// It lays [mark], the one its window picked: 🗣️I-130-Q2 (유저 2026-10-25
  /// 「창에서 마크를 고른다」). ↩️It laid the ● alone, the one mark there was.
  void markEvery(int every, InbetweenMark mark) {
    if (every < 1) {
      return;
    }
    final frames = _framesEvery(every);
    if (frames.isEmpty) {
      return;
    }
    _toggleMarksOf(frames, mark);
  }

  // ── the block markers (I-186) ────────────────────────────────────────

  /// Whether [layer]'s blocks take markers of their own.
  ///
  /// 🗣️I-186-Q2 (유저 2026-12-04): 「블록이 있는 모든 행(SE · 연출 · 트랜지션
  /// 포함)」 — the rows [LayerKind.hasBlocks] names, the question F-228 asked
  /// for the length (「블록이면 전부」), not the mark's rows. The transition
  /// row's blocks are its stored spans, not exposures: no cell of its
  /// timeline holds one ([TimelineController.canHoldMarkerAt]).
  ///
  /// 🗣️I-186-Q4 (유저 2026-12-08): 「베이스의 블록에, 싱크행마다 따로」 — a
  /// SYNCED attach row takes its own, held on its base's blocks
  /// (`TimelineExposure.mirrorMarkers`). ↩️Its markers were its base's,
  /// and it took none.
  static bool _takesMarkers(Layer layer) => layer.kind.hasBlocks;

  /// The band's cells that can hold a marker, per row — empty when no band
  /// is up ([_markableFramesForSelection]'s rung, for the markers).
  Map<LayerId, List<int>> _markerFramesForSelection() =>
      _selection.bandRowsForSelection(
        _takesMarkers,
        (rows, span) => _controllers.timelineController.markerFramesInBand(
          layerIds: [for (final row in rows) row.id],
          startIndex: span.start,
          endIndexExclusive: span.endExclusive,
        ),
      );

  bool get canToggleMarkerForSelection =>
      _markerFramesForSelection().isNotEmpty;

  bool get canToggleMarkerAtCurrentFrame => _selection.bandOrActiveRow(
    canToggleMarkerForSelection,
    _takesMarkers,
    (layer) => switch (_onRowOwnAxis(layer.id, _currentFrame)) {
      final frame? => _controllers.timelineController.canHoldMarkerOnRowAt(
        layer.id,
        frame,
      ),
      null => false,
    },
  );

  int get _currentFrame => _controllers.timelineController.currentFrameIndex;

  /// The frame [layerId]'s row keys the cut's [frame] on — its own axis,
  /// where its markers stand: a track's S row the track's
  /// ([ProjectAccess.rowAxisOffset]); the transition row the track's
  /// through the span the cut shows there, null where that span is one the
  /// cut does not edit — an O.L's mark, the storyboard's (유저 2026-09-26) —
  /// as the comma's cursor finds it
  /// (`StoryboardCursor.timelineCursorBlockOrNull`).
  int? _onRowOwnAxis(LayerId layerId, int frame) =>
      _project.isTrackTransitionLayerId(layerId)
      ? _transitionCellInCutAt(frame)
      : frame + _project.rowAxisOffset(layerId);

  /// The press of the marker button, in [color] — on the band's cells, by
  /// the mark's law over many ([_toggleMarksOf]: all in [color] → off,
  /// anything else → on them all), else on the active row's cell under the
  /// playhead.
  void toggleMarkerAtCurrentFrame(RulerMarkerColor color) {
    final timeline = _controllers.timelineController;
    final banded = _markerFramesForSelection();
    if (banded.isNotEmpty) {
      timeline.setMarkersForFrames(
        banded,
        color: timeline.bandFramesAllHoldMarker(banded, color) ? null : color,
      );
      _changes.notifyChanged();
      return;
    }
    final layer = _selection.activeLayer;
    final frame = layer == null ? null : _onRowOwnAxis(layer.id, _currentFrame);
    if (layer == null || frame == null || !canToggleMarkerAtCurrentFrame) {
      return;
    }
    timeline.toggleMarkerForLayer(
      layerId: layer.id,
      frameIndex: frame,
      color: color,
    );
    _changes.notifyChanged();
  }

  /// The marker on [layerId]'s cell at [frameIndex], counted on the row's
  /// own axis — what a block window opens a marker's place for (유저:
  /// 「마크있는곳에서 편집버튼 누르면 … 이름편집에 추가로 마커편집 항목
  /// 등장」) — or null.
  BlockMarker? markerAt(LayerId layerId, int frameIndex) =>
      _controllers.timelineController.markerOnRowAt(layerId, frameIndex);

  /// [marker] in place of the one on [layerId]'s cell at [frameIndex] (the
  /// row's own axis) — a block window's OK. One undo step; nothing where
  /// the cell holds none or already holds it.
  void setMarkerAt(LayerId layerId, int frameIndex, BlockMarker marker) {
    _controllers.timelineController.replaceMarkerOnRowAt(
      layerId,
      frameIndex,
      marker: marker,
    );
    _changes.notifyChanged();
  }

  /// Where the active row's cell under the playhead is on that row's own
  /// axis — null where the row takes no markers ([_takesMarkers]).
  MarkerCell? get markerCellAtCurrentFrame {
    final layer = _selection.activeLayer;
    final frame = layer == null || !_takesMarkers(layer)
        ? null
        : _onRowOwnAxis(layer.id, _currentFrame);
    return frame == null ? null : (layerId: layer!.id, frameIndex: frame);
  }

  /// The in-flight marker drag ([BlockMarkerDrag]), or null.
  BlockMarkerDrag? _drag;

  /// Starts a drag of the marker on [layerId]'s cell at [frameIndex] — on
  /// the panel's axis, as the press found it (I-186-Q3) — and refuses one
  /// where that cell holds none.
  bool beginMarkerDrag(LayerId layerId, int frameIndex) {
    final timeline = _controllers.timelineController;
    // The transition row's cells are read on the track's axis through the
    // spans the cut shows ([_onRowOwnAxis]) — one the cut does not edit
    // takes no marker from here; every other row's, the panel's as found.
    int? own(int frame) => _project.isTrackTransitionLayerId(layerId)
        ? _transitionCellInCutAt(frame)
        : frame;
    final from = own(frameIndex);
    Layer? movedTo(int to) => switch ((from, own(to))) {
      (final from?, final to?) => timeline.layerWithMarkerMoved(
        layerId,
        from: from,
        to: to,
      ),
      _ => null,
    };
    if (movedTo(frameIndex) == null) {
      return false;
    }
    _drag = BlockMarkerDrag(
      from: frameIndex,
      movedTo: movedTo,
      formsOf: _previewFormsOf,
      preview: _dragPreview,
      commit: (to) {
        timeline.moveMarker(layerId, from: from!, to: own(to)!);
        _changes.notifyChanged();
      },
    );
    return true;
  }

  void updateMarkerDrag(int cumulativeDelta) =>
      _drag?.update(cumulativeDelta);

  void endMarkerDrag() {
    _drag?.commit();
    _drag = null;
  }

  void cancelMarkerDrag() {
    _drag?.cancel();
    _drag = null;
  }
}
