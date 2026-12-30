/// The ONE rule a block-run drag follows, on either axis.
///
/// A drag answers TWO questions, and it answers both every time. What
/// SEQUENCE does the release leave — the run's rank among the blocks it is
/// not part of, measured against the frames they hold in the ORIGINAL
/// layout? And WHERE in that sequence does the run sit — inside the free
/// space its new neighbours leave it, with the follower absorbing the
/// difference so everything past the run holds still?
///
/// Re-timing and reordering are therefore not two modes. A reorder is a
/// drag whose FIRST answer changed; it still has a second answer, and the
/// hand keeps its hold on the run once the sequence has flipped. Asking the
/// second question only when the rank HELD was a real bug: a run that had
/// just swapped stopped dead on its seat, so the empty frames past it were
/// unreachable for the rest of that drag, and from there on only the cursor
/// moved — which reads as "the swap is measured from where I started
/// dragging" (UI 피드백 08-14 #5, both halves of it).
///
/// Measuring the rank against ORIGINAL positions is what keeps the rule
/// stable — a rank read off previewed positions would chase itself, since
/// re-timing moves the very seats the next step compares to.
///
/// This started on the cut axis and the frame axis kept BULLDOZING — a
/// slide that shoved its neighbours along. They are the same motion on two
/// axes, so the rule lives here once, and the axes differ only in what a
/// slot is made of and what a landing commits to.
library;

/// One block as the move planner sees it: the empty space in front of it,
/// and its own length.
///
/// A cut's is its leading gap and its duration; a drawing block's is the
/// distance from the previous block's end (frame 0 for the first) and its
/// exposure length. Every block carrying its own leading space is what
/// lets "the commas never change" be one sentence on both axes.
typedef BlockMoveSlot = ({int leadingGap, int length});

/// Each slot's absolute start, in order: the cursor walk every planner
/// opens with — gap, start, length, gap, start, length…
List<int> slotStartsOf(List<BlockMoveSlot> slots) {
  final starts = <int>[];
  var cursor = 0;
  for (final slot in slots) {
    cursor += slot.leadingGap;
    starts.add(cursor);
    cursor += slot.length;
  }
  return starts;
}

/// The inverse of [slotStartsOf]: each position's leading gap, given the
/// starts and lengths of the positions in order — the distance from the
/// previous position's end (frame 0 for the first). What every planner
/// closes with, since a layout speaks in gaps.
List<int> leadingGapsOf({
  required List<int> starts,
  required List<int> lengths,
}) {
  final gaps = <int>[];
  var previousEnd = 0;
  for (var position = 0; position < starts.length; position += 1) {
    gaps.add(starts[position] - previousEnd);
    previousEnd = starts[position] + lengths[position];
  }
  return gaps;
}

/// Where each of [blocks] starts once everything from [frontier] on has to
/// clear it — THE push an insertion makes, on either axis.
///
/// A block the frontier has not reached keeps its start. One it has reached
/// moves just past it, and the frontier travels on from that block's new
/// end, so the empty space between blocks absorbs the push before it
/// reaches the next one. The frame axis wrote this twice (a cross-layer
/// drop, "+ add frames" at a run's end) and the cut axis took its room
/// from one gap only — F-97 (유저 2026-09-12): 「이런거 애초에 프레임블록
/// 로직이랑 똑같이 법 통일」.
///
/// [blocks] run in order along the axis.
List<int> startsClearingFrontier(
  Iterable<({int start, int length})> blocks, {
  required int frontier,
}) {
  final starts = <int>[];
  var reach = frontier;
  for (final block in blocks) {
    final start = block.start < reach ? reach : block.start;
    starts.add(start);
    reach = start + block.length;
  }
  return starts;
}

/// Where every slot sits after the move.
class BlockRunMoveLayout {
  BlockRunMoveLayout({
    required List<BlockMoveSlot> slots,
    required this.order,
    required this.leadingGaps,
  }) : assert(
         order.length == leadingGaps.length,
         'Every slot in the new order needs its leading gap.',
       ),
       starts = slotStartsOf([
         for (var position = 0; position < order.length; position += 1)
           (
             leadingGap: leadingGaps[position],
             length: slots[order[position]].length,
           ),
       ]);

