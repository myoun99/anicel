import 'attached_layer_resolve.dart' show isSyncedAttachedLayer;
import 'block_row_swap.dart';
import 'cel_rekey.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'timeline_coverage.dart'
    show TimelineDrawingBlock, coveringDrawingBlockAt;
import 'timeline_repeat.dart' show ghostFreeTimeline;

/// The PICTURES a rows' hop on the same frames trades inside one attach
/// group — a base and its SYNCED rows, which show one set of blocks — with
/// every cel, name, exposure and link staying where it is.
///
/// 🗣️F-330 (유저 2026-10-10): 「같은 위치에 대한 행이동은 타임라인을 바꾸는게
/// 아니고 서로의 그림을 바꾸는거라 가능해도될듯」 — and I-98 (10-14): 「싱크행
/// 이라도 선택/드래그로 블록끼리 자리바꾸는 이동은 가능하도록. 내부 그림만
/// 바꿔치기 하는 느낌」.
///
/// [group] is the group's rows in the order the rows show them, [sources]
/// the ones the selection holds, carried [rowDelta] rows on; [baseCels] the
/// base's cels the selection covers. Each source row's picture goes
/// [rowDelta] rows on, and the rows it lands on hand theirs back across the
/// moved rows, as a move's landed-on blocks go ([rowLandedOnGoesBackTo]). A
/// row's cel for the base's cel is that cel on the base and its link on a
/// synced row.
///
/// Null when a source is no row of [group] or is carried off it, or when a
/// row the trade passes through has no cel for one of [baseCels]. ⚖️Mine,
/// not the user's: a synced row is given a cel for every base cel (its
/// mount stores the complete links, a cel born on the base is born on its
/// rows), so a row without one is an orphan with nowhere to hang a picture
/// — and a trade makes no cel.
List<CelPictureMove>? picturesTradedInAttachGroup({
  required List<Layer> group,
  required Iterable<LayerId> sources,
  required int rowDelta,
  required Iterable<FrameId> baseCels,
}) {
  final indexOf = {for (final (index, row) in group.indexed) row.id: index};
  final from = <int>{};
  for (final source in sources) {
    final index = indexOf[source];
    final landing = index == null ? -1 : index + rowDelta;
    if (landing < 0 || landing >= group.length) {
      return null;
    }
    from.add(index!);
  }
  if (rowDelta == 0 || from.isEmpty) {
    return null;
  }
  final entered = {for (final index in from) index + rowDelta}.difference(
    from,
  );
  final hops = [
    for (final index in from) (index, index + rowDelta),
    for (final index in entered)
      (
        index,
        rowLandedOnGoesBackTo(index, sources: from, rowDelta: rowDelta),
      ),
  ];
  final moves = <CelPictureMove>[];
  for (final baseCel in baseCels.toSet()) {
    for (final (fromIndex, toIndex) in hops) {
      final (fromRow, toRow) = (group[fromIndex], group[toIndex]);
      final fromCel = _celOf(fromRow, baseCel);
      final toCel = _celOf(toRow, baseCel);
      if (fromCel == null || toCel == null) {
        return null;
      }
      moves.add((
        fromRow: fromRow.id,
        fromCel: fromCel,
        toRow: toRow.id,
        toCel: toCel,
      ));
    }
  }
  return moves;
}

