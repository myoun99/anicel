import 'package:flutter/material.dart';

import '../../core/bounded_memo.dart';
import '../../core/signed_memo.dart';
import '../text/word_condensation.dart';
import '../theme/app_theme.dart';
import '../theme/conte_ink.dart';
import '../theme/text_on_ground.dart';
import 'axis_turn.dart';
import 'timeline_cell_exposure_state.dart';

/// Drawing exposure blocks read like paper timesheet cells: near-white on
/// the dark grid so held runs are unmistakable at a glance.
///
/// The DEFAULT paper — since ⑲/⑳ a block takes its layer's colour label
/// instead, and [LayerMark.none] resolves to exactly this, so a row with no
/// label is painted by the same number it always was.
///
/// 🚨★★★F-64 (유저 2026-09-01): 「레이어 색라벨의 **라벨없음색, LO랑 똑같이
/// 완전흰색으로 둠.** 다 감안하고 말하는거니 **반박/대가 안받음**」.
///
/// ⇒ Literally LO's number (`_processColors[LayerProcess.layout]`,
/// 0xFFFFFDF7), not a white of my own choosing: 「똑같이」 is the instruction,
/// and picking 0xFFFFFFFF instead would be me deciding that LO is not quite
/// what the user meant by 완전흰색.
///
/// ⚠️It was 0xFFE9E7E2, a warm light grey — so unlabelled blocks now read as
/// paper rather than as a shade, which is the point.
/// ⛔The two values are written twice on purpose and that is NOT a copy to
/// unify: this file owns CHROME and `layer_mark_palette.dart` owns LABELS,
/// and the palette's own doc says the paper is 「Passed in rather than named
/// here so the theme keeps owning it」. They agree today because the user
/// asked them to, not because one derives from the other.
const Color timelineDrawingHeldColor = Color(0xFFFFFDF7);
const Color timelineDrawingStartColor = timelineDrawingHeldColor;
Color get timelineDrawingStartBorderColor => AppColors.hairlineStrong;

/// LIVE accent read (UI-R22 #5): the selection ink follows accent 1.
Color get timelineSelectedFrameBorderColor => AppColors.accent;

/// R27 #14: the ONE range-selection band — cells and property lanes draw
/// exactly this, so a key span cannot read as a different kind of
/// selection than a cell span ("다른 프레임셀선택이랑 완전동일화").
/// Non-const because the accent is live (UI-R22 #5).
///
/// Over frame cells of [cellExtent] × [crossExtent] it wears the blocks' own
/// corner ([timelineBlockCornerRadiusAt]) — F-26 made the band take the
/// shape of what it selects, and F-79 is why that has to be the LAW rather
/// than the bare 6: zoomed out the blocks round less, and a band that kept
/// 6 was rounder than every block inside it.
BoxDecoration timelineRangeSelectionBandDecorationAt({
  required double cellExtent,
  required double crossExtent,
}) => _timelineSelectionBand(
  BorderRadius.all(
    timelineBlockCornerRadiusAt(
      cellExtent: cellExtent,
      crossExtent: crossExtent,
    ),
  ),
);

BoxDecoration _timelineSelectionBand(BorderRadius borderRadius) =>
    BoxDecoration(
      color: timelineSelectedFrameBorderColor.withValues(alpha: 0.18),
      border: Border.all(color: timelineSelectedFrameBorderColor, width: 2),
      borderRadius: borderRadius,
    );

/// THE standing wash — what the unit the playhead stands on wears, on the
/// row you stand on: its block, or its one cell when it has none.
///
/// 🗣️F-248 (유저 2026-09-30): 「선택되있는 블럭 다시 표시하게하고싶음. 우선
/// 외곽라인말고 블럭을 바탕색으로서 강조색 표시. 전처럼 연하게」, and of the
/// block you stand on or the blocks you select (10-01): 「재생헤드가 선 블록」.
/// F-212 took the outlines and this wash together; the wash alone comes back.
/// 「전처럼」 is the plate the cut you stood in wore on the conte — the
/// accent's container colour, the accent at 26%.
Color get timelineStandingWashColor =>
    timelineSelectedFrameBorderColor.withValues(alpha: 0.26);