  /// The slots' ORIGINAL indices, in the order the release would leave.
  final List<int> order;

  /// Parallel to [order]: the leading gap of each POSITION after the move.
  /// The gaps belong to positions rather than to the blocks that arrive in
  /// them, so a permutation reads the same numbers in a new sequence; what
  /// a move can still change is the pair around the run, which trade the
  /// slack the run slid through.
  final List<int> leadingGaps;

  /// Parallel to [order]: the frame each slot starts on.
  final List<int> starts;

  /// Whether the sequence changed rather than only the timing.
  bool get isReorder {
    for (var position = 0; position < order.length; position += 1) {
      if (order[position] != position) {
        return true;
      }
    }
    return false;
  }

  /// Where the slot originally at [slotIndex] now starts.
  int startOf(int slotIndex) => starts[order.indexOf(slotIndex)];
}

/// Plans a move of `slots[runStart..runEnd]` (inclusive, contiguous) by
/// [frameDelta] frames.
///
/// The run is clamped into the free space of whatever rank it lands at, so
/// a move never overlaps a neighbour and never pushes one: running out of
/// room means the run stops at contact, and the hand reaching INTO that
/// neighbour means the order changes — after which the run goes on being
/// clamped into the free space of the rank it just took. Pushing the
/// followers along was the old shove — that behaviour belongs to the
/// push/pull buttons, which take a scope, not to a drag.
///
/// [heldAt] is the frame of the axis the hand went down on, where a hand
/// holds this run. Null where none does — a row that goes with the one the
/// hand is on, or a verb that says how far: then the run goes the frames it
/// is asked and no further, passing a neighbour only where that is what it
/// takes, and stopping short where it cannot stand there.
///
/// [axisEndExclusive] is where the axis stops, for the axes that have an
/// end. The LAST slot is otherwise unbounded on the right — the cut axis
/// and an ordinary drawing row both want that, since a cut may run off the
/// end of the movie and a block may sit past the end of its cut. A row that
/// lives INSIDE something (the storyboard's, which tiles its cut) passes
/// that thing's end, and then a gapless row is rigid in both directions:
/// no free space anywhere, so every move it allows is a reorder.
BlockRunMoveLayout planBlockRunMove({
  required List<BlockMoveSlot> slots,
  required int runStart,
  required int runEnd,
  required int frameDelta,
  int? heldAt,
  int? axisEndExclusive,
}) {
  final starts = slotStartsOf(slots);

  final runFrom = starts[runStart];
  final runTo = starts[runEnd] + slots[runEnd].length;
  final runLength = runTo - runFrom;
  final wanted = runFrom + frameDelta;

  // The blocks that are NOT moving, at the positions they hold throughout
  // the drag. The run is contiguous, so the ones before it in the list are
  // exactly the ones before it in rank.
  final rest = <_Resting>[
    for (var index = 0; index < slots.length; index += 1)
      if (index < runStart || index > runEnd)
        (
          index: index,
          start: starts[index],
          endExclusive: starts[index] + slots[index].length,
        ),
  ];
  final room = _RunRoom(
    rest: rest,
    home: runStart,
    runFrom: runFrom,
    runLength: runLength,
    axisEndExclusive: axisEndExclusive,
  );

  // 🚨★★ THE RULE (유저 2026-12-30, card
  // a-block-trades-places-by-a-rule-the-hand-expects-Q1 → b): **a run
  // trades places with a neighbour the moment the cursor crosses that
  // neighbour's edge.**
  //
  // > 「드래그는 커서랑 떨어지는게 싫었던건데, 절반은 그걸 애매하게
  // > 지킬뿐이라 솔직히 떨어질거면 확실히 떨어지되 직관성을 최대한
  // > 살리는게 좋아보여. 경계넘으면 방식으로.」
  //
  // Going right the edge is the neighbour's first frame, going left its
  // last; the empty frames between are slid through before either, however
  // near the neighbour the hand holds the run. So the block may leave the
  // hand at that instant — a short one passing a long one goes all that
  // one's length — and is under it again as soon as the hand has gone as
  // far.
  //
  // 📐Read in the ORIGINAL layout — the invariant every version of this
  // guarded. Judging against the PREVIEW makes a run chase its own tail.
  //
  // ↩️T14 (유저 2026-08-14) had it trade once the cursor reached the seat
  // it would SIT IN — a travel of the neighbour's whole length:
  //
  // > 「**커서랑 판정이랑 일치**하도록. A가 10코마 끌어야하는거. 그게
  // > 직관적임 … A10코마 B1코마의 경우 … **A를 1코마 끌면 A가 바뀌게
  // > 되는거니까**」
  //
  // and 2026-08-30 (안 A) that the empty frames before it are gone through
  // first — which stands:
  //
  // > 「빈칸을 먼저 지난다 … 선택이 빈칸으로 들어가고 4 는 제자리.
  // > **빈칸을 다 쓴 뒤에야 4 와 자리를 바꿉니다**」
  //
  // ⛔Before T14 it was midpoint against midpoint: a 1-frame block had to
  // travel 5.5 to pass a 10-frame one.
  final rank = room.rankOf(
    wanted,
    cursor: heldAt == null ? null : heldAt + frameDelta,
  );

  final moving = [for (var i = runStart; i <= runEnd; i += 1) i];
  final others = [for (final other in rest) other.index];
  final order = <int>[...others.take(rank), ...moving, ...others.skip(rank)];

  // 🚨★★★ EVERY BLOCK IS ALWAYS HEADING HOME (유저 H9/H10, 2026-08-22).
  //
  // > 「**원래 공간으로 회귀하려하는 시스템**을 넣고싶음. 지금 1,2,3,4가
  // > 바뀐위치에 그냥 고정되있는데, 그게아니라 **원래 위치가 비어있다면
  // > 거기로 최대한 회귀**하는 거」
  //
  // > 「**집으로 향하는 길이 비어있으면 최대한 그 길 향해서 이동**하도록
  // > 하는게 목표야. **집이 비어있으면 집으로이동 / 아니면 지금처럼
  // > 원래자리 고정이 아니야**」
  //
  // ⛔NOT A CONDITIONAL, A GRADIENT — the second sentence is the user
  // striking down exactly the two-branch reading of the first. There is no
  // "home was taken, so now something else decides". A block walks toward
  // the frame it started on and stops where the road stops. Home free means
  // it arrives; home taken means it parks against whatever took it.
  //
  // ⛔Two earlier answers are retired by this and neither may come back:
  //
  //  * gaps travelling WITH the block put the head of a sparse row on the
  //    wrong block — two blocks at 18 and 21 with an 18-frame empty head
  //    have gaps 18 and 0, so a swap carried the 0 to the front and the
  //    block landed on frame 1;
  //  * gaps staying with the POSITION (R5 #13, which fixed that) is what
  //    the user photographed: a positional gap has no memory of where its
  //    block was, so the blocks a run passes freeze wherever the
  //    permutation left them, and a run jumping from last place to first
  //    hands its big leading gap to whoever lands there.
  //
  // ★An anchor has that memory and says both in one line. The 18/21 pair
  // still trades places — P heads for 18, finds the run standing on it, and
  // parks at 21, which is where the other block was. R5 #13's case is a
  // SPECIAL CASE of heading home, not a rule beside it.
  //
  // The run's own start is PINNED, never nudged: it is the one the hand
  // holds, so the others answer around it — backwards on the near side,
  // forwards on the far one.
  final runPosition = rank;
  final afterRun = rank + moving.length;

  // Each block's own starting frame — the anchor it returns to.
  final anchorOf = <int, int>{
    for (var index = 0; index < slots.length; index += 1) index: starts[index],
  };

  final floor = room.floorAt(rank);
  final ceiling = room.ceilingAt(rank);
  var landed = wanted < floor ? floor : wanted;
  if (ceiling != null && landed > ceiling) {
    landed = ceiling < floor ? floor : ceiling;
  }

  // The run travels as ONE unit: every member keeps the distance it already
  // held from the run's head, internal gaps included.
  final placed = _placeAll(order, runPosition, afterRun, landed, starts, runFrom, slots, anchorOf, runLength);

  // The layout speaks in leading gaps, so the absolute places become the
  // distances between them.
  final gaps = leadingGapsOf(
    starts: placed,
    lengths: [for (final index in order) slots[index].length],
  );
  return BlockRunMoveLayout(slots: slots, order: order, leadingGaps: gaps);
}