/// The PICTURES a drag trades with the blocks it lands on: [cels] are the
/// blocks it carries off row [from], in their order, and [hand] the hand
/// that carries them — on the `held`th of them, standing at frame `at` of
/// [onto] ([blockHeldAt], moved as far as the drag has gone). That one goes
/// to the block of [onto] the hand stands on, the ones before it to the
/// blocks before and the ones after to the blocks after, block for block —
/// and the blocks they land on hand theirs back to the blocks they left, in
/// order, as a move's landed-on blocks go ([landedOnGoBackTo]). One that
/// would land past either end of the row's blocks stays where it is.
/// With them, the frames the blocks landed on reach on [onto], first start
/// to last end: where a selection that follows the pictures stands. Null
/// where the hand stands on no block, or none of [cels] lands on one.
///
/// 🗣️F-628 (유저 2026-12-01, 관제의 되읽기에 「이해한대로 맞아」): on its
/// own row, blocks 1 · 2 carried one block on leave the pictures [3 · 1 · 2]
/// — as a plain row's move leaves its blocks: the block passed goes round
/// to the place they left. ↩️Each carried block traded with the block it
/// landed on, so the one carried onto the other gave twice — the drag held
/// as no trade, and nothing moved.
///
/// 🗣️H111 (유저 2026-11-30): 「프레임블록 이동 규칙? 서로 블록 교체되는거,
/// 지금 코마수로 따져서 그만큼 이동하면 블록교체엿던거같은데, 쓸데없이
/// 복잡하고 싱크어태치행의 블록 그림교체에서 이상하게 작동하니 심플하게 커서가
/// 다른블록에 닿으면 으로 한다던가?」 — and H111-Q1 the same day: 「일반 행은
/// 지금 그대로 — 블록은 손이 간 만큼 간다」, so it is the trade of pictures
/// alone that asks the block under the hand. ↩️The FIRST block carried went
/// to the block standing where its start had come to, as a paste lands from
/// a cursor (`picturesHungInBlocks`): a block grabbed by its tail traded
/// only once the hand had gone the block's whole length past the one it
/// already stood on, and with no block there the next one along took it.
///
/// 🗣️F-546 (유저 2026-11-03): 「일반행 복사해서 다른 어태치싱크행에
/// 붙여넣을수있듯이. 그게 그림교체로 작동하듯이, 일반행을 어태치싱크행으로
/// 블록을 드래그하는것도 가능하게. 지금은 어태치행으로 드래그하면 기준행의
/// 블록을 바꿔치도록 작동되고있음. 어태치행이랑 그림 바꿔치는느낌? 결과적으로
/// 그렇게되면됨」.
///
/// [onto] is the row as a cut shows it (`attachedRowAsShown`). ⚠️Mine: a cel
/// two of [cels] show trades once, with the first block it lands on — a cel
/// that gave twice would take one picture back and lose the other.
({List<CelPictureMove> moves, int start, int endExclusive})?
picturesTradedInBlocks({
  required LayerId from,
  required List<FrameId> cels,
  required Layer onto,
  required ({int held, int at}) hand,
}) {
  final (:held, :at) = hand;
  // A cursor on a hold's ghost stands on the drawing it shows, as a copy
  // there does (F-140); no ghost is a block of the row's.
  final stoodOn = coveringDrawingBlockAt(onto.timeline, at)?.entry.frameId;
  final takers = [
    for (final MapEntry(key: start, value: block)
        in ghostFreeTimeline(onto).entries)
      if (block.frameId case final cel?)
        (start: start, endExclusive: start + block.length!, cel: cel),
  ];
  // The block showing the drawing stood on: the last at or before the
  // hand — itself, or the block a tail's ghost under the hand is cast by —
  // else the first after it, which a lead-in's ghost is cast by.
  var target = takers.lastIndexWhere(
    (taker) => taker.cel == stoodOn && taker.start <= at,
  );
  if (target < 0) {
    target = takers.indexWhere((taker) => taker.cel == stoodOn);
  }
  if (target < 0) {
    return null;
  }
  final landed = [
    for (final (index, cel) in cels.indexed)
      if (target - held + index case final landing
          when landing >= 0 && landing < takers.length)
        (taker: takers[landing], cel: cel),
  ];
  if (landed.isEmpty) {
    return null;
  }
  // Of two carried blocks landing on one cel, the later one is what the
  // cel ends on, as a paste hangs them (picturesHungInBlocks).
  final hung = <FrameId, FrameId>{
    for (final (:taker, :cel) in landed) taker.cel: cel,
  };
  return (
    moves: _picturesTradedByHanging(hung, from: from, onto: onto.id),
    start: landed.first.taker.start,
    endExclusive: landed.last.taker.endExclusive,
  );
}

/// The moves [hung] — each block of [onto] a carried block lands on, to the
/// cel of row [from] it takes the picture of — make: each carried picture
/// to the block it lands on, and the blocks landed on handing theirs back
/// to the blocks the run left ([landedOnGoBackTo]).
List<CelPictureMove> _picturesTradedByHanging(
  Map<FrameId, FrameId> hung, {
  required LayerId from,
  required LayerId onto,
}) {
  // A block landed on itself — on its own row, the hand on its own block —
  // keeps its picture: no move. ↩️It traded with itself twice, a cel giving
  // twice, which only the drag's refusal of that kept from showing.
  final given = <FrameId>{};
  final arrivals = [
    for (final MapEntry(key: taker, value: cel) in hung.entries)
      if ((from, cel) != (onto, taker) && given.add(cel))
        (cel: cel, taker: taker),
  ];
  final back = landedOnGoBackTo(
    sources: [for (final (:cel, taker: _) in arrivals) (from, cel)],
    targets: [for (final (:taker, cel: _) in arrivals) (onto, taker)],
  );
  return [
    for (final (:cel, :taker) in arrivals) ...[
      (fromRow: from, fromCel: cel, toRow: onto, toCel: taker),
      if (back[(onto, taker)] case (final row, final home)?)
        (fromRow: onto, fromCel: taker, toRow: row, toCel: home),
    ],
  ];
}

/// Which of [blocks] — a row's blocks of a span, in their order, one at
/// least — a hand that went down on frame [grab] holds, and the frame it
/// holds it at: the block the grab stands on, at the grab. With no grab
/// named, by a caller that has no pointer, the first block at its start.
/// What [picturesTradedInBlocks] counts the hand from (H111).
///
/// ⚠️Mine: a grab on a cell none of them covers — an empty cell of the
/// span, or another row's block beside this row's gap — holds the nearest
/// of them by its nearest cell, the earlier of two as near.
({int held, int at}) blockHeldAt(List<TimelineDrawingBlock> blocks, int? grab) {
  final frame = grab ?? blocks.first.startIndex;
  var hand = (held: 0, at: blocks.first.startIndex);
  int? nearest;
  for (final (index, block) in blocks.indexed) {
    final cell = frame.clamp(block.startIndex, block.endIndexExclusive - 1);
    final away = (cell - frame).abs();
    if (nearest == null || away < nearest) {
      nearest = away;
      hand = (held: index, at: cell);
    }
  }
  return hand;
}

/// [row]'s cel for the base's [baseCel]: its link on a synced row, the cel
/// itself on the base.
FrameId? _celOf(Layer row, FrameId baseCel) =>
    isSyncedAttachedLayer(row) ? row.baseFrameLinks[baseCel] : baseCel;