/// The standing wash over frame cells of [cellExtent] × [crossExtent] — a
/// fill and no line, in the shape of what it stands on: over a [block], the
/// blocks' own corner, as the selection band wears it; over a cell, the
/// cell's square.
///
/// 🗣️F-268 (유저 2026-10-03): 「재생헤드에 서있는곳을 바탕색으로 칠하는거,
/// 블록에선 블록이 꼭짓점 둥그니까 괜찮은데 빈칸은 각진 사각형이기때문에
/// 그에맞춰 사각형으로 칠하도록. 지금 빈칸인데도 꼭짓점이 동그람」. ↩️It wore
/// the block's corner wherever it stood. F-26's law, said of the selection
/// band — 「ONE band, taking the shape of what it is selecting」 — is this
/// wash's too: an empty cell, a hold's line and a lane's cell draw no
/// rounded paper, so nothing round stands on them.
BoxDecoration timelineStandingWashDecorationAt({
  required double cellExtent,
  required double crossExtent,
  required bool block,
}) => BoxDecoration(
  color: timelineStandingWashColor,
  borderRadius: block
      ? BorderRadius.all(
          timelineBlockCornerRadiusAt(
            cellExtent: cellExtent,
            crossExtent: crossExtent,
          ),
        )
      : BorderRadius.zero,
);

/// THE HOVER'S LIFT — a faint wash of the ink over what it stands on (R27
/// #11: a lift, never a thicker border, so nothing reflows): what a hovered
/// cell with no block wears ([timelineHoverWashDecorationAt]). ↩️A hovered
/// cut block's plate wore it (`storyboardCutBlockBackgroundColor`) until
/// I-211-Q1 gave a hovered block the standing wash.
Color timelineHoverLift(ColorScheme colorScheme) =>
    colorScheme.onSurface.withValues(alpha: 0.10);

/// THE HOVER'S WASH over a unit of [cellExtent] × [crossExtent] — what the
/// unit a pointer hovers wears, in the frame area of every panel and on
/// every row:
///
///  * a [block] wears the standing wash, what the block you stand on wears
///    ([timelineStandingWashDecorationAt]) — 🗣️I-211-Q1 (유저 2026-12-10):
///    「블록이면 강조색이란건 칸이 아니라 지금 서있는 재생헤드의 블록처럼
///    동일한 색으로 블록을 칠하는것. 그리고 호버하면서 서있는곳이면 색은
///    딱히 안바뀜. 중첩안됨」;
///  * a cell with none wears the hover's lift ([timelineHoverLift]) in the
///    cell's square — 🗣️유저 2026-12-10: 「아까 호버는 프레임영역의 빈 칸
///    칠하는것도 물론 있어야해.」
BoxDecoration timelineHoverWashDecorationAt({
  required ColorScheme colorScheme,
  required double cellExtent,
  required double crossExtent,
  required bool block,
}) => block
    ? timelineStandingWashDecorationAt(
        cellExtent: cellExtent,
        crossExtent: crossExtent,
        block: true,
      )
    : BoxDecoration(color: timelineHoverLift(colorScheme));

/// The same band with SQUARE corners — the one the LAYER area wears.
///
/// 🚨F-26 (유저 2026-08-24): 「레이어영역의 선택범위 ui, 프레임은 블록
/// 실루엣이 모서리가 둥그니까 둥근ui로 괜찮은데, **레이어영역은 레이어 칸이
/// 모서리가 직각이니까 선택ui도 직각이도록**」.
///
/// ★Not two decorations with two opinions: ONE band, taking the shape of
/// what it is selecting. A frame block is round, so the band over a run of
/// them is; a rail row (and an x-sheet column) is square, so the band over
/// a run of those is. Everything else about it — the ink, the fill, the
/// stroke width — stays the single value above.
BoxDecoration get timelineRowSelectionBandDecoration =>
    _timelineSelectionBand(BorderRadius.zero);

/// Ink for glyphs (frame names, marks) sitting on the near-white drawing
/// blocks; the usual light on-surface text would vanish there.
const Color timelineDrawingInkColor = Color(0xFF26282B);

/// How heavy a line that JOINS is drawn along the frame axis — a hold's, the
/// one between a row's keys, an instruction's duration: one weight, because
/// they are one kind of line (I-73, 유저 2026-10-08: the line between keys
/// is the hold's own — 「블록의 홀드시 … 그대로써서」, 「그 선을 fx나 카메라나
/// 동일하게」 — and what names a camera's move rides the instruction's).
const double timelineJoiningLineWidth = 1.4;

/// How far a hold's line stands in from the cells' edges at its own two
/// ends — clear of the block it holds and of whatever stops it.
const double timelineHoldLineInset = 1.5;

