import 'dart:collection';
import 'dart:math' as math;

import 'audio_clip.dart';
import 'block_run_move.dart';
import 'cel_bank_lanes.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_kind.dart';
import 'storyboard_coverage.dart' show ConteFrames;
import 'timeline_coverage.dart';
import 'timeline_exposure.dart';

/// What blocks laid on another row do with the blocks already there.
///
/// 🗣️F-384 (유저 2026-10-17): 「좌우 이동이 서로 위치 바꾸는것처럼 위아래
/// 행이동도 위아래 위치바꾸는느낌으로 모든 블록이동 법 통일」 — and
/// F-384-Q1 (2026-10-21): 「덮인 블록이 떠난 자리로 — 자리 바꾸기」. A MOVE
/// swaps ([LandingSwapsThem]); a file or a medium put on a row is no move
/// but an insertion, and keeps the push ([LandingPushesThem]).
sealed class LandingOnBlocks {
  const LandingOnBlocks();
}

/// The blocks landed on make way — the push an insertion makes (R12-②,
/// [startsClearingFrontier]).
final class LandingPushesThem extends LandingOnBlocks {
  const LandingPushesThem();
}

/// The blocks landed on go back to the row the move left, each on its own
/// frames ([blocksLandedOn], [timelineTakingBack]) — the move's law
/// (F-384).
///
/// [bank] answers the landing row's other lanes: a cel one of them still
/// shows stays where it is, and the move is refused rather than split the
/// link — the rule the moved cels follow (F-136).
final class LandingSwapsThem extends LandingOnBlocks {
  const LandingSwapsThem(this.bank);

  final CelBankLanes bank;
}

/// The blocks of [row] that blocks laid at [spans] land on — each span
/// alone, so a block standing in a gap between two of them is not landed
/// on, and stays (F-384-Q1: 「덮이지 않은 블록은 그대로」).
List<TimelineDrawingBlock> blocksLandedOn(
  Iterable<TimelineDrawingBlock> row,
  Iterable<({int start, int length})> spans,
) => [
  for (final block in row)
    if (spans.any(
      (span) =>
          span.start < block.endIndexExclusive &&
          block.startIndex < span.start + span.length,
    ))
      block,
];

/// The row the blocks landed on at row [target] go back to, when the rows
/// [sources] are carried [rowDelta] rows on (F-384-Q1: 「여러 행을 함께
/// 옮기면 덮인 블록이 그 묶음을 건너 반대편 행으로 갑니다 — 좌우에서 「지나간
/// 블록이 반대편으로 가는」 것과 같은 모양」): across the moved rows, to a row
/// the move left empty. The rows it enters hand theirs to the rows it leaves
/// in order — the first entered to the first left — as blocks passed along
/// one row keep their order on its other side.
///
/// ⚖️Mine, not the user's: a row the moved rows still stand on is landed
/// on only by a move that also slides along the frames. It hands its
/// blocks back the way their lander came — to the row that one left, and
/// on while that row is landed on too — until a row left empty.
///
/// The one answer for blocks and for pictures: a rows' hop on the same
/// frames inside an attach group trades the pictures by it (F-330,
/// [picturesTradedInAttachGroup]).
int rowLandedOnGoesBackTo(
  int target, {
  required Set<int> sources,
  required int rowDelta,
}) {
  final ordered = [...sources]..sort();
  final targets = {for (final source in sources) source + rowDelta};
  final home = landedOnGoBackTo(
    sources: ordered,
    targets: [for (final source in ordered) source + rowDelta],
  )[target];
  if (home != null) {
    return home;
  }
  var row = target - rowDelta;
  while (targets.contains(row)) {
    row -= rowDelta;
  }
  return row;
}

/// Where the places a carried run lands on go: each of [targets] the run
/// did not stand on — of [sources], where it stood — hands its own to a
/// place of [sources] it no longer stands on, in order, the first entered
/// to the first left, as blocks passed along one row keep their order on
/// its other side (F-384-Q1). [sources] and [targets] are parallel, each
/// in its order along the run, and neither names a place twice.
///
/// The one pairing for rows ([rowLandedOnGoesBackTo]) and for the blocks
/// of a row whose pictures trade (`picturesTradedInBlocks`, F-628).
Map<T, T> landedOnGoBackTo<T>({
  required List<T> sources,
  required List<T> targets,
}) {
  final stood = sources.toSet();
  final landed = targets.toSet();
  final entered = [
    for (final target in targets)
      if (!stood.contains(target)) target,
  ];
  final left = [
    for (final source in sources)
      if (!landed.contains(source)) source,
  ];
  assert(entered.length == left.length, 'one place left for each entered');
  return {
    for (final (place, target) in entered.indexed) target: left[place],
  };
}

