/// The ONE rule a LEAD-edge drag follows, on either axis.
///
/// Dragging a block's front edge changes where the block STARTS and how
/// long it is, and leaves its END exactly where it was — the two changes
/// cancel at the back boundary. Everything after it therefore holds still,
/// not by a rule but by arithmetic.
///
/// What happens in FRONT is the rule, and I-21 (유저 2026-09-12) reversed
/// it: 「프리미어 프로처럼 … 앞 블록의 **헤드 그대로 두고**, 그 블록이랑
/// 현재 블록이랑 코마를 조절해서 전체적으론 안움직이도록」.
///
/// ★EVERYTHING IN FRONT KEEPS ITS HEAD. The distance comes out of the
/// EMPTY SPACE first, and when that is spent, out of the glued
/// predecessor's own LENGTH — so the pair trades frames across the one
/// boundary the hand is holding and the film in front of it does not
/// move at all. This is Premiere's ROLLING edit — but for its limit, below.
///
/// ↩️WHAT THIS REPLACED, so nobody restores it as a bug fix: the glued
/// predecessor used to TRANSLATE wholesale (same length, same internal
/// commas), dragging its own glued chain with it, and the difference
/// ended up as emptiness at the head of the axis. That rule is gone —
/// with heads pinned there is no backward ripple left to write.
///
/// ★PULLED BACK PAST ITS LAST FRAME, THE EDGE SWEEPS ON (I-179, 유저
/// 2026-11-19): 「앞엣지를 뒤로 당기면 지금 1코마째에서 멈추지만, 자기 자신
/// 없애고 뒤의 블록들도 없앨수있게. 당길때마다 뒤에 것을 없앰. 앞에 붙었던
/// 블록은 여전히 그에 맞춰 따라와서 결과적으로 코마가 늘어남」 — 「블록을
/// 사용하는거라면 모든것에 법 통일적용. 컷블록이든 뭐든」 (컷 블록은 이것으로
/// 컷이 지워지는 게 의도). A block the edge has passed whole is GONE (a
/// length of none); the one it stands in is shortened from its front, its
/// end where it was; the glued predecessor follows the edge, else the gap
/// in front grows — the rolling edit carried on through the row, as far as
/// the row's last frame. ↩️It stopped at the dragged block's own floor.
///
/// ★AND SO IT DOES PULLED FORWARD (I-237, 유저 2026-12-22): 「블록 앞엣지로
/// 뒤로 밀어서 뒤에거 없앨수있듯이, 앞으로 당겨서 앞에거 없앨수있게」. A block
/// in front the edge has passed whole is gone; the one it stands in is
/// shortened from its BACK, its head where it was; the dragged block grows
/// over all of it — as far as the head of the axis. One walk for both ways
/// ([_LeadEdgeSweep]). ↩️It stopped where the block in front was down to its
/// floor.
///
/// Every block the sweep has not reached holds still, either way.
///
/// ⚠️A BAND's edge is another verb: it takes nothing that is not the band's.
/// Pulled back it thins its blocks out ([planBlockRunThinning]), pulled
/// forward it packs them ([planBlockRunPacking]).
library;

import 'dart:math' as math;

import 'block_run_move.dart';

/// The frames a block keeps for as long as an edge has not passed it whole.
const int _leastLength = 1;

/// Where every slot sits after a lead-edge drag.
class BlockRunLeadEdgeLayout {
  const BlockRunLeadEdgeLayout({
    required this.leadingGaps,
    required this.lengths,
  });

  /// Each slot's leading gap after the drag, by original index. The FIRST
  /// slot's is the head of the axis — the frames the film begins empty.
  final List<int> leadingGaps;

  /// Each slot's length after the drag, by original index — none for a
  /// block that is gone.
  final List<int> lengths;
}

/// Plans a drag of `slots[targetIndex]`'s LEAD edge by [frameDelta] frames:
/// positive shortens the block from the front and sweeps on through the
/// blocks behind it (I-179), negative grows it over the gap and the blocks
/// in front (I-237) — the law above, walked by [_LeadEdgeSweep]. A block
/// the answer gives a length of none is gone.
///
/// ⛔A SEPARATED neighbour gives frames only on the way FORWARD: shrinking
/// from the front hands them to a block it is GLUED to, and to nobody when
/// a gap already lies between them — there the empty space simply grows,
/// which is the rule this axis always had.
BlockRunLeadEdgeLayout planBlockRunLeadEdge({
  required List<BlockMoveSlot> slots,
  required int targetIndex,
  required int frameDelta,
}) {
  assert(targetIndex >= 0 && targetIndex < slots.length, 'target must exist');
  final sweep = _LeadEdgeSweep(slots);
  if (frameDelta != 0) {
    sweep.carry(targetIndex, by: frameDelta);
  }
  return sweep.layout;
}

