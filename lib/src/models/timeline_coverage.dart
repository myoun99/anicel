/// Coverage queries over a layer's unified timeline map, shared by the
/// timeline controller, the playback composite plan/signature, and the UI
/// state mapping so every consumer agrees on what a frame shows.
///
/// A drawing entry at `s` with length `n` covers `[s, s + n)`; every
/// timeline entry is a drawing (inbetween dots live INSIDE entries as
/// [TimelineExposure.breakdownMarks]). Everything else is empty
/// (rendered as "X" cells). Lookups use the SplayTreeMap navigation
/// methods (lastKeyBefore / firstKeyAfter), so a query costs O(log n).
library;

import 'dart:collection';

import 'frame.dart' show InbetweenMark;
import 'frame_id.dart';
import 'timeline_exposure.dart';

/// Which edge of a drawing block a comma adjustment grabs.
enum TimelineBlockEdge { start, end }

/// A drawing entry located on the timeline: its start index plus the entry.
class TimelineDrawingBlock {
  const TimelineDrawingBlock({required this.startIndex, required this.entry})
    : assert(startIndex >= 0);

  final int startIndex;
  final TimelineExposure entry;

  int get length => entry.length!;
  int get endIndexExclusive => startIndex + length;
  FrameId get frameId => entry.frameId!;

  bool covers(int frameIndex) =>
      frameIndex >= startIndex && frameIndex < endIndexExclusive;
}

/// The drawing block whose start is the last drawing key at or before
/// [frameIndex]; `null` when no drawing starts at or before it. The result
/// does NOT necessarily cover [frameIndex] — see [coveringDrawingBlockAt].
TimelineDrawingBlock? lastDrawingBlockAtOrBefore(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) {
  if (frameIndex < 0 || timeline.isEmpty) {
    return null;
  }

  final key = timeline.containsKey(frameIndex)
      ? frameIndex
      : timeline.lastKeyBefore(frameIndex);
  if (key == null) {
    return null;
  }
  return TimelineDrawingBlock(startIndex: key, entry: timeline[key]!);
}

/// The drawing block covering [frameIndex], or `null` when the cell is
/// empty (an "X" cell).
TimelineDrawingBlock? coveringDrawingBlockAt(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) {
  final block = lastDrawingBlockAtOrBefore(timeline, frameIndex);
  if (block == null || !block.covers(frameIndex)) {
    return null;
  }
  return block;
}

/// The block a person WROTE covering [frameIndex]: [coveringDrawingBlockAt]
/// with a ghost read as no block — a ghost is what a hold or a repeat
/// projects from the block that owns it, and it goes when that block goes
/// (`laneExposesFrame`'s filter), so a verb standing on one stands on
/// nothing of its own.
TimelineDrawingBlock? authoredDrawingBlockAt(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) => switch (coveringDrawingBlockAt(timeline, frameIndex)) {
  final block? when !block.entry.ghost => block,
  _ => null,
};

/// Whether [frameIndex] is a HELD cell of a drawn block: covered past the
/// block's head, where its drawing is held on rather than drawn. A ghost's
/// cells are derived from its source, so none of them is held.
bool isHeldCellAt(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) {
  final block = authoredDrawingBlockAt(timeline, frameIndex);
  return block != null && frameIndex > block.startIndex;
}

/// The frame id exposed at [frameIndex]; `null` for empty cells.
FrameId? exposedFrameIdAt(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) {
  return coveringDrawingBlockAt(timeline, frameIndex)?.frameId;
}

/// The first drawing block starting strictly after [frameIndex].
TimelineDrawingBlock? nextDrawingBlockAfter(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) {
  final key = timeline.firstKeyAfter(frameIndex);
  if (key == null) {
    return null;
  }
  return TimelineDrawingBlock(startIndex: key, entry: timeline[key]!);
}

/// Where the UNIT covering [frameIndex] starts — its drawing block's start,
/// or, on an empty cell, that cell.
///
/// 🚨★★A UNIT IS A DRAWING BLOCK OR ONE EMPTY CELL (F-175). 유저
/// 2026-09-21: 「빈 공간 한칸은 블럭으로서 한칸으로 쳐서」. The first reading
/// counted a whole empty STRETCH as one step, the way the sheet prints its
/// `x` once; the user answered with the case (2026-09-24): 「AxxB가 있으면,
/// 첫번째 빈공간 x에 서면 A의 그림은 보이고 B는 안보여야하는데 B가 보임 …
/// 앞뒤2개 보이게 설정한거라면 B가 보이는게 맞음」 — every empty cell is a
/// step of its own.
int unitStartAt(SplayTreeMap<int, TimelineExposure> timeline, int frameIndex) =>
    coveringDrawingBlockAt(timeline, frameIndex)?.startIndex ?? frameIndex;

