import 'frame_id.dart';
import 'layer.dart';
import 'timeline_coverage.dart';
import 'timeline_repeat.dart' show ghostFreeTimeline;

/// Which of a row's cels takes which of [drawings], cel to drawing: the block
/// [shown] shows at [from] takes the first, the block after it the second,
/// until the drawings or the blocks — those starting before [until], with a
/// selection — run out. Of two blocks showing one cel, the later one's
/// drawing is what the cel ends on.
///
/// 🗣️F-545 (유저 2026-11-02): 「어태치 싱크 레이어의 프레임블록 복사한걸 다른
/// 어태치 싱크행에 붙여넣을수있게. 대신 블록을 붙여넣는다기보단 그 경우 그림을
/// 교체하는게 되도록. 물론 싱크행을 대상으로 한 링크붙여넣기는 불가」.
///
/// The row's blocks are its base's, so no block lands: every cel, name,
/// exposure and link stays, and only what is hung in the cels changes — the
/// law of the picture trade a rows' hop makes
/// (`picturesTradedInAttachGroup`, F-330 · I-98). A PICTURE row holding its
/// picture takes a paste by this too, its one block taking the clip's first
/// (F-593, 유저 2026-11-15: 「어태치 싱크레이어에 붙여넣기 작동시키듯이
/// 그림교체방식으로」 — `blocksLandAsPicturesOn`). A block DRAGGED onto
/// either trades with the block under the hand (`picturesTradedInBlocks`,
/// F-546 · F-593-Q1 · H111) — a paste has a cursor, a drag a hand on one
/// of its blocks.
///
/// [shown] is the row as a cut shows it (`attachedRowAsShown`). A cursor on a
/// hold's ghost stands on the drawing it shows, as a copy there does (F-140);
/// no ghost further on is a block.
Map<FrameId, FrameId> picturesHungInBlocks(
  Layer shown, {
  required List<FrameId> drawings,
  required int from,
  int? until,
}) {
  final cels = celsOfBlocksIn(shown, from: from, until: until);
  return {
    for (final (index, cel) in cels.take(drawings.length).indexed)
      cel: drawings[index],
  };
}

/// The cels of the blocks a span on [shown] means, in the blocks' order:
/// the block shown at [from], then every block starting after it and
/// before [until] — to the row's end, with no selection. What a paste
/// hangs pictures in ([picturesHungInBlocks]) and what a cut empties them
/// of, on a row whose blocks are not its own to lift.
///
/// 🗣️H101 (유저 2026-11-27): 「싱크레이어 블록도 잘라내기 가능하게. 블록
/// 그림교체랑 비슷한규칙 … 싱크 잘라내기는 그림교체 규칙대로 블록의 그림만
/// 없애고 잘라낸다거나」 — the blocks a cut takes the pictures out of are the
/// ones a paste over the same span would hang them in.
List<FrameId> celsOfBlocksIn(Layer shown, {required int from, int? until}) => [
  ?coveringDrawingBlockAt(shown.timeline, from)?.entry.frameId,
  for (final MapEntry(key: start, value: block)
      in ghostFreeTimeline(shown).entries)
    if (start > from && (until == null || start < until)) ?block.frameId,
];