List<int> _placeAll(List<int> order, int runPosition, int afterRun, int landed, List<int> starts, int runFrom, List<BlockMoveSlot> slots, Map<int, int> anchorOf, int runLength) {
  final placed = List<int>.filled(order.length, 0);
  for (var position = runPosition; position < afterRun; position += 1) {
    placed[position] = landed + (starts[order[position]] - runFrom);
  }
  
  // BEHIND the run, right to left: head for home and get as far along that
  // road as the block ahead of you (ultimately the run) leaves open. Frame 0
  // is the wall.
  var limit = landed;
  for (var position = runPosition - 1; position >= 0; position -= 1) {
    final length = slots[order[position]].length;
    final home = anchorOf[order[position]]!;
    var start = home + length > limit ? limit - length : home;
    if (start < 0) {
      start = 0;
    }
    placed[position] = start;
    limit = start;
  }
  
  // AHEAD of the run, left to right: the same sentence, mirrored.
  var ahead = landed + runLength;
  for (var position = afterRun; position < order.length; position += 1) {
    final home = anchorOf[order[position]]!;
    final start = home < ahead ? ahead : home;
    placed[position] = start;
    ahead = start + slots[order[position]].length;
  }
  return placed;
}

/// A block that is not moving, where it stands in the original layout.
typedef _Resting = ({int index, int start, int endExclusive});