/// 🚨THE TEXT-ON-GROUND LAW MOVED to `../theme/text_on_ground.dart` when the
/// settings slider became its second reader (유저 2026-09-08). The names
/// below are the timeline's spelling of it, kept so the thirty-one call
/// sites here do not all change in a round that is about a slider — new
/// readers import the theme file and use the unprefixed names.
const Color timelineTextOnLightGroundColor = textOnLightGroundColor;
const Color timelineTextOnDarkGroundColor = textOnDarkGroundColor;
const double timelineTextGroundLuminanceCrossover =
    textGroundLuminanceCrossover;

/// Whether [ground] takes the DARK ink under the law above.
bool timelineGroundIsLight(Color ground) => groundIsLight(ground);

/// The block/코마 writing's ink over [ground].
Color timelineTextOnColor(Color ground) => textOnColor(ground);

/// The ink for writing that sits INSIDE a frame block — the cel NAME in
/// the cell and the 코마 number at the block's end alike.
///
/// 🚨F-24 (유저 2026-08-26): 「하고싶은건 **프레임이름이랑 통일**하고싶은
/// 것임. 지금 프레임이름이 **항상 검정색**이니까 그거에 맞게」.
///
/// The two used to answer differently. The name has always been this flat
/// ink — the cells painter states why: *"These glyphs sit INSIDE the paper
/// blocks, where this ink already reads."* The number went through the
/// GROUND law instead, so on an unworked block (43%-alpha paper over the
/// dark lane) it flipped to white while the name beside it stayed black.
/// One block, two rules, two colours.
///
/// ⚠️The user knows the cost and took it: 「**검정숫자가 잘 안보이는 경우는
/// 그 통일한 상태에서 나중에 고려해서 바꿈**」 — the answer to a dark
/// unworked block is to change the BLOCK, not to give its two pieces of
/// writing different inks.
///
/// ⛔This is not the ground law's retirement. [timelineTextOnColor] still
/// governs writing whose ground genuinely varies — the storyboard's cut
/// blocks, the band text, the edge grips. What is settled here is only
/// that a frame block's own writing is one colour.
Color timelineInBlockInk({bool dimmed = false}) => dimmed
    ? timelineDrawingInkColor.withValues(alpha: 0.55)
    : timelineDrawingInkColor;

/// How a WORD inside a block is printed: its ink, its size, the bold rule,
/// and the box that makes centring read as centred.
///
/// 🚨ONE print for the frame block's name and the lane key's name (유저
/// 2026-09-12: 「내부에 있는 텍스트 디자인? 색도 똑같이 그대로 재사용」). What
/// each caller decides for itself is the ink, the size and whether the word
/// is bold; what neither may spell twice is the print.
///
/// 🚨F-48 ② (유저 2026-08-28): 「점·프레임 이름이 칸 중앙보다 미묘하게
/// 아래」. The cells painter's centring is exact — `rect.center -
/// glyph.size/2`, snapped to physical pixels — so the drift was not in the
/// geometry. It is in the BOX: with no height set, a glyph's box is the
/// font's ascent + descent, and a Japanese face carries a tall ascent for
/// full-width forms. Latin digits and letters ink only above the baseline,
/// so centring that lopsided box puts the ink LOW. The report arrived right
/// after the app took BIZ UDPGothic, which is the same event from the other
/// side.
///
/// `height: 1` with an EVEN leading distribution makes the box symmetric
/// about the glyph instead of about the font's metrics, so exact centring
/// lands where the eye reads centre.
///
/// ⚠️A test cannot see this: `flutter test` never loads the bundled font and
/// draws the test face, whose metrics are symmetric — the difference
/// measures 0 there. What a test CAN pin is that the box is the size asked
/// for.
///
/// 🚨ONE STYLE OBJECT A LOOK, for as long as [base] lives
/// ([BoundedMemoOn], F-658 2026-12-09): a row's words are set in it at
/// every word of every paint, and the glyph cache finds a word by its
/// style's object (`laid_out_glyph.dart`'s `_styleKeys`). ↩️Two copies a
/// word, each hashed whole by the cache at every lookup.
TextStyle timelineBlockWordStyle(
  TextStyle base, {
  required Color ink,
  required double fontSize,
  required bool bold,
}) => _blockWordLooks.resolve(
  base,
  (ink, fontSize, bold),
  () => timelineWordInkCentred(
    base.copyWith(
      color: ink,
      fontSize: fontSize,
      fontWeight: bold ? FontWeight.bold : base.fontWeight,
    ),
  ),
);

