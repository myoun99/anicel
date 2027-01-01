part of '../timeline_controller.dart';

/// A cell of a row, counted on the row's own axis — where a panel's press
/// on a row stands, once that panel has said where.
typedef RowCell = ({LayerId row, int frame});

/// THE MARKS — the inbetween marks a layer carries and its blocks' markers
/// (I-186): whether a frame has one, toggling one, the frames a band can
/// mark and setting them all — as their own object.
///
/// 🚨A collaborator carved out of `TimelineController` (the audit's SRP
/// cut, 2026-09-02). Measured before cutting: five controller members
/// shared. It reaches the controller through `_controller`.
class _TimelineMarks {
  _TimelineMarks(this._controller);

  final TimelineController _controller;

  /// The mark the cell at [frameIndex] wears: on a held cell its dot, on
  /// the HEAD of a block a person wrote its drawing's own mark
  /// ([Frame.headMark], I-185) — none on any other cell.
  InbetweenMark? markAt({required Layer layer, required int frameIndex}) {
    if (frameIndex < 0) {
      return null;
    }
    if (_headAt(layer, frameIndex) case final head?) {
      return layer.frameById(head.frameId)?.headMark;
    }
    return breakdownMarkAt(layer.timeline, frameIndex);
  }

  bool hasMarkAt({required Layer layer, required int frameIndex}) =>
      markAt(layer: layer, frameIndex: frameIndex) != null;

  /// The block a person wrote whose HEAD is [frameIndex] — where its
  /// drawing is drawn, not held on — or null.
  static TimelineDrawingBlock? _headAt(Layer layer, int frameIndex) =>
      switch (authoredDrawingBlockAt(layer.timeline, frameIndex)) {
        final block? when block.startIndex == frameIndex => block,
        _ => null,
      };

  /// A mark goes on a cell of a block a person wrote: an inbetween dot on
  /// a HELD cell (offset 1..length-1), and on the HEAD the drawing's own
  /// mark (I-185). An empty cell has no block to own one (author an
  /// unnamed frame first), and ghosts are derived — their marks are the
  /// source's.
  ///
  /// 🗣️I-185 (유저 2026-12-01): 「헤더에서 중간나누기 마크1이나 마크2
  /// 누르면 설정이랑 상관없이 항상 그 마크로 보이게」 · 「동작은 지금이랑
  /// 동일 … 마크1버튼누르면 동그라미 쳐지고, 다시누르면 동그라미
  /// 사라짐」. ↩️The head took none: it was the drawing itself.
  bool canToggleMarkAt({required Layer layer, required int frameIndex}) {
    if (frameIndex < 0) {
      return false;
    }
    return isHeldCellAt(layer.timeline, frameIndex) ||
        _headAt(layer, frameIndex) != null;
  }

  /// [mark] at the edit frame — or none, where the cell already wears it:
  /// the band's law over the one cell ([setMarksForFrames]), so a press
  /// with a band and one without are the same code.
  ///
  /// 🗣️I-130-Q1 (유저 2026-10-25): 「누른 버튼의 마크로 바뀐다」 — a cell
  /// wearing the OTHER mark takes this one, for one mark is to a cell,
  /// 「모양이 다를뿐인 같은 중간나누기」.
  ///
  /// ⛔SECOND: [toggleMarkerForLayer] is the same press — the edit frame
  /// gated, what it holds read, the band's write over the one cell. Two,
  /// so not merged (3의 규칙, CLAUDE.md 절대명령 1); a third such press
  /// merges the three.
  void toggleMarkForLayer({
    required LayerId layerId,
    required InbetweenMark mark,
  }) {
    final layer = _controller._requireLayer(layerId);
    final frameIndex = _controller._editFrameIndexFor(layerId);
    if (!canToggleMarkAt(layer: layer, frameIndex: frameIndex)) {
      return;
    }
    final wears = markAt(layer: layer, frameIndex: frameIndex);
    // The band's frames are the panel's ([_framesInBand]): the playhead's.
    setMarksForFrames({
      layerId: [_controller.currentFrameIndex],
    }, mark: wears == mark ? null : mark);
  }

