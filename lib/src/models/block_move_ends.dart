import 'dart:math' as math;

import 'layer.dart';
import 'timeline_coverage.dart';

/// A place where a moving block meets a block of its row that stays, with
/// no empty frame between them: the row it is on, in the rows the panel
/// handed in, and the frame edge they share.
typedef BlockMoveTouch = ({int row, int frame});

/// A block move's two ends and where its blocks meet the blocks that stay
/// (card a-block-drag-draws-its-two-ends-down-the-frame-area).
///
/// 🗣️유저 2026-12-01: 「블록 움직일때 뭔가 움직이는 대상 블록 양끝(선택범위로
/// 묶어진 블록 포함. 근본적)에 … 세로선 프레임영역에 표시 … 다른블록에
/// 맞닿으면 세로선 강조선으로」 — [start] and [endExclusive] are the outer
/// edges of every block the move carries, across the rows it carries them
/// on. Q1 (「같은 행의 이웃에 맞닿을 때만 강조」): an end is emphasized
/// ([startTouches], [endTouches]) when a block on it meets a block of its
/// OWN row that stays — a block of another row ending there is not a touch.
/// Q2 (inner-short, 유저 2026-12-05: 「안쪽 행이 붙으면 그 행에만 짧은
/// 강조선」): a meeting short of the outer ends is one of [innerTouches],
/// drawn on its row alone.
typedef BlockMoveEnds = ({
  int start,
  int endExclusive,
  bool startTouches,
  bool endTouches,
  List<BlockMoveTouch> innerTouches,
});

/// A block as a panel lays it on a row: its frames along the panel's axis,
/// [start] to [endExclusive] — held inside what shows it, where a panel
/// holds it so — and the [entry] that is the block: a cel's exposure, an
/// instruction's span.
typedef BlockOnRow = ({int start, int endExclusive, Object entry});

/// [layer]'s blocks as they lie on its own frames: its cels' exposures
/// ([drawingBlocks]) and its instructions' spans — an O.L on the
/// transition row is a block a hand moves as a cel's is.
///
/// ⛔Not a ghost: a hold or a repeat fills to the next block it meets
/// (`rederiveRunBehaviors`), so a ghost read as a neighbour met every
/// block moved after it. 🗣️유저 F-675 (12-09): 「앞 블록이 홀드면 닿는거라는
/// 판정인지 계속 주황선인데, 실제로 닿는거만 주황색 선 되도록」 — a ghost
/// neither moves nor stands in a move's way (F-137), and no block meets it.
List<BlockOnRow> blocksOnRow(Layer layer) => [
  for (final block in drawingBlocks(layer.timeline))
    if (!block.entry.ghost)
      (
        start: block.startIndex,
        endExclusive: block.endIndexExclusive,
        entry: block.entry,
      ),
  for (final MapEntry(key: start, value: span) in layer.instructions.entries)
    (start: start, endExclusive: start + span.length, entry: span),
];

/// The ends of the blocks a move carries, read off the rows as they stood
/// ([before], every row the panel shows, in its order) and as the move
/// lands them ([landed], the rows the move's band covers, keyed by their
/// place in [before]), inside the [band] the move lands on — null when it
/// carries no block there.
///
/// A block moves when the move laid it: its entry stood somewhere before,
/// and not where it lies now. ⛔Not 「every block inside the band」: a move
/// lifts only the blocks its own land on (`planMultiRowRangeMove`), so a
/// block standing in a gap of the band stays, and a block met there is a
/// neighbour. A block an edge drag stretched, or a frame a drag added, has
/// no entry that stood before — such drags carry no block, and draw no
/// ends.
BlockMoveEnds? blockMoveEnds({
  required List<List<BlockOnRow>> before,
  required Map<int, List<BlockOnRow>> landed,
  required ({int start, int endExclusive}) band,
}) {
  final stood = <Object>{
    for (final row in before)
      for (final block in row) block.entry,
  };
  final moving = <({int row, BlockOnRow block})>[];
  final staying = <int, List<BlockOnRow>>{};
  for (final MapEntry(key: row, value: blocks) in landed.entries) {
    final was = {for (final block in before[row]) block.start: block.entry};
    for (final block in blocks) {
      final carried =
          block.start >= band.start &&
          block.endExclusive <= band.endExclusive &&
          was[block.start] != block.entry &&
          stood.contains(block.entry);
      if (carried) {
        moving.add((row: row, block: block));
      } else {
        (staying[row] ??= []).add(block);
      }
    }
  }
  if (moving.isEmpty) {
    return null;
  }
  final start = moving.map((each) => each.block.start).reduce(math.min);
  final end = moving.map((each) => each.block.endExclusive).reduce(math.max);
  final touches = <BlockMoveTouch>[
    for (final (:row, :block) in moving) ...[
      if (staying[row]?.any((s) => s.endExclusive == block.start) ?? false)
        (row: row, frame: block.start),
      if (staying[row]?.any((s) => s.start == block.endExclusive) ?? false)
        (row: row, frame: block.endExclusive),
    ],
  ];
  return (
    start: start,
    endExclusive: end,
    startTouches: touches.any((touch) => touch.frame == start),
    endTouches: touches.any((touch) => touch.frame == end),
    innerTouches: [
      for (final touch in touches)
        if (touch.frame != start && touch.frame != end) touch,
    ],
  );
}
