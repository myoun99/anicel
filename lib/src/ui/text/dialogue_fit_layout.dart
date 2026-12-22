import 'dart:math' as math;

import '../../models/se_dialogue_spacing.dart';

/// Where ONE glyph of an SE block's dialogue stands along the block: a
/// block word ([timelineBlockWordLayout]) with the glyph for its word —
/// [cellStart] and [cellExtent] the frame it stands on, or a frame's length
/// of its share, [roomExtent] how far from [cellStart] it may run before it
/// narrows.
typedef DialogueGlyphSlot = ({
  double cellStart,
  double cellExtent,
  double roomExtent,
});

/// Pure layout math for an SE block's dialogue. Shared by the timeline row
/// overlay, the X-sheet, the conte panel's SE track and the timesheet
/// painter, so screen and print lay a glyph on the same frame — and a part
/// of the block seen through a window shows what the whole lays there
/// ([dialogueGlyphsShownIn]).
///
/// 🗣️F-496 ③ (유저 2026-10-28): 「지금까지는 중앙정렬 기준으로 텍스트
/// 배치했는데, 왼쪽정렬로 둬서 1코마부터 첫번째 글자가 시작되도록. 대사
/// 오프셋은 이 시작되는 위치를 변경함 … 글자별 코마는 … 3코마로 설정하면
/// 글자 하나당 3코마의 공간을 차지하는느낌. 그 공간 안에서만 존재하면
/// 되니까 줌 줄일때 너무 한 칸에 넣으려 안해도됨. 프레임블록의 글자 그대로
/// 법 통일해서 적용」 — glyph `i` stands on the frame [spacing]'s offset plus
/// `i` times its koma, as a block's name stands on its first frame, and has
/// those koma to grow into. ↩️The glyphs spread evenly over the whole
/// block, each centred in an equal share of it — the paper sheet's
/// justified SE column.
///
/// [frames] is how many frames the block runs over [mainExtent]. An offset
/// past the block stands on its last frame — 「알아서 맡김」, then 🗣️F-496-Q2
/// (유저 2026-10-29): 「오프셋은 그대로, 남은 코마를 나눠 갖기」 over
/// shrinking the offset with the koma. Zero glyphs, or a block of no
/// frames, have no slots.
///
/// 🗣️F-729-Q1 (유저 2026-12-20, 「se는 추천대로」, after 「한 칸에 위치시키면서
/// 줄이는거 보기 이상하고 굳이 그럴 이유가 없어서 전처럼 부족하기 시작하면
/// 그냥 바로 비율대로 줄이도록 … 컷 넘어갈때 등 그런 경우만 한쪽 칸으로
/// 떨구는 방식」): the moment the glyphs' koma do not all fit the frames
/// after the offset, they share those evenly, every one the same width.
/// Where [edges] — the frames into the block a cut begins or ends on
/// ([CutEdges.within]), and on paper a half of the sheet, in order — cut it,
/// a glyph is of the side the middle of its share is on, and each side's
/// glyphs share that side's frames evenly: none lies across an edge.
/// ↩️Q3 · Q4 (12-18 「글자는 늘 한 코마 위에」) stood each on the first whole
/// koma of its share, so ten koma to seven glyphs gave them two, one, two,
/// one … to narrow into.
List<DialogueGlyphSlot> dialogueGlyphSlots({
  required int glyphCount,
  required int frames,
  required double mainExtent,
  required SeDialogueSpacing spacing,
  List<int> edges = const [],
}) {
  if (glyphCount <= 0 || frames <= 0) {
    return const [];
  }
  final frame = mainExtent / frames;
  final start = math.min(spacing.offset, frames - 1);
  final room = frames - start;
  final koma = spacing.komaPerGlyph;
  if (koma * glyphCount <= room) {
    return [
      for (var i = 0; i < glyphCount; i += 1)
        (
          cellStart: (start + koma * i) * frame,
          cellExtent: frame,
          roomExtent: koma * frame,
        ),
    ];
  }
  final slots = <DialogueGlyphSlot>[];
  var from = start;
  for (final to in [
    for (final edge in edges)
      if (edge > start && edge < frames) edge,
    frames,
  ]) {
    // The glyphs whose share's middle lies before [to] — in whole numbers,
    // so one on the edge itself is the next side's, whatever the share.
    final first = slots.length;
    var end = first;
    while (end < glyphCount &&
        (2 * end + 1) * room < 2 * glyphCount * (to - start)) {
      end += 1;
    }
    final share = (to - from) / (end - first);
    for (var i = first; i < end; i += 1) {
      slots.add((
        cellStart: (from + (i - first) * share) * frame,
        cellExtent: math.min(1.0, share) * frame,
        roomExtent: share * frame,
      ));
    }
    from = to;
  }
  return slots;
}

/// The glyphs of [slots] a WINDOW `[from, to)` along their block shows, as
/// the indices `[first, end)` of those whose cell's centre it holds — each
/// still where the WHOLE block lays it.
///
/// 🗣️F-358 (유저 2026-10-14): 「여러 컷에 걸친 se블록이 있을때, 글로벌에선
/// e라는 글자가 보이는 구간인데 로컬에선 T라는게 보인다던가 … 위치는
/// 같도록. 글로벌기준으로」. A cut, or a page half, is a window on the
/// block's one layout. ↩️Each laid its share out again over its own
/// stretch: the cut a sound spilled into spread the whole line over the
/// frames it had left.
///
/// A glyph shows whole, in the one window holding the frame it stands on —
/// no window prints half a glyph, and none prints one twice. A window that
/// opens and closes on edges the glyphs were shared at ([dialogueGlyphSlots])
/// holds that side's glyphs, all of them and no other.
({int first, int end}) dialogueGlyphsShownIn(
  List<DialogueGlyphSlot> slots, {
  double from = double.negativeInfinity,
  double to = double.infinity,
}) {
  int firstAtOrPast(double at) {
    var index = 0;
    while (index < slots.length &&
        slots[index].cellStart + slots[index].cellExtent / 2 < at) {
      index += 1;
    }
    return index;
  }

  return (first: firstAtOrPast(from), end: firstAtOrPast(to));
}

// 🪦`dialogueGlyphCondensation` — F-93's narrowing of a glyph into its cell —
// became every block word's rule and moved to `word_condensation.dart`
// (`wordCondensation`): the dialogue's glyphs narrow into their room there,
// as a name narrows into its block.