/// The lead edge of a band's block pulled FORWARD [pull] frames: the band's
/// blocks in front of it — [reach] of them, side by side — are PACKED.
/// 🗣️유저 2026-09-12 (I-21): 「선택한 블록의 앞에 있는 선택된 모든 블록을
/// 차례대로 1코마될때까지 밀고, 그 다음도 … 불도저로 쭉 미는느낌. 마지막
/// 선택된 블록의 헤드에서 멈추도록」.
///
/// Whatever the gap in front cannot pay for comes out of the block in front
/// — nearest first, each down to one frame before the next one is asked —
/// and a block that gave everything it had is PUSHED forward by whatever the
/// one ahead of it gives up next. Everything outside the reach keeps both
/// its head and its length: the wall the travel stops against.
BlockRunLeadEdgeLayout planBlockRunPacking({
  required List<BlockMoveSlot> slots,
  required int targetIndex,
  required int pull,
  required int reach,
}) {
  assert(targetIndex >= 0 && targetIndex < slots.length, 'target must exist');
  final starts = slotStartsOf(slots);
  final newStarts = List<int>.of(starts);
  final lengths = [for (final slot in slots) slot.length];
  final went = math.min(
    pull,
    _roomInFront(slots, targetIndex, starts: starts, reach: reach),
  );
  newStarts[targetIndex] = starts[targetIndex] - went;
  lengths[targetIndex] = slots[targetIndex].length + went;
  if (targetIndex > 0 && went > 0) {
    _tradeForward(
      slots,
      (targetIndex: targetIndex, owed: went, reach: reach, starts: starts),
      newStarts: newStarts,
      lengths: lengths,
    );
  }
  return BlockRunLeadEdgeLayout(
    leadingGaps: leadingGapsOf(starts: newStarts, lengths: lengths),
    lengths: lengths,
  );
}

/// The lead edge of a band's blocks pulled back [pull] frames: THINNED
/// OUT. Counted in blocks from the first of [selected], whatever their
/// lengths, one in every [pull] + 1 stays and the [pull] after it go —
/// each run of them swept by the rule a single lead edge follows
/// ([_LeadEdgeSweep]) to the end of its last, so the block kept in front
/// follows the edge where it touched them and the gap in front grows where
/// it did not, as one block's would. Nothing outside [selected] moves.
///
/// [selected] are slot indices, ascending and side by side — the blocks a
/// band holds on one row.
///
/// 🗣️I-179-Q1 (유저 2026-11-19): 「솎아내기 — 당긴 칸 수만큼 건너뛰며
/// 남긴다」, of 「12345678 이렇게 1장씩있고 8장선택하고 1의 앞엣지 뒤로
/// 1칸밀면 1-3-5-7- … 총 2칸밀면 1--4--7-」.
///
/// ⚠️Mine: a gap among the band's blocks is the single sweep's — the block
/// in front of one does not cross it — rather than the kept block running
/// on to the next one kept; the user's example has none.
BlockRunLeadEdgeLayout planBlockRunThinning({
  required List<BlockMoveSlot> slots,
  required List<int> selected,
  required int pull,
}) {
  assert(
    [
      for (var i = 1; i < selected.length; i += 1)
        selected[i] - selected[i - 1],
    ].every((step) => step == 1),
    'a band holds its row\'s blocks side by side',
  );
  final sweep = _LeadEdgeSweep(slots);
  for (
    var kept = 0;
    pull > 0 && kept + 1 < selected.length;
    kept += pull + 1
  ) {
    final last = selected[math.min(kept + pull, selected.length - 1)];
    final target = selected[kept + 1];
    sweep.carry(
      target,
      by: sweep.starts[last] + slots[last].length - sweep.starts[target],
    );
  }
  return sweep.layout;
}

/// A row with its lead edges carried through it — the one walk both ways of
/// a pull take (I-179, I-237).
class _LeadEdgeSweep {
  _LeadEdgeSweep(this.slots) : starts = slotStartsOf(slots);

  final List<BlockMoveSlot> slots;

  /// Where every block stood before the drag.
  final List<int> starts;

  late final List<int> _newStarts = List<int>.of(starts);
  late final List<int> _lengths = [for (final slot in slots) slot.length];

  BlockRunLeadEdgeLayout get layout => BlockRunLeadEdgeLayout(
    leadingGaps: leadingGapsOf(starts: _newStarts, lengths: _lengths),
    lengths: _lengths,
  );

  int _endOf(int index) => starts[index] + slots[index].length;