/// [row] taking [returned] back, each on its own frames: a block of the
/// row one reaches makes way past it, and the push runs on as an
/// insertion's does ([startsClearingFrontier]) — the empty space absorbs it
/// before the next block moves.
///
/// ⚖️Mine, not the user's: the way the row makes room is always later.
/// A push toward frame 0 can meet the wall, and a block sent back has
/// nowhere else to stand.
///
/// A row that tiles its cut takes them back inside it ([rowTakingBack]).
SplayTreeMap<int, TimelineExposure> timelineTakingBack(
  Map<int, TimelineExposure> row,
  Iterable<TimelineDrawingBlock> returned,
) {
  var own = [
    for (final block in drawingBlocks(SplayTreeMap.of(row)))
      (start: block.startIndex, entry: block.entry),
  ];
  final back = [...returned]
    ..sort((a, b) => a.startIndex.compareTo(b.startIndex));
  for (final block in back) {
    final first = own.indexWhere(
      (mine) => mine.start + mine.entry.length! > block.startIndex,
    );
    if (first < 0) {
      continue;
    }
    final reached = own.sublist(first);
    final starts = startsClearingFrontier([
      for (final mine in reached)
        (start: mine.start, length: mine.entry.length!),
    ], frontier: block.endIndexExclusive);
    own = [
      ...own.sublist(0, first),
      for (final (position, mine) in reached.indexed)
        (start: starts[position], entry: mine.entry),
    ];
  }
  return SplayTreeMap.of({
    for (final mine in own) mine.start: mine.entry,
    for (final block in back) block.startIndex: block.entry,
  });
}

/// [own], the blocks of a row that tiles its cut, with [back] among them.
///
/// What a panel's start says is where the cut is divided: each keeps its
/// own, and ends where the next begins — the one a block comes back into the
/// middle of ends there, as it did before the move, which it had only grown
/// to cover. Two of one start are the one case with a choice: the block come
/// back has it, and the one it finds there follows it.
///
/// The one that follows stands past the other as far as the next division
/// leaves it a frame, and moves that one only where there is none.
SplayTreeMap<int, TimelineExposure> _dividedAgain(
  List<TimelineDrawingBlock> own,
  List<TimelineDrawingBlock> back,
) {
  final endOfTheOneBackAt = {
    for (final block in back) block.startIndex: block.endIndexExclusive,
  };
  final blocks = [
    for (final block in back) (order: (block.startIndex, 0), block: block),
    for (final block in own) (order: (block.startIndex, 1), block: block),
  ]..sort((a, b) {
    final (atA, laterA) = a.order;
    final (atB, laterB) = b.order;
    return atA != atB ? atA.compareTo(atB) : laterA.compareTo(laterB);
  });
  final starts = [
    for (final (order: (at, later), block: _) in blocks)
      if (later == 0) at else endOfTheOneBackAt[at] ?? at,
  ];
  for (var i = starts.length - 2; i >= 0; i -= 1) {
    starts[i] = math.min(starts[i], starts[i + 1] - 1);
  }
  for (var i = 0; i < starts.length; i += 1) {
    final (order: (at, _), block: _) = blocks[i];
    starts[i] = math.max(starts[i], i == 0 ? at : starts[i - 1] + 1);
  }
  return SplayTreeMap.of({
    for (final (i, (order: _, :block)) in blocks.indexed)
      if (i + 1 < blocks.length)
        starts[i]: _noLongerThan(block, starts[i + 1] - starts[i])
      else
        starts[i]: block.entry,
  });
}

/// [block]'s entry, cut to [frames] where it is longer.
TimelineExposure _noLongerThan(TimelineDrawingBlock block, int frames) =>
    block.length <= frames
    ? block.entry
    : block.entry.atLengthKeepingCellsToItsEnd(frames);

/// The frames [layer] tiles in the cut whose conte tiles [conte] — null for
/// a row that tiles none, whose blocks may stand past their cut's end.
///
/// ⛔Not read of the row's own first block ([layerBlockFloor]): a row riding
/// the conte that holds none yet would be told of a cut that begins at 0,
/// and what landed on it stood as far off as the conte's start.
ConteFrames? tiledFramesOf(Layer layer, ConteFrames? conte) {
  if (conte == null || !layerCoversWithoutGaps(layer)) {
    return null;
  }
  // An image row covers its cut from the front, のりしろ and all.
  return layer.kind == LayerKind.storyboard
      ? conte
      : (start: 0, endExclusive: conte.endExclusive - conte.start);
}