/// The room a run has among the blocks [rest] at each rank it could take
/// among them, [home] being its own.
///
/// 🚨A block only ever gives way to a run that has CROSSED it. The ones the
/// run has not reached are WALLS: a slide stops at contact instead of
/// bulldozing, which is the rule this whole library was extracted for. The
/// crossed ones are exactly those between [home] and the rank, and they
/// need the frames the run leaves them: it goes at least their length, so
/// they stand between where it was and where it is.
class _RunRoom {
  const _RunRoom({
    required this.rest,
    required this.home,
    required this.runFrom,
    required this.runLength,
    required this.axisEndExclusive,
  });

  final List<_Resting> rest;
  final int home;

  /// Where the run started, and how long it is.
  final int runFrom;
  final int runLength;
  final int? axisEndExclusive;

  /// The least frames a run at [rank] has gone: the length of every block
  /// it crossed.
  int _crossed(int rank) {
    final (from, to) = rank < home ? (rank, home) : (home, rank);
    var length = 0;
    for (var at = from; at < to; at += 1) {
      length += rest[at].endExclusive - rest[at].start;
    }
    return length;
  }

  /// The first frame the run may start on at [rank].
  int floorAt(int rank) => rank > home
      ? runFrom + _crossed(rank)
      : rank == 0
      ? 0
      : rest[rank - 1].endExclusive;

  /// The last frame the run may start on at [rank] — null where nothing
  /// ends it.
  int? ceilingAt(int rank) {
    if (rank < home) {
      return runFrom - _crossed(rank);
    }
    final contact = rank < rest.length ? rest[rank].start - runLength : null;
    final end = axisEndExclusive;
    final last = end == null ? null : end - runLength;
    return contact == null || (last != null && last < contact)
        ? last
        : contact;
  }

  /// The rank of a run asked to start on [wanted]: past every block that
  /// stands in its way there and that it reaches — its hand's frame
  /// [cursor] over that block's near edge, or, with no hand on it, [wanted]
  /// far enough to have crossed the whole of it.
  int rankOf(int wanted, {required int? cursor}) {
    var rank = home;
    while (wanted > runFrom &&
        rank < rest.length &&
        wanted > rest[rank].start - runLength &&
        (cursor == null
            ? wanted >= floorAt(rank + 1)
            : cursor >= rest[rank].start)) {
      rank += 1;
    }
    while (wanted < runFrom &&
        rank > 0 &&
        wanted < rest[rank - 1].endExclusive &&
        (cursor == null
            ? wanted <= runFrom - _crossed(rank - 1)
            : cursor < rest[rank - 1].endExclusive)) {
      rank -= 1;
    }
    return rank;
  }
}