  /// Carries the lead edge of `slots[target]` [by] frames — back through the
  /// target and the blocks behind it, as far as the row's last frame, or
  /// forward through the blocks in front, as far as the head of the axis:
  /// each block it passes whole goes to a length of none, and the one it
  /// stands in keeps what it has not passed, the edge holding at the
  /// block's last frame until it has passed it whole.
  ///
  /// The other side of the edge follows it: the dragged block when the edge
  /// goes forward, the predecessor when it goes back — if the two touched.
  ///
  /// A block that is gone stands where the edge stopped, so the gaps around
  /// it read as the row does.
  void carry(int target, {required int by}) {
    final from = starts[target];
    final back = by > 0;
    final way = by.sign;
    // Every frame below is told by how far it lies from where the edge was,
    // the way it goes: one arithmetic for both.
    int away(int frame) => (frame - from) * way;
    var went = math.min(by.abs(), away(back ? _endOf(slots.length - 1) : 0));
    final gone = <int>[];
    for (
      var i = back ? target : target - 1;
      i >= 0 && i < slots.length;
      i += way
    ) {
      final near = away(back ? starts[i] : _endOf(i));
      final far = away(back ? _endOf(i) : starts[i]);
      if (went < far) {
        if (went > near) {
          went = math.min(went, far - _leastLength);
          _lengths[i] = far - went;
          _newStarts[i] = back ? from + went : starts[i];
        }
        break;
      }
      _lengths[i] = 0;
      gone.add(i);
    }
    final edge = from + went * way;
    for (final i in gone) {
      _newStarts[i] = edge;
    }
    if (!back) {
      _newStarts[target] = edge;
      _lengths[target] += went;
    } else if (target > 0 && slots[target].leadingGap == 0) {
      _lengths[target - 1] += went;
    }
  }
}

/// What a forward trade reads: which block is being dragged, how many
/// frames it is asking for, how many blocks in front it may ask and where
/// every block sat before the drag.
typedef _TradeInput = ({
  int targetIndex,
  int owed,
  int reach,
  List<int> starts,
});

/// Takes [input.owed] frames out of the blocks in front — gaps first,
/// then lengths, nearest first, each down to the floor — and PACKS what
/// lies between the last block reached and the dragged edge, each keeping
/// whatever gap it has left. The head of the last block reached never
/// moves: that is the wall the travel stops against.
///
/// Writes through [newStarts] and [lengths]; the dragged block's own start
/// and length are settled here too, because where it ends up IS what the
/// blocks in front just gave.
void _tradeForward(
  List<BlockMoveSlot> slots,
  _TradeInput input, {
  required List<int> newStarts,
  required List<int> lengths,
}) {
  final targetIndex = input.targetIndex;
  final starts = input.starts;
  var owed = input.owed;
  var reached = targetIndex;
  // What each gap has LEFT once the drag spent its share: a spent gap must
  // not reappear in the packing below.
  final gapsLeft = [for (final slot in slots) slot.leadingGap];
  for (
    var i = targetIndex - 1;
    i >= 0 && targetIndex - i <= input.reach;
    i -= 1
  ) {
    final spent = math.min(owed, slots[i + 1].leadingGap);
    gapsLeft[i + 1] = slots[i + 1].leadingGap - spent;
    owed -= spent;
    final gives = math.min(owed, slots[i].length - _leastLength);
    lengths[i] = slots[i].length - gives;
    owed -= gives;
    reached = i;
    if (owed == 0) {
      break;
    }
  }
  var cursor = starts[reached];
  for (var i = reached; i < targetIndex; i += 1) {
    newStarts[i] = cursor;
    cursor += lengths[i] + gapsLeft[i + 1];
  }
  final targetEnd = starts[targetIndex] + slots[targetIndex].length;
  newStarts[targetIndex] = cursor;
  lengths[targetIndex] = targetEnd - cursor;
}

/// How far a band's lead edge can travel FORWARD: the empty space it
/// crosses, plus the frames every block within [reach] can give up and keep
/// one.
///
/// ⛔NOT "every gap up to frame 0" (I-21): blocks outside the reach are
/// never compacted, so the wall is the head of the last block the drag may
/// touch. The FIRST block has nothing in front, so its room is the head of
/// the axis.
int _roomInFront(
  List<BlockMoveSlot> slots,
  int index, {
  required List<int> starts,
  required int reach,
}) {
  if (index == 0) {
    return starts[0];
  }
  var room = 0;
  for (var i = index - 1; i >= 0 && index - i <= reach; i -= 1) {
    room += slots[i + 1].leadingGap + slots[i].length - _leastLength;
  }
  return room;
}