/// [timeline], [row]'s, taking [returned] back ([timelineTakingBack]), and
/// every block inside the frames the row tiles ([tiledFramesOf],
/// [_takingBackBefore]). Null where the blocks are more than the frames
/// there are.
///
/// 🚨Only past the end: short of it a block comes back with its own length
/// and the ones after it make way, on a row that tiles its cut as on any
/// other. ↩️Its divisions stayed where they were (727f16e199), and a trade
/// that never reached the cut's end came out otherwise than in 1.0.1
/// (유저 2027-01-02: 「기존이랑 무슨동작이 바뀌는거야? 왜 멋대로
/// 바꾸려는거고」).
///
/// [cutsAt] is where the other cuts of a line begin, where the row is one
/// of several cuts laid end to end: each takes its own back, and pushes
/// nothing of the next.
SplayTreeMap<int, TimelineExposure>? rowTakingBack(
  Layer row,
  Map<int, TimelineExposure> timeline,
  Iterable<TimelineDrawingBlock> returned, {
  required ConteFrames? conte,
  List<int> cutsAt = const [],
}) {
  final tiled = tiledFramesOf(row, conte);
  if (tiled == null) {
    return timelineTakingBack(timeline, returned);
  }
  final edges = [
    tiled.start,
    for (final at in cutsAt)
      if (at < tiled.endExclusive) at,
    tiled.endExclusive,
  ];
  final laid = SplayTreeMap<int, TimelineExposure>();
  for (var cut = 0; cut + 1 < edges.length; cut += 1) {
    bool inIt(int at) =>
        (cut == 0 || at >= edges[cut]) &&
        (cut + 2 == edges.length || at < edges[cut + 1]);
    final own = {
      for (final MapEntry(:key, :value) in timeline.entries)
        if (inIt(key)) key: value,
    };
    final back = [
      for (final block in returned)
        if (inIt(block.startIndex)) block,
    ];
    final inside = back.isEmpty
        ? own
        : _takingBackBefore(own, back, (
            start: edges[cut],
            endExclusive: edges[cut + 1],
          ));
    if (inside == null) {
      return null;
    }
    laid.addAll(inside);
  }
  return laid;
}

/// [own] taking [back] back as any row does, where that leaves every block
/// starting in [tiled]; else each keeps to where it stood, the one in front
/// cut short ([_dividedAgain]) — what stood at the cut's front stays there.
SplayTreeMap<int, TimelineExposure>? _takingBackBefore(
  Map<int, TimelineExposure> own,
  List<TimelineDrawingBlock> back,
  ConteFrames tiled,
) {
  final pushed = timelineTakingBack(own, back);
  return _keptBefore(
    pushed.keys.last < tiled.endExclusive
        ? pushed
        : _dividedAgain(
            drawingBlocks(SplayTreeMap.of(own)),
            [...back]..sort((a, b) => a.startIndex.compareTo(b.startIndex)),
          ),
    tiled,
  );
}

/// [timeline], as a landing leaves [layer]'s, with every block inside the
/// frames the row tiles ([tiledFramesOf], [_keptBefore]). Itself on a row
/// that tiles none.
SplayTreeMap<int, TimelineExposure>? timelineKeptInside(
  SplayTreeMap<int, TimelineExposure> timeline,
  Layer layer, {
  required ConteFrames? conte,
}) {
  final tiled = tiledFramesOf(layer, conte);
  return tiled == null ? timeline : _keptBefore(timeline, tiled);
}

/// [timeline] with every block before the end of [tiled]: one past it comes
/// in, the ones before it giving way a frame each as they must. Itself where
/// none is past it; null where the blocks are more than the frames there
/// are.
///
/// ⚖️Mine, not the user's: a panel that comes in holds one frame. A row a
/// move carries from may run on past the cut, and the conte may not.
SplayTreeMap<int, TimelineExposure>? _keptBefore(
  SplayTreeMap<int, TimelineExposure> timeline,
  ConteFrames tiled,
) {
  final blocks = drawingBlocks(timeline);
  if (blocks.isEmpty || blocks.last.endIndexExclusive <= tiled.endExclusive) {
    return timeline;
  }
  // What stands in front of the conte's own start is not asked of here.
  final from = math.min(tiled.start, blocks.first.startIndex);
  if (blocks.length > tiled.endExclusive - from) {
    return null;
  }
  final inside = SplayTreeMap<int, TimelineExposure>();
  var end = tiled.endExclusive;
  for (final (before, block) in blocks.indexed.toList().reversed) {
    // Room is left in front for as many as come before it.
    final start = math.max(math.min(block.startIndex, end - 1), from + before);
    inside[start] = _noLongerThan(block, end - start);
    end = start;
  }
  return inside;
}

/// The sounds of [clips] anchored to [cels] — what a cel carries when it
/// changes rows (an SE block's take anchors to its cel,
/// [AudioClip.frameId]).
List<AudioClip> clipsAnchoredTo(Iterable<AudioClip> clips, Set<FrameId> cels) =>
    [
      for (final clip in clips)
        if (cels.contains(clip.frameId)) clip,
    ];