  /// [entry] with [mark] on the dot at [offset] — none there when null.
  static TimelineExposure _withMark(
    TimelineExposure entry,
    int offset,
    InbetweenMark? mark,
  ) => entry.copyWith(
    breakdownMarks: sparseMapWith(entry.breakdownMarks, offset, mark),
  );

  /// 🚨결정 9 / R8-c (유저 확정 2026-08-22) — **THE BAND'S FRAMES, NOT THE
  /// PLAYHEAD'S.**
  ///
  /// > 「지우기 눌렀다고해서 **현재 행만 지우는게아니라 선택된 모든게
  /// > 지워지는걸** 말하는거임. **복사든 뭐든 마찬가지**」
  ///
  /// Every swept frame that could take a mark, per row. Delete's band rung
  /// collects BLOCK STARTS because a cel is what it removes; a mark lives on
  /// a cell of a block — a dot on a held one, the drawing's own on its head
  /// (I-185, [canToggleMarkAt]) — so this one walks frames. Same law,
  /// different unit — and naming the unit here is what stops a caller
  /// handing the wrong list to the wrong verb.
  ///
  /// Empty when the band names nothing markable, which is a real answer and
  /// not an error: a band over empty cells has no mark to make, and that
  /// press must be a no-op rather than falling through onto whatever row
  /// happens to be active.
  Map<LayerId, List<int>> markableFramesInBand({
    required Iterable<LayerId> layerIds,
    required int startIndex,
    required int endIndexExclusive,
  }) => _framesInBand(
    layerIds,
    startIndex,
    endIndexExclusive,
    takes: (layer, frameIndex) =>
        canToggleMarkAt(layer: layer, frameIndex: frameIndex),
  );

  /// The frames from [startIndex] to [endIndexExclusive] of each row that
  /// [takes], per row — a row with none left out. THE band walk of the dots
  /// and of the markers.
  ///
  /// The frames are the panel's; a track's SE row is read on its own axis
  /// ([_axisOffset]) — the markers reach it (I-186-Q2), the dots never did.
  Map<LayerId, List<int>> _framesInBand(
    Iterable<LayerId> layerIds,
    int startIndex,
    int endIndexExclusive, {
    required bool Function(Layer layer, int frameIndex) takes,
  }) {
    final byLayer = <LayerId, List<int>>{};
    for (final layerId in layerIds) {
      final layer = _rowOf(layerId);
      final offset = _axisOffset(layerId);
      final frames = <int>[
        for (var index = startIndex; index < endIndexExclusive; index += 1)
          if (takes(layer, index + offset)) index,
      ];
      if (frames.isNotEmpty) {
        byLayer[layerId] = frames;
      }
    }
    return byLayer;
  }

  /// Whether every frame in [framesByLayer] already wears [mark] — the
  /// question that turns a toggle into a SET.
  bool bandFramesAreAllMarked(
    Map<LayerId, List<int>> framesByLayer,
    InbetweenMark mark,
  ) => _everyFrame(
    framesByLayer,
    (layer, frameIndex) => markAt(layer: layer, frameIndex: frameIndex) == mark,
  );

  /// Whether [holds] of every frame in [framesByLayer] (the panel's frames,
  /// as [_framesInBand]'s).
  bool _everyFrame(
    Map<LayerId, List<int>> framesByLayer,
    bool Function(Layer layer, int frameIndex) holds,
  ) {
    for (final entry in framesByLayer.entries) {
      final layer = _rowOf(entry.key);
      final offset = _axisOffset(entry.key);
      for (final frameIndex in entry.value) {
        if (!holds(layer, frameIndex + offset)) {
          return false;
        }
      }
    }
    return true;
  }

  /// Puts [mark] on every frame in [framesByLayer] — or clears them all,
  /// when null — ONE undo step.
  ///
  /// ⚠️SET, not toggle-each. A band holding a mix would otherwise INVERT
  /// under the hand and hand back the complement of what was there, which is
  /// the one outcome nobody presses a button for. The caller asks
  /// [bandFramesAreAllMarked] which way to go, so the whole band moves
  /// together the way Delete's does.
  void setMarksForFrames(
    Map<LayerId, List<int>> framesByLayer, {
    required InbetweenMark? mark,
  }) => _editFramesAsOneStep(
    framesByLayer,
    description: 'Mark selected cells',
    headDrawing: (frame) =>
        frame.headMark == mark ? frame : frame.copyWith(headMark: mark),
    // A dot stands on a HELD cell; the head's mark is its drawing's, above.
    edit: (entry, offset) => offset == 0 || entry.breakdownMarks[offset] == mark
        ? null
        : _withMark(entry, offset, mark),
  );