final BoundedMemoOn<(Color, double, bool), TextStyle> _blockWordLooks =
    BoundedMemoOn("a base's block word looks", _blockWordLooksABaseKeeps);

/// The looks [timelineBlockWordStyle] keeps of one base before it starts
/// over — a few inks at a few sizes, bold or not.
const int _blockWordLooksABaseKeeps = 64;

/// [style] set so a word's box stands symmetric about its ink — `height: 1`,
/// the leading spread evenly ([timelineBlockWordStyle]'s why) — what a word
/// centred by its box, or closed round by a ring (`head_ring.dart`), is set
/// in. One object a style for as long as [style] lives, as the block word's
/// type is.
TextStyle timelineWordInkCentred(TextStyle style) => _inkCentred.resolve(
  style,
  null,
  () => style.copyWith(
    height: 1,
    leadingDistribution: TextLeadingDistribution.even,
  ),
);

final SignedMemo<Null, TextStyle> _inkCentred = SignedMemo(
  'a style centred on its ink',
);

/// The type a block's NAME is set in under [base]: the ambient type, at
/// every zoom — a frame block's name (and the in-between mark sized off
/// it), an instruction's A/B, a named key's.
///
/// 🗣️F-367 (유저 2026-10-16): 「이름도 지금 키 모양안에 맞춰넣으려는게
/// 보이는데 그렇게 안해도됨 … 프레임블록의 이름이랑 법 통일」. ↩️The key's
/// was a fixed 8px, a size that sat inside the mark, while the others each
/// wrote this expression out.
double timelineBlockNameFontSize(TextStyle base) => base.fontSize ?? 12;

/// Which way a word in a block grows once it outgrows its cell.
enum TimelineBlockWordGrowth {
  /// On into the block past the cell — a block's NAME, from its first cell.
  towardBlockEnd,

  /// Back into the block before the cell — a block's LENGTH, from its last.
  towardBlockStart,
}

/// Where a WORD in a block starts along the frame axis: centred on its cell
/// while it fits, and past that it grows INTO its block from the cell's edge
/// — a name from the start of its cell, a length from the end of its cell.
///
/// 🚨F-96 (유저 2026-09-12): 「프레임 블록의 텍스트, 프레임 이름은 해당 칸에
/// 존재하는데 왼쪽정렬? 그니까 텍스트 길어지면 해당 칸에서 좌우로 늘어나는데,
/// 그게아니라 해당 칸에서 오른쪽으로 늘어나도록. 그리고 코마 텍스트는 오른쪽에
/// 있는거니까 오른쪽정렬. 해당 칸에서 왼쪽으로 늘어나도록. 결과적으로 텍스트가
/// 길어져도 해당 블록에서 보이게 하고싶음이 목적」. ↩️Every block word was
/// centred on its cell whatever its length, so a long one spilled out of both
/// sides — a name back over the cells before its block.
///
/// A word that fits keeps the centred look every block had, and the edge
/// takes over exactly where the word reaches it, so a name one letter longer
/// does not jump.
double timelineBlockWordStart({
  required double cellStart,
  required double cellExtent,
  required double wordExtent,
  required TimelineBlockWordGrowth growth,
}) {
  final centred = cellStart + (cellExtent - wordExtent) / 2;
  switch (growth) {
    case TimelineBlockWordGrowth.towardBlockEnd:
      return centred > cellStart ? centred : cellStart;
    case TimelineBlockWordGrowth.towardBlockStart:
      final endAligned = cellStart + cellExtent - wordExtent;
      return centred < endAligned ? centred : endAligned;
  }
}