/// Where the unit after the one covering [frameIndex] starts; null on an
/// empty cell with nothing drawn anywhere after it.
///
/// 🚨F-175 (유저 2026-09-21): 「어니언스킨 블록 단위일때, 사이에 빈 공간
/// 있는데도 그 너머의 첫번째 블럭이 인식됨. 빈 공간 한칸은 블럭으로서
/// 한칸으로 쳐서 빈공간이면 다음 1번의 어니언스킨 안보이게.」
///
/// ⛔NOT [nextDrawingBlockAfter], which jumps OVER empty cells to the
/// drawing beyond them — the editing code depends on that jump, so the two
/// walks stay two: one answers "the next drawing", this one "the next
/// step".
int? nextUnitStartAfter(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) {
  final covering = coveringDrawingBlockAt(timeline, frameIndex);
  if (covering != null) {
    // A drawing's next unit starts where it ends: a drawing starting right
    // there, or the empty cell that follows it.
    return covering.endIndexExclusive;
  }
  // On an empty cell the next unit is the next cell — while anything is
  // still drawn ahead to walk towards.
  return nextDrawingBlockAfter(timeline, frameIndex) == null
      ? null
      : frameIndex + 1;
}

/// Where the unit before the one starting at [unitStart] starts; null at
/// the head of the sheet.
int? previousUnitStartBefore(
  SplayTreeMap<int, TimelineExposure> timeline,
  int unitStart,
) {
  if (unitStart <= 0) {
    return null;
  }
  return unitStartAt(timeline, unitStart - 1);
}

/// The block-owned inbetween dot (중간나누기 ○ ●) that renders at
/// [frameIndex] — the mark the covering block carries there — or null.
InbetweenMark? breakdownMarkAt(
  SplayTreeMap<int, TimelineExposure> timeline,
  int frameIndex,
) {
  final block = coveringDrawingBlockAt(timeline, frameIndex);
  return block?.entry.breakdownMarks[frameIndex - block.startIndex];
}

/// One past the last authored cell: the maximum drawing block end. Zero
/// for an empty timeline.
int authoredTimelineExtent(SplayTreeMap<int, TimelineExposure> timeline) {
  final lastKey = timeline.lastKey();
  if (lastKey == null) {
    return 0;
  }
  return lastKey + timeline[lastKey]!.length!;
}

/// All drawing blocks in start order.
List<TimelineDrawingBlock> drawingBlocks(
  SplayTreeMap<int, TimelineExposure> timeline,
) {
  return [
    for (final entry in timeline.entries)
      TimelineDrawingBlock(startIndex: entry.key, entry: entry.value),
  ];
}

/// The drawing blocks showing on any frame of `[start, endExclusive)`, in
/// start order — found by the keys, not by walking the row: a film's sound
/// row holds a block to every line, and its conte asks a cut at a time.
List<TimelineDrawingBlock> drawingBlocksOver(
  SplayTreeMap<int, TimelineExposure> timeline, {
  required int start,
  required int endExclusive,
}) => [
  for (
    var block =
        coveringDrawingBlockAt(timeline, start) ??
        nextDrawingBlockAfter(timeline, start);
    block != null && block.startIndex < endExclusive;
    block = nextDrawingBlockAfter(timeline, block.startIndex)
  )
    block,
];

/// Validates the coverage invariant: drawing blocks must not overlap the
/// next drawing start. Throws [ArgumentError] on violation.
void validateTimelineCoverage(SplayTreeMap<int, TimelineExposure> timeline) {
  TimelineDrawingBlock? previous;
  for (final entry in timeline.entries) {
    final block = TimelineDrawingBlock(
      startIndex: entry.key,
      entry: entry.value,
    );
    if (previous != null && previous.endIndexExclusive > block.startIndex) {
      throw ArgumentError(
        'Timeline drawing blocks overlap: '
        '[${previous.startIndex}, ${previous.endIndexExclusive}) and '
        '[${block.startIndex}, ${block.endIndexExclusive}).',
      );
    }
    previous = block;
  }
}