  /// [edit] of the block covering each frame of [framesByLayer], at the
  /// frame's offset in it — null where it leaves the block as it is — and
  /// [headDrawing] of each drawing a frame stands on the head of, as ONE
  /// undo step. THE many-cell write of the dots and of the markers.
  void _editFramesAsOneStep(
    Map<LayerId, List<int>> framesByLayer, {
    required String description,
    required TimelineExposure? Function(TimelineExposure entry, int offset)
    edit,
    Frame Function(Frame frame)? headDrawing,
  }) => _editRowsAsOneStep(
    framesByLayer,
    edit: (before, frames) => _framesEditedLayer(
      before,
      _onOwnAxis(before, frames),
      edit,
      headDrawing: headDrawing,
    ),
    description: description,
  );

  /// Where [layerId]'s own axis stands from the panel's — a track SE row's
  /// cut start, 0 for a cut's own rows ([TimelineController._editFrameIndexFor]).
  int _axisOffset(LayerId layerId) =>
      _controller._frameOffsetForLayer?.call(layerId) ?? 0;

  /// [frames] — the panel's, as a band names them — on [row]'s own axis.
  List<int> _onOwnAxis(Layer row, List<int> frames) => [
    for (final frame in frames) frame + _axisOffset(row.id),
  ];

  /// [layerId]'s row as its marks are read: a SYNCED attach row as it
  /// shows its base's blocks, its own markers on them ([shown]).
  Layer _rowOf(LayerId layerId) => shown(_controller._requireLayer(layerId));

  /// [layer] as its marks are read — a SYNCED attach row as it shows its
  /// base's blocks ([attachedRowAsShown]: its own timeline is empty), and
  /// on them the markers it put there (I-186-Q4) — every other row as it
  /// is.
  ///
  /// Its base is asked of the stack the row stands in ([_stackOf]): the
  /// conte panel's conte rows are each cut's own (block-markers-5).
  /// ↩️The open cut's stack was asked, so a synced row of another cut
  /// showed no block to hold a marker.
  Layer shown(Layer layer) => switch (_stackOf(layer.id)) {
    final stack? => attachedRowAsShown(layer, stack),
    null => layer,
  };

  List<Layer>? _stackOf(LayerId layerId) => switch (_controller
      ._repository
      .currentProject) {
    final project? => stackWritingRow(
      project,
      layerId,
      standing: _controller._cutId,
    ),
    null => null,
  };

  /// [edit] of each row of [byLayer], read as [_rowOf] reads it — null
  /// where it changes nothing — as ONE undo step. A SYNCED row's edit is
  /// written where its markers live, on its base's blocks
  /// ([baseWithMirrorMarkersOf]); a base edited with rows of its own in
  /// one press is one write, whichever came first. THE write of the dots
  /// and of the markers.
  void _editRowsAsOneStep<V>(
    Map<LayerId, V> byLayer, {
    required Layer? Function(Layer before, V value) edit,
    required String description,
  }) {
    final written = <LayerId, ({Layer before, Layer after})>{};
    for (final MapEntry(key: layerId, value: value) in byLayer.entries) {
      final row = _rowOf(layerId);
      final base = switch (_stackOf(layerId)) {
        final stack? when isSyncedAttachedLayer(row) => attachedBaseOf(
          row,
          stack,
        ),
        _ => null,
      };
      final at = base?.id ?? layerId;
      final held = written[at];
      final after = base == null
          ? edit(held?.after ?? row, value)
          : switch (edit(row, value)) {
              final edited? => baseWithMirrorMarkersOf(
                held?.after ?? base,
                edited,
              ),
              null => null,
            };
      if (after != null) {
        written[at] = (before: held?.before ?? base ?? row, after: after);
      }
    }
    _controller.commitLayerTimelineDrags([
      ...written.values,
    ], description: description);
  }