/// Where a WORD in a block lands and how far it is narrowed — ONE answer
/// for every word a block writes, painted or laid out as a widget.
///
/// 🚨유저 2026-09-24 (`block-word-size-at-zoom-Q1` 답 B): 「이름은
/// 블록안에서만 있도록 하게하고싶은건 변함없고, 잘 보이는게 중요해서 B」 —
/// the type keeps its size at every zoom, the word uses its whole block, and
/// only past the block does it narrow — and 「법같은거 최대한 통일하면서.
/// 컷블록의 텍스트든 se텍스트든 뭐든」. ⚠️The cost they took with it: blocks
/// of different lengths print one name at different widths (「통일감을
/// 헤치고있어서 그부분만 신경쓰이는데 … 나중에 거슬린다 싶으면 A」 — A
/// narrows by the zoom instead).
///
/// Each axis is narrowed on its own only as far as the slot's room demands
/// ([wordFit]); the narrowed word is then laid by F-96 along the frame axis
/// ([timelineBlockWordStart]) — centred on its cell while it fits the cell,
/// growing into its block from the cell's edge past that.
({Offset origin, WordFit fit}) timelineBlockWordLayout(
  Size word,
  TimelineBlockWordSlot slot,
) {
  final axis = slot.axis;
  final room = slot.room;
  final fit = wordFit(word, room.size);
  final fitted = Size(word.width * fit.x, word.height * fit.y);
  final along = timelineBlockWordStart(
    cellStart: slot.cellStart,
    cellExtent: slot.cellExtent,
    wordExtent: extentAlong(axis, fitted),
    growth: slot.growth,
  );
  final acrossRoom = extentAcross(axis, room.size);
  final acrossStart = startAcross(axis, room);
  final across =
      acrossStart +
      (acrossRoom - extentAcross(axis, fitted)) *
          (slot.acrossAlignment + 1) /
          2;
  return (
    origin: offsetAlong(axis, along: along, across: across),
    fit: fit,
  );
}

/// Where a block word may go ([timelineBlockWordLayout]).
///
/// `room` is what the word may cover: along the frame axis, the stretch of
/// its BLOCK it can grow into — from its cell to the block's end for a word
/// that grows toward the end, from the block's start to its cell's end for
/// one that grows back — and across it, the block's paper. `cellStart` and
/// `cellExtent` are the word's own cell along the frame axis;
/// `acrossAlignment` is where it sits across its room (-1 the near edge, 0
/// the middle, 1 the far edge).
typedef TimelineBlockWordSlot = ({
  Axis axis,
  Rect room,
  double cellStart,
  double cellExtent,
  TimelineBlockWordGrowth growth,
  double acrossAlignment,
});

/// The paper of a block whose cel's picture data could not be read — the red
/// the ruler's bar paints that cel's frames with (유저 2026-10-16,
/// frame-picture-indicator-Q1 b: 「a + 그 셀이 있는 타임라인 칸에도 빨간
/// 표시」).
///
/// ⚠️Whole, not derived from the row's paper: it is no state of the drawing
/// but a fault, and the colour labels are pastels it must not be taken for.
/// Its block is never an empty one (`TimelineBlockFaces`).
Color get timelineUnreadableCelPaperColor => AppColors.danger;

/// The PLAIN (non-block) frame grid's border alpha (UI-R14 #4): ONE
/// faint value for every surface — the painterized drawing rows, the
/// sparse widget rows (SE/camera/instruction), the frame ruler cells and
/// the storyboard's frame lines — so the 6f/24f beat lines alone carry
/// the rhythm.
const double timelineBaseGridAlpha = 0.20;

/// The 6f beat line's alpha over the SECOND line's ink (F-41).
///
/// 🚨The three strengths must READ as base < 6f < second, and before this
/// they did not: the 6f line took `colorScheme.outline` — a dark chrome
/// grey — and the grid law multiplies its ink onto the block's pale paper,
/// so it came out DARKER than the second line it is supposed to sit under.
/// Measured on the block paper (L=0.906): base 0.176, **6f 0.649**,
/// second 0.451. A block was cut every six cells by the darkest line on
/// screen, which is 유저 2026-08-28's 「블록이 한 블록이아니라 나뉜것처럼
/// 보이는 착시」.
///
/// ⛔The order now comes from ONE ink and two alphas rather than from two
/// colours that happened to differ — a value the next person can move
/// without re-deriving which chrome grey multiplies darker.
/// 🚨★★★F-41 AGAIN (유저 2026-09-01): 「이번엔 **너무 인식이 안된다.** 6f선을
/// 지금의 1초선이랑 **동일하게** 하고, 지금의 1초선은 지금보다 **1.75배**
/// 정도 강하게」.
///
/// ⚠️The previous round chased the OPPOSITE complaint — the 6f line was
/// darker than the second and cut every block into sixes — and the fix went
/// one step too far the other way. Both readings are the user's, and the
/// second one is the current one: 6f takes the number the second line has
/// been wearing.
const double timelineSixGridAlpha = 0.85;

