part of '../timeline_controller.dart';

/// THE MARKS — the inbetween marks a layer carries: whether a frame has
/// one, toggling one, the frames a band can mark and setting them all —
/// as their own object.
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
  /// 🗣️I-130-Q1 (추천 a, 답 전): a cell wearing the OTHER mark takes this
  /// one — one mark to a cell, 「모양이 다를뿐인 같은 중간나누기」.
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
    setMarksForFrames({
      layerId: [frameIndex],
    }, mark: wears == mark ? null : mark);
  }

  /// [entry] with [mark] on the dot at [offset] — none there when null.
  static TimelineExposure _withMark(
    TimelineExposure entry,
    int offset,
    InbetweenMark? mark,
  ) => entry.copyWith(
    breakdownMarks: {
      for (final MapEntry(key: other, value: wears)
          in entry.breakdownMarks.entries)
        if (other != offset) other: wears,
      offset: ?mark,
    },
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
  }) {
    final byLayer = <LayerId, List<int>>{};
    for (final layerId in layerIds) {
      final layer = _controller._requireLayer(layerId);
      final frames = <int>[
        for (var index = startIndex; index < endIndexExclusive; index += 1)
          if (canToggleMarkAt(layer: layer, frameIndex: index)) index,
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
  ) {
    for (final entry in framesByLayer.entries) {
      final layer = _controller._requireLayer(entry.key);
      for (final frameIndex in entry.value) {
        if (markAt(layer: layer, frameIndex: frameIndex) != mark) {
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
  }) => _controller._editLayersAsOneStep(
    framesByLayer,
    edit: (before, frames) => _markedFramesLayer(before, frames, mark: mark),
    description: 'Mark selected cells',
  );

  Layer? _markedFramesLayer(
    Layer before,
    List<int> frameIndexes, {
    required InbetweenMark? mark,
  }) {
    final nextTimeline = SplayTreeMap<int, TimelineExposure>.from(
      before.timeline,
    );
    // The heads the frames stand on name their drawings, each marked once
    // however many of its blocks the band takes (I-185-Q1: the drawing's).
    final heads = <FrameId>{
      for (final frameIndex in frameIndexes)
        if (_headAt(before, frameIndex) case final head?) head.frameId,
    };
    final frames = mappedOrSame(
      before.frames,
      (frame) => heads.contains(frame.id) && frame.headMark != mark
          ? frame.copyWith(headMark: mark)
          : frame,
    );
    var changed = !identical(frames, before.frames);
    for (final frameIndex in frameIndexes) {
      final block = coveringDrawingBlockAt(before.timeline, frameIndex);
      if (block == null || block.startIndex == frameIndex) {
        continue;
      }
      final offset = frameIndex - block.startIndex;
      // ⚠️Read the entry back out of `nextTimeline`, never `before`: several
      // swept frames share ONE block, and each has to see the marks the ones
      // before it just made. Off `before`, the last write would win and
      // every earlier mark in that block would vanish.
      final entry = nextTimeline[block.startIndex];
      if (entry == null || entry.breakdownMarks[offset] == mark) {
        continue;
      }
      nextTimeline[block.startIndex] = _withMark(entry, offset, mark);
      changed = true;
    }
    return changed
        ? before.copyWith(timeline: nextTimeline, frames: frames)
        : null;
  }
}