  static Layer? _framesEditedLayer(
    Layer before,
    List<int> frameIndexes,
    TimelineExposure? Function(TimelineExposure entry, int offset) edit, {
    Frame Function(Frame frame)? headDrawing,
  }) {
    final nextTimeline = SplayTreeMap<int, TimelineExposure>.from(
      before.timeline,
    );
    // The heads the frames stand on name their drawings, each edited once
    // however many of its blocks the band takes (I-185-Q1: the drawing's).
    final heads = <FrameId>{
      if (headDrawing != null)
        for (final frameIndex in frameIndexes)
          if (_headAt(before, frameIndex) case final head?) head.frameId,
    };
    final frames = mappedOrSame(
      before.frames,
      (frame) => heads.contains(frame.id) ? headDrawing!(frame) : frame,
    );
    var changed = !identical(frames, before.frames);
    for (final frameIndex in frameIndexes) {
      final block = coveringDrawingBlockAt(before.timeline, frameIndex);
      if (block == null) {
        continue;
      }
      // ⚠️Read the entry back out of `nextTimeline`, never `before`: several
      // swept frames share ONE block, and each has to see the marks the ones
      // before it just made. Off `before`, the last write would win and
      // every earlier mark in that block would vanish.
      final entry = nextTimeline[block.startIndex];
      final edited = entry == null
          ? null
          : edit(entry, frameIndex - block.startIndex);
      if (edited == null) {
        continue;
      }
      nextTimeline[block.startIndex] = edited;
      changed = true;
    }
    return changed
        ? before.copyWith(timeline: nextTimeline, frames: frames)
        : null;
  }

  // ── the block markers (I-186) ────────────────────────────────────────

  /// Whether [frameIndex] can hold a marker: any cell of a block a person
  /// wrote — its head too (유저 「양끝에선 실루엣에 맞춰서」), where a dot
  /// cannot stand — on its exposures or its stored spans ([markedBlockAt]).
  /// A ghost's cells are its source's.
  bool canHoldMarkerAt({required Layer layer, required int frameIndex}) =>
      markedBlockAt(layer, frameIndex) != null;

  /// The marker on [frameIndex], or null where none stands.
  BlockMarker? markerAt({required Layer layer, required int frameIndex}) =>
      switch (markedBlockAt(layer, frameIndex)) {
        final block? => block.markers[frameIndex - block.start],
        null => null,
      };

  /// A marker in [color] on [layerId]'s cell at [frameIndex] (its own axis,
  /// as [markerOnRowAt]'s) — or none, where the cell already holds one in
  /// it. A marker in another colour takes this one and
  /// keeps its note: one marker to a cell, as one mark is
  /// ([toggleMarkForLayer]) — and, as its, the band's law over the one cell
  /// ([setMarkersForFrames]).
  ///
  /// ⛔SECOND: [toggleMarkForLayer] is the same press. Two, so not merged
  /// (3의 규칙, CLAUDE.md 절대명령 1); a third such press merges the three.
  void toggleMarkerForLayer({
    required LayerId layerId,
    required int frameIndex,
    required RulerMarkerColor color,
  }) {
    final layer = _rowOf(layerId);
    if (!canHoldMarkerAt(layer: layer, frameIndex: frameIndex)) {
      return;
    }
    final holds = markerAt(layer: layer, frameIndex: frameIndex)?.color;
    _editRowsAsOneStep(
      {layerId: frameIndex},
      edit: (before, frame) => layerWithMarkersEdited(
        before,
        [frame],
        (held) => _wearing(held, holds == color ? null : color),
      ),
      description: 'Mark selected cells with a marker',
    );
  }

  /// The marker on [layerId]'s cell at [frameIndex] — counted on the row's
  /// own axis (a track SE row's is the track's) — or null.
  BlockMarker? markerOnRowAt(LayerId layerId, int frameIndex) =>
      markerAt(layer: _rowOf(layerId), frameIndex: frameIndex);

  /// [marker] in place of the one on [layerId]'s cell at [frameIndex] (its
  /// own axis, as [markerOnRowAt]'s), or that one taken off where [marker]
  /// is null — the marker window's write of its note, and its removal
  /// (I-202). ONE undo step; nothing where the cell holds none.
  void replaceMarkerOnRowAt(
    LayerId layerId,
    int frameIndex, {
    required BlockMarker? marker,
  }) => _editRowsAsOneStep(
    {layerId: frameIndex},
    edit: (before, frame) => layerWithMarkersEdited(
      before,
      [frame],
      (held) => held == null ? null : marker,
    ),
    description: marker == null ? 'Delete block marker' : 'Edit block marker',
  );