/// The SECOND line's alpha (F-41, second half).
///
/// 🚨유저 2026-08-28: 「전체적으로 좀 더 한단계 밝은색쪽으로 변경. **포인트는
/// 그리드선이 진해서 블록이 한 블록이아니라 나뉜것처럼 보이는 착시현상이
/// 문제**」. The first half fixed the ORDER (the 6f line was coming out
/// darker than the second); this is the "한 단계" itself, applied to all
/// three at once so the order survives it.
///
/// Measured darkening on the block's paper (L=0.906), before → after:
/// base 0.176 → 0.141, 6f 0.270 → 0.225, second 0.451 → 0.383. Still
/// base < 6f < second, and the second line keeps its 1.5 stroke, which is
/// what carries the beat once the ink is this light.
///
/// ⛔This is one number per strength, not a per-surface tweak: all five
/// surfaces mount the same painter, so a value moved here moves the
/// timeline, the X-sheet, the storyboard, the folded row and the lane
/// rows together. Anything that made only one of them lighter would be
/// the copy F-18 just finished removing.
/// 🚨★★★F-41 AGAIN, and this half could NOT be done as asked (유저
/// 2026-09-01: 「지금의 1초선은 지금보다 1.75배 정도 강하게」).
///
/// ⛔0.85 × 1.75 = 1.4875, and alpha stops at 1.0. So this goes to the
/// ceiling of the ink it already uses, which is 1.18× — not 1.75×.
///
/// 🧪Measured darkening on the block's paper (L=0.906), so the gap is a
/// number and not an impression: base 0.141 · 6f 0.383 (was 0.225) ·
/// second 0.451 (was 0.383). The order base < 6f < second survives, and 6f
/// now lands exactly where the second line was — which is the half the user
/// specified exactly.
///
/// ⛔The rest needs a DECISION, not a guess: a darker ink (the old
/// `colorScheme.outline` measured 0.649 ≈ 1.7× and is the only thing that
/// reaches 1.75×, but it reintroduces the two-colour order this file just
/// removed) or a wider stroke. Raised on the board as `F-41-Q1` rather than
/// picked here.
const double timelineSecondGridAlpha = 1.0;

/// The glyph size that FITS a cell of [frameCellExtent] (R26 #38/#4).
///
/// Text used to blank out below ~14px cells; the user's rule is "엄청
/// 작아지는 한이 있어도 절대 안 사라지도록" — so the type shrinks with the
/// cell instead, down to a hard floor that still reads as a mark.
///
/// ⛔NOT FOR A BLOCK'S WORDS any more (유저 2026-09-24, `block-word-size-at-
/// zoom-Q1` 답 B): a word keeps its type and narrows into its block instead
/// ([timelineBlockWordLayout]), which says it just as surely. What still
/// shrinks here is the rulers' numbers, which are no block's writing.
/// ↩️A key MARK did too, as a square that cannot narrow on one axis
/// (D39-2), until F-367 (유저 2026-10-16: 「칸 그냥 차지는 마름모라던가」):
/// a mark fills its cell, so the cell is its size.
///
/// [crossExtent] is the cell's OTHER dimension (#15's vertical half of
/// the same rule): the fit takes whichever axis is tighter, so squeezing
/// a row's height shrinks its text exactly like squeezing its cells'
/// width does. Callers pass their own axes — on the X-sheet the main
/// extent is already the height and the cross extent the width, and the
/// min makes that swap irrelevant.
double timelineFittedGlyphFontSize(
  double baseFontSize,
  double frameCellExtent, {
  double? crossExtent,
}) {
  const floor = 4.0;
  double fit(double extent) => extent >= 14
      ? baseFontSize
      : (extent * 0.78).clamp(floor, baseFontSize);
  final main = fit(frameCellExtent);
  final cross = crossExtent == null ? baseFontSize : fit(crossExtent);
  return main < cross ? main : cross;
}

// ⛔The outline width rule is GONE (2026-08-17, with the outline itself).
// #15 dressed the block text in a white stroke, #1104 took the text's off,
// and the grip bars were its last wearer — until the user called the white
// silhouette out on device ("애초에 통일하기로 했잖아"): every mark on a
// block now reads through [timelineTextOnColor], and nothing wears an
// outline that could need a width.

/// The plain grid's border ink — FLAT faint (UI-R18 #8: the zoom fade is
/// gone; density is handled by `timelineGridLineEveryFrames`, the grid-line
/// law's cadence).
Color timelineBaseGridInk(
  ColorScheme colorScheme, {
  required double frameCellExtent,
}) => colorScheme.outlineVariant.withValues(alpha: timelineBaseGridAlpha);

/// Whether [exposureState] renders on the light drawing-block background
/// (and therefore needs [timelineDrawingInkColor] text).
bool timelineCellUsesDrawingInk(TimelineCellExposureState exposureState) {
  return exposureState.isCovered;
}