  /// The rows with the marker on [from] moved to [to] — each cell counted
  /// on its row's own axis, as [markerOnRowAt]'s — or null where [to]
  /// cannot take it: a cell of no block a person wrote ([canHoldMarkerAt]),
  /// or one holding a marker of its own. A move along one row is a map of
  /// one; [from] itself is where it stood, and moves none.
  ///
  /// 🗣️I-186-Q3 (유저 2026-12-04): 「다른 블록으로도」 — so any block of
  /// the row the hand sees: the conte panel's conte row lays each cut's own
  /// layer, so a marker there goes to another cut's (block-markers-5).
  ///
  /// ↩️One row, counted on the panel's axis, till block-markers-5: the
  /// conte panel's axis is the track's, and each panel now says where its
  /// press stands on a row (`LayerMarks`).
  Map<LayerId, Layer>? rowsWithMarkerMoved({
    required RowCell from,
    required RowCell to,
  }) {
    final source = _rowOf(from.row);
    final marker = markerAt(layer: source, frameIndex: from.frame);
    if (marker == null) {
      return null;
    }
    if (to == from) {
      return const {};
    }
    final alongItsRow = to.row == from.row;
    final target = alongItsRow ? source : _rowOf(to.row);
    if (!canHoldMarkerAt(layer: target, frameIndex: to.frame) ||
        markerAt(layer: target, frameIndex: to.frame) != null) {
      return null;
    }
    final letGo = layerWithMarkersEdited(source, [from.frame], (_) => null)!;
    // ⚠️Along its row it lands on what the letting go left: the two cells
    // may be one block's, which has to keep the marker it let go of gone.
    final landed = layerWithMarkersEdited(
      alongItsRow ? letGo : target,
      [to.frame],
      (_) => marker,
    )!;
    return {if (!alongItsRow) from.row: letGo, to.row: landed};
  }

  /// The move [rowsWithMarkerMoved] answers, as ONE undo step — nothing
  /// where it answers null or none.
  void moveMarker({required RowCell from, required RowCell to}) {
    final moved = rowsWithMarkerMoved(from: from, to: to);
    if (moved == null || moved.isEmpty) {
      return;
    }
    _editRowsAsOneStep(
      moved,
      edit: (_, after) => after,
      description: 'Move block marker',
    );
  }

  /// The frames of the band that can hold a marker ([canHoldMarkerAt]).
  Map<LayerId, List<int>> markerFramesInBand({
    required Iterable<LayerId> layerIds,
    required int startIndex,
    required int endIndexExclusive,
  }) => _framesInBand(
    layerIds,
    startIndex,
    endIndexExclusive,
    takes: (layer, frameIndex) =>
        canHoldMarkerAt(layer: layer, frameIndex: frameIndex),
  );

  /// Whether every frame in [framesByLayer] already holds a marker in
  /// [color] — what turns the marker button's press into a SET, as
  /// [bandFramesAreAllMarked] does the mark's.
  bool bandFramesAllHoldMarker(
    Map<LayerId, List<int>> framesByLayer,
    RulerMarkerColor color,
  ) => _everyFrame(
    framesByLayer,
    (layer, frameIndex) =>
        markerAt(layer: layer, frameIndex: frameIndex)?.color == color,
  );

  /// A marker in [color] on every frame in [framesByLayer] — each keeping
  /// the note it had — or none on them, when null. ONE undo step.
  void setMarkersForFrames(
    Map<LayerId, List<int>> framesByLayer, {
    required RulerMarkerColor? color,
  }) => _editRowsAsOneStep(
    framesByLayer,
    edit: (before, frames) => layerWithMarkersEdited(
      before,
      _onOwnAxis(before, frames),
      (held) => _wearing(held, color),
    ),
    description: 'Mark selected cells with a marker',
  );

  /// The marker [held] becomes in [color]: its note kept, in that colour —
  /// a new one where none was held — or none, when [color] is null.
  static BlockMarker? _wearing(BlockMarker? held, RulerMarkerColor? color) =>
      color == null
      ? null
      : (held ?? const BlockMarker()).copyWith(color: color);
}