/// The active-row WASH — painted once per row, under it (UI-R21 #2; the
/// grid sheet paints it since I-44), never per cell: cell rasters are
/// active-independent, so switching the active layer re-rasters nothing.
Color timelineActiveRowWashColor(ColorScheme colorScheme) =>
    colorScheme.secondaryContainer.withValues(alpha: 0.35);

/// A cut block's PLATE (the storyboard's V row) — what shows where neither a
/// band nor a picture does: the strip around its pictures, and the conte
/// blocks' bands of a cut with no storyboard layer.
///
/// These live beside the cell colours rather than in a block widget of
/// their own: the row paints its blocks now, and a painter reaching into a
/// widget's private styling would have been a copy of it.
///
/// 🗣️유저 2026-09-26: 「바탕색을 콘티프리뷰패널의 픽쳐의 실루엣이랑 똑같이
/// 검정색으로 한다던가?」 — the plate is the conte sheet's ink
/// ([conteSheetInk]), and its bands wear the labels
/// ([storyboardCutBandColor]). ↩️It was the rows body's lifted shade
/// ([AppColors.washUp]), close enough to the body that it needed a white
/// outline to read — and the outline went (「심플이즈베스트」).
///
/// 🗣️F-212 (유저 2026-09-28): 「현재 블록을 알리는 바탕색 오버레이도 일단
/// 삭제. 재생 헤드 오버레이로 충분」 — the cut you stand in wears the plate
/// every cut wears. ↩️Its plate was the accent's container colour. F-248
/// gives the cut you stand on its wash back on its BANDS, not here
/// ([storyboardCutBandColor]).
///
/// 🗣️I-211-Q1 (유저 2026-12-10): 「지금의 컷블록 호버시 회색 없애고,
/// 썸네일이던 뭐던 호버시 블록 강조색 동일하게 칠해서 통일. 컷블록이라고
/// 다른규칙두지않음」 — a hovered block wears what the block you stand on
/// wears, and its plate stays this. ↩️A hovered plate lifted to grey (R27
/// #11's lift, [timelineHoverLift] over it), a cut's and — 🗣️F-667 (유저
/// 2026-12-08): 「레이어 펼친 블록의 썸네일모드 대체 왜 멋대로 만든건지?
/// 컷블록이랑 법 최대한 통일할거 통일하라하지않았나? … 호버하면 배경인
/// 검정색부분 회색인가 된다던가 없는거보니 사본 멋대로 만들어낸거 같은데」 —
/// a big row's too.
Color get storyboardCutBlockBackgroundColor => conteSheetInk;

/// A cut block's BAND in its label's colour [label] — under the colour-only
/// range tint when the block is range-selected: a cut selection colours
/// what is not the picture (design), and the bands are that.
///
/// 🗣️F-248 (유저 2026-10-01 「썸네일 제외한 띠 부분. 컷이나 콘티블록 띠만
/// 칠해지고싶은데」): the cut you stand on ([standing]) wears the standing
/// wash on the same four bands — never on its pictures or its plate.
Color storyboardCutBandColor(
  Color label, {
  required bool rangeSelected,
  required bool standing,
}) {
  final ground = standing
      ? Color.alphaBlend(timelineStandingWashColor, label)
      : label;
  return rangeSelected
      // 0.12 = the timeline's selected-CELL tint: the shared range-selection
      // band ([timelineRangeSelectionBandDecorationAt], 0.18) rides above
      // this, and the pair must sum to the timeline's look, not overshoot it.
      ? Color.alphaBlend(
          timelineSelectedFrameBorderColor.withValues(alpha: 0.12),
          ground,
        )
      : ground;
}

/// The effective ground of the strip's PANEL PICTURES (B1 2026-08-17) —
/// what writing laid over the pictures reads against.
///
/// The pictures are composite renders on the canvas's white paper, so
/// writing that resolved against the plate went light and vanished over
/// them (the device report, made of the edge grips then). The picture's
/// true average would cost a pixel readback per rendered thumbnail; the
/// paper dominates every real board, so the ground is the paper — a
/// CONSTANT, chosen once, on the light side of the crossover, and the
/// ground law turns it into the dark ink. ↩️The grips no longer ask: they
/// stand in the plate's corners since 2026-09-25.
const Color storyboardPanelPictureGroundColor = Color(0xFFFFFFFF);

// 🪦`storyboardCutBlockEdgeColor` stood here — the cut block's border ink,
// light on a dark lane (R26 #8: 「the old single grey vanished against the
// near-black track background」), worn by the plate's outline, each panel's
// silhouette (#15) and the create box. 유저 2026-09-26 took all three off:
// 「패딩/실루엣선 이런거 싹 없도록 심플하게만」 — and with the edges' white
// on the white outline, 「엣지 … 아직도 안보이거든? 애초 블럭이 실루엣이
// 흰색이라」. The block now reads by its bands' labels, and a panel by where
// its picture starts.

/// The paper a cell lays down in [exposureState] — [paper] on a covered cell,
/// nothing on an empty one.
///
/// 🪦A per-cell BORDER and a SELECTED variant stood beside this. D32/D38
/// (2026-08-18) took the border off the painted rows — a full rect per cell
/// double-stroked every seam — and the selection is the cursor layer's band;
/// the widget cell (`TimelineFrameCell`) was their last reader, and it went
/// when the instance-edit preview started asking the row painter
/// (2026-09-24).
Color timelineCellPaper(
  TimelineCellExposureState exposureState, {
  Color paper = timelineDrawingHeldColor,
}) => switch (exposureState) {
  // UI-R21 #2: empty cells paint NOTHING — the ground under them is the
  // grid sheet's (I-44: the host colour, the active-row wash), so the cell
  // substrate carries no per-row state at all.
  TimelineCellExposureState.uncovered => Colors.transparent,
  // ⑲ (user, 2026-08-12): 「블록 모드의 프레임블록은 레이어 색라벨 색을
  // 그대로 따라간다 (…) 그냥 블록의 고정 하얀색을 레이어 색라벨
  // 따라가도록」. START and HELD were two names for one number and stay
  // that way — a run is one sheet of paper, and only its seams differ.
  TimelineCellExposureState.drawingStart ||
  TimelineCellExposureState.held ||
  TimelineCellExposureState.markOneHeld ||
  TimelineCellExposureState.markTwoHeld => paper,
};

/// 🪦**`timelineRowLabelSplash` · `timelineRowLabelHighlight` stood here.**
///
/// F-132 (유저 2026-09-14: 「x시트 레이어라벨만 … 흰색으로 채워지는 애니메이션
/// 없는데, 이거 맘에듬 … 법 하나로 통일시키고」) turned the rail labels' ink off
/// with a pair of constants that three widgets spelled by hand. 유저 widened it
/// on 2026-09-16 (F-138): 「이 앱은 기본적으로 이런거 off임. 없는채로 통일」 —
/// so the APP THEME answers now (`buildAppTheme`), and a control that wants no
/// ink has nothing to remember.

/// The ONE corner radius every frame block wears — the timeline's rounded
/// block language (D30 put the storyboard panels on it too, so the strip
/// reads as frame blocks in thumbnail mode).
///
/// 🚨PRIVATE ON PURPOSE (유저 2026-09-23: 「모서리랑 블록이랑 모서리가
/// 통일안되서 그런거같은데 확실하게 통일해줘」). Every reader that took this
/// bare value drew a corner the blocks stop wearing below a 12px cell — the
/// SE paper, the storyboard panels, the standing ring, the selection band, the
/// pattern span, the classic cells pass — and each had been fixed one at a
/// time. Only [timelineBlockCornerRadiusAt] reads it now, so there is no way
/// left to draw a block corner that skips the law.
const Radius _timelineBlockCornerRadius = Radius.circular(6);

/// The corner a block actually wears over cells of [cellExtent] ×
/// [crossExtent]: the block corner (6), no larger than half the cell — the
/// clamp the block tiles' rounded rects already apply to every cell they
/// round (`_blendRRect`).
///
/// 🚨F-79 (유저 2026-09-11): 「현재 프레임 블록을 표시하는 블록의 외곽 라인.
/// 타임라인 줌이 100%일땐 외곽 강조실루엣이랑 블록의 실루엣이랑 동일한데 줌이
/// 33%등 작아질수록 점점 어긋남. 강조 실루엣이 더 모서리가 동그람」. The ring
/// around the current block wraps the whole run, so its rounded rect never met
/// that clamp: at 33% the blocks' corners were 4px and the ring kept 6. (The
/// ring itself went with F-212; every other block corner still reads this.)
Radius timelineBlockCornerRadiusAt({
  required double cellExtent,
  required double crossExtent,
}) {
  final limit = (cellExtent < crossExtent ? cellExtent : crossExtent) / 2;
  final radius = _timelineBlockCornerRadius.x;
  return Radius.circular(radius < limit ? radius : limit);
}
