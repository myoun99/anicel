/// Shared dimensions for the layer timeline grid.
///
/// These values mirror the current [LayerTimelineGrid] layout so calculation-
/// only virtualization helpers can use the same geometry as the rendered UI.
///
/// The constants below are the HORIZONTAL timeline's geometry, named at the
/// top level so the TRANSPOSED surface can derive from them (R10 R6).
///
/// The x-sheet is the same grid turned on its side, and until R6 it said so
/// only in a comment: it carried its own 36/164/72/92, hand-tuned and free
/// to drift. Every one of those numbers is now one of these constants
/// rotated, so when the timeline's layer area is made compact the sheet
/// follows without anyone remembering to move it.
///
/// The mapping, in one place:
///
/// | x-sheet                  | is the timeline's        |
/// |--------------------------|--------------------------|
/// | column width             | row height               |
/// | frame row height         | frame cell width         |
/// | header block height      | rail width               |
/// | frame-number rail width  | ruler height             |
library;

import 'package:flutter/widgets.dart';

import '../text/text_measure.dart';
import '../widgets/app_scrollbar_lane.dart';
import 'layer_label_controls.dart'
    show
        LayerRailColumnWidths,
        layerBlendSlotWidth,
        layerLaneValueHandsWidth,
        layerLaneValueSlotWidth,
        layerMatteSlotWidth,
        layerOpacitySlotWidth,
        layerRailColumnWidthsAtOne,
        layerRailColumnWidthsIn,
        layerRowNameStyle;

/// Width of one frame cell on the frame axis.
/// 48 → 24 (R-toolbar slim round, CSP/TVPaint density).
const double timelineFrameCellWidth = 24;

/// Height of one layer row on the layer axis.
/// 52 → 28 (same round).
const double timelineLayerRowHeight = 28;

/// How many rows tall a BIG row stands (I-187): its controls keep the
/// first, and the rest is the room its picture is drawn in.
/// 🗣️I-187-Q5 (유저 2026-12-02): 「3배(84)」, asked against 2배(56).
const int timelineBigRowRows = 3;

/// A layer row's height where it is shown: [timelineLayerRowHeight] and
/// its name's growth under the OS text size ([timelineLayerRowGrowthIn]) —
/// 0 at 1×, so nothing drawn at 1× moves.
///
/// 🚨text-scale-rail-rows (유저 2026-09-24: 「행도 글자 크기를 따라
/// 자란다」, with its stated cost — fewer rows on screen, and every surface
/// that reads the row height follows it). The rail's row and the grid's
/// cell are ONE row, so they are one number, and it is asked here.
double timelineLayerRowHeightIn(BuildContext context) =>
    timelineLayerRowHeight + timelineLayerRowGrowthIn(context);

/// How much taller a row's NAME stands where [context] lays it out than at
/// 1× — what every row drawn around one line of it adds, whatever height
/// it was drawn at: the timeline's row above, and the storyboard's S,
/// transition and lane rows (text-scale-storyboard-rows).
///
/// Remembered against every input it reads — the text scaler, the name's
/// style and the direction — so the storyboard's rows, which each ask, lay
/// the line out once between them and not once per row. A change to any
/// input is a different key, so the answer cannot go stale.
double timelineLayerRowGrowthIn(BuildContext context) {
  final style = layerRowNameStyle(context);
  final key = (
    scaler: MediaQuery.textScalerOf(context),
    style: style,
    direction: Directionality.of(context),
  );
  final remembered = _rowGrowthMemo;
  if (remembered != null && remembered.key == key) {
    return remembered.growth;
  }
  final growth = TextMeasure(
    context,
    style,
  ).lineGrowthOf(TextMeasure.everyScript);
  _rowGrowthMemo = (key: key, growth: growth);
  return growth;
}

({Object key, double growth})? _rowGrowthMemo;

/// Width of the fixed layer rail.
/// 288 → 312 when the layer rows gained the fx switch (R3 ⑪); the row
/// controls need the width, cramming them under 288 overflowed.
/// 312 → 340 → 372: wider layer-name column (UI-R3 #8, UI-R4 #9; the
/// R4 hop also absorbs the legend's new kind cell).
/// 372 → 434 (R27 #6): the blend-mode dropdown moved from the toolbar
/// into the label's rightmost slot — the rail pays its width, as the
/// user directed ("레이어라벨 더 키워야겟지").
/// 434 → 443 (text-scale-rail-opac, 유저 2026-09-25): the opacity column
/// widened to hold the legend's OPAC at 1×, and the rail pays that too.
/// 443 → 519 (tool-settings-panel-tidy, 유저 2026-10-10): a lane's value
/// boxes took their ± and pencil, and the rail pays them
/// ([layerLaneValueHandsWidth], 76) — 「레일도 그만큼 넓어집니다」, asked and
/// answered 「문제없는데」 — so a lane's name keeps the room it had.
/// 519 → 563 (I-89 ③, 2026-10-11): the header graph's — a member lane's
/// colour chips and pin and a header's graph button. The rail paid the
/// lanes' 44 and the header's 22 came out of it, so no row's name got
/// narrower: the user's own rule for the hands, put to them again as I-89
/// Q1 (A, this; B, +22 and the lanes' names 22 narrower).
/// 563 → 519 (I-89 Q1, 유저 2026-10-12): a row's own buttons take their
/// room out of its name, at its end, and the rail pays none of it —
/// 「추가로 공간 만드는게아니라 이름공간을 줄여서 오른쪽정렬로 두는방식으로
/// … 레이어의 가로길이도 전처럼 줄이자 … 즉 레이어 이름행이 2개분
/// 줄어드는거지」. The graph's column went, and the legend's head over it.
/// 519 → 461 (F-409, 유저 2026-10-19): 「레이어 이름영역이 너무 김. 이정도로
/// 안길어도됨. 지금의 2/3여도 됨」 — a layer row's name 176 → 117. The
/// trailing run gave and took on the way (the speaker +4, the opacity −7
/// and the blend +4, the plates' gaps in both), and the name is the rest.
/// A lane's name gives up as much, and its member rows stood their
/// navigator right after the section band to take some back (「이거 다
/// 왼쪽정렬로 왼쪽에 붙어있도록. 공간만들고싶은거임」).
/// The number stays through F-577 (2026-11-10): the blend column took 4
/// for an S row's speaker and Total ([layerBlendSlotWidth]) and every
/// row's name gave them — a row's own buttons take their room out of its
/// name (I-89 Q1, above). ⚠️The user asked for the cell; that its 4 come
/// out of the name by that rule is this lane's reading, not their word.
/// And through F-606 (2026-11-16): the column took 20 more for the Total
/// half again as long, and every row's name gave them — 🗣️F-606-Q1 (유저
/// 2026-11-16): 「이름 칸에서 낸다」, asked against the rail growing by 20.
/// 461 → 441 (I-177, 유저 2026-11-17): the Total back to the opacity bar's
/// length and the column back to 66 — 「다만 레이어 이름 길이는 전에 애초에
/// 길었으니 지금 줄어든길이대로 좋음. 더 줄일 가능성조차있음」: the name keeps
/// what it gave, and the rail is the 20 narrower. ⚠️That the rail is what
/// narrows is this lane's reading of 「이름은 지금 길이대로」, not their word.
/// The number stays through I-187-Q2 (2026-12-02): the big-row button's 16
/// took the 8 gap after the label and 8 of every row's name (143 → 135) —
/// a row's own buttons take their room out of its name (I-89 Q1, above).
/// ⚠️That the name gives the 8 is this lane's reading, not their word.
/// 441 → 463 (fx-masks-and-mattes-Q4, 유저 2026-12-19): the track matte's
/// column — 「그림대로 만든다」, asked with 「행 머리 매트 칸 22px … 모든 행이
/// 자리를 가진다(타임라인 · X시트 열 · 콘티 패널 레일), 레일이 22px 넓어진다」:
/// no name gives anything up.
const double timelineLayerControlsWidth =
    365 + layerLaneValueHandsWidth + layerMatteSlotWidth;

/// [timelineLayerControlsWidth] with [columns] in place of the 1× ones —
/// the rail pays for its word-holding columns' growth
/// (text-scale-rail-columns), as it paid for the blend column (R27 #6).
/// ↩️The lane value column's growth went unpaid, out of its lane's name.
double timelineLayerControlsWidthFor(LayerRailColumnWidths columns) =>
    timelineLayerControlsWidth +
    (columns.opacity - layerOpacitySlotWidth) +
    (columns.blend - layerBlendSlotWidth) +
    (columns.laneValue - layerLaneValueSlotWidth);

/// The timeline rail's metrics where [context] shows it: its row as tall
/// and its word-holding columns as wide as their words need there, and the
/// rail paying for them (text-scale-rail-rows, text-scale-rail-columns) —
/// the timeline's grid, and the effects panel's rows (I-199).
TimelineGridMetrics timelineRailMetricsIn(BuildContext context) {
  final railColumns = layerRailColumnWidthsIn(context);
  return TimelineGridMetrics.defaults.copyWith(
    layerRowHeight: timelineLayerRowHeightIn(context),
    layerControlsWidth: timelineLayerControlsWidthFor(railColumns),
    railColumns: railColumns,
  );
}

/// How thick the frame RULER is across the layer axis — exactly one row
/// (`headerHeight = _metrics.layerRowHeight` in the grid), which is why the
/// ruler's ticks line up with the rows below it.
const double timelineFrameRulerExtent = timelineLayerRowHeight;

/// The section-bracket gutter leading the rail: retired in UI-R5, section
/// labels live INSIDE their first row now.
const double timelineSectionLabelGutterWidth = 0;

/// Width of the grid's vertical scrollbar COLUMN.
///
/// 14 → 16 (rail-window round): the lane has to be comfortable to grab
/// because it stopped being a leftover gap between the rail and the cells.
/// It went to the far left so the splitter could have that gap, and it
/// stood at the frame area's far right for F-409, and past the splitter
/// again since F-459 (`timeline_grid_frame`);
/// the x-sheet's column carries two bars, the rail's above the splitter
/// and the frame's below it.
///
/// F-409 (유저): 「프레임영역의 세로 스크롤바. 지금보다 살짝 더 두꺼운 스크롤바
/// 사용」 — the thick bar ([AppScrollbarLane.thick]), and F-440 (유저
/// 2026-10-23) keeps it so in either orientation: 「타임라인/콘티패널쪽은
/// 세로 이동을 두꺼운거, 가로를 얇은것」.
const double timelineVerticalScrollbarWidth = AppScrollbarLane.thick;

/// The horizontal scrollbar rail closing the bottom of a grid. Both grids
/// declared it privately (R10 R6 found the third copy while deriving the
/// x-sheet's header against it); a number two surfaces subtract from the
/// same viewport belongs to neither of them. The thin bar — F-440: 「가로를
/// 얇은것」.
const double timelineBottomScrollbarRailHeight = AppScrollbarLane.thin;

/// The paper-timesheet stride LADDER a frame axis thins its marks on (user
/// rule, R-toolbar slim round): every frame, then every 3rd (1, 4, 7, …),
/// 6th (1, 7, 13, …), 12th (1, 13, 25) and 24th (1, 25), doubling on —
/// always anchored at frame 1.
///
/// ↩️I-22 (유저 2026-09-12): 「룰러 텍스트 글자가 겹칠때 생략한다는
/// 느낌으로」. The rungs are the user's; WHICH rung stood at a zoom was a
/// threshold on the cell width here (every frame from 20px, then the first
/// rung spanning 40px) that claimed "labels never crowd or overflow"
/// without measuring one, and the grid's lines followed it down. Each mark
/// now climbs the ladder on its own measure — a number by its measured
/// extent (`TimelineRulerScale.labelEveryFrames`), a line by its stroke
/// (`timelineGridLineEveryFrames`). A NUMBER climbs only the rungs that
/// divide a second, and past them stands under the seconds' marks (I-102 —
/// 「서로 같은기준」).
///
/// ↩️I-22 (the ten-minute floor, 2026-09-26): the list stopped at 96 — at
/// the old 2.4px floor 96 frames held any number the ruler writes. At an
/// eighth of a pixel they hold a fifth of one, so past the rungs the user
/// named the ladder goes on doubling, as the rule always said, as far as a
/// mark asks ([timelineFrameStrides]).
const List<int> timelineFrameStrideLadder = [1, 3, 6, 12, 24];

/// Every rung of the ladder, densest first: the rungs the user named, then
/// doubling on without end.
Iterable<int> timelineFrameStrides() sync* {
  yield* timelineFrameStrideLadder;
  for (var stride = timelineFrameStrideLadder.last * 2; ; stride *= 2) {
    yield stride;
  }
}

/// The densest rung of the ladder ([timelineFrameStrides]) whose span, over
/// cells of [cellExtent], holds a mark of [markExtent] — the one question
/// every mark asks, each with its own extent.
int timelineStrideHolding(double markExtent, double cellExtent) {
  assert(markExtent.isFinite && cellExtent > 0);
  for (final stride in timelineFrameStrides()) {
    if (markExtent <= stride * cellExtent) {
      return stride;
    }
  }
  throw StateError('the ladder has no top rung');
}

/// The first frame at or after [frame] that a walk over every [stride]th
/// frame stands on — where a window's walk of marks starts.
int timelineFirstOnStride(int frame, int stride) =>
    (frame + stride - 1) ~/ stride * stride;

class TimelineGridMetrics {
  static const int defaultMinimumVisibleFrameCells = 24;

  const TimelineGridMetrics({
    this.minimumVisibleFrameCells = defaultMinimumVisibleFrameCells,
    this.layerControlsWidth = timelineLayerControlsWidth,
    this.frameCellWidth = timelineFrameCellWidth,
    this.layerRowHeight = timelineLayerRowHeight,
    this.verticalScrollbarWidth = timelineVerticalScrollbarWidth,
    this.sectionLabelGutterWidth = timelineSectionLabelGutterWidth,
    this.railColumns = layerRailColumnWidthsAtOne,
  }) : assert(minimumVisibleFrameCells >= 0),
       assert(layerControlsWidth >= 0),
       assert(frameCellWidth > 0),
       assert(layerRowHeight > 0),
       assert(verticalScrollbarWidth >= 0),
       assert(sectionLabelGutterWidth >= 0);

  /// Default metrics matching the current [LayerTimelineGrid] behavior.
  static const TimelineGridMetrics defaults = TimelineGridMetrics();

  /// Same geometry with a different frame-axis cell extent (zoom), or a
  /// different NATURAL rail extent.
  ///
  /// The rail extent is here for hosts that state their own — the
  /// storyboard's rail, which carries the same number as this one since
  /// 2026-08-04 and is deliberately still its own constant (the user's
  /// condition: same width, independent in code). NOT for the splitter:
  /// the window size is a listenable precisely so it stays out of this
  /// memo key.
  ///
  /// And a different ROW HEIGHT, for the host that shows the grid: a row
  /// grows with its words under the OS text size
  /// ([timelineLayerRowHeightIn], text-scale-rail-rows).
  TimelineGridMetrics copyWith({
    double? frameCellWidth,
    double? layerControlsWidth,
    double? layerRowHeight,
    LayerRailColumnWidths? railColumns,
  }) {
    return TimelineGridMetrics(
      minimumVisibleFrameCells: minimumVisibleFrameCells,
      layerControlsWidth: layerControlsWidth ?? this.layerControlsWidth,
      frameCellWidth: frameCellWidth ?? this.frameCellWidth,
      layerRowHeight: layerRowHeight ?? this.layerRowHeight,
      verticalScrollbarWidth: verticalScrollbarWidth,
      sectionLabelGutterWidth: sectionLabelGutterWidth,
      railColumns: railColumns ?? this.railColumns,
    );
  }

  /// These metrics at the zoom [cell] — these, where they stand at it: what
  /// a frame panel laid at a zoom its host built no part of reads
  /// (`LaidZoom`), the grids' and their rows' alike.
  TimelineGridMetrics atCell(double cell) =>
      frameCellWidth == cell ? this : copyWith(frameCellWidth: cell);

  /// Minimum frame cells kept visible even when the cut has fewer frames.
  final int minimumVisibleFrameCells;

  /// Width of the fixed layer controls column.
  final double layerControlsWidth;

  /// Width of each frame cell and frame header.
  final double frameCellWidth;

  /// Height of each layer row and the frame header row.
  final double layerRowHeight;

  /// A layer row's extent on the layer axis: [layerRowHeight], or
  /// [timelineBigRowRows] of it on a row its big-row button stands up
  /// (I-187). The ledger's and the rail row's — one number for the two.
  double layerRowExtent({required bool big}) =>
      big ? layerRowHeight * timelineBigRowRows : layerRowHeight;

  /// Width of the layer-axis bar's column, at the frame area's far right
  /// ([timelineVerticalScrollbarWidth]).
  final double verticalScrollbarWidth;

  /// The section-bracket gutter leading the layer rail (the timesheet's
  /// ACTION/SE/CAMERA group headings wrapping their rows); included in
  /// [layerControlsWidth].
  final double sectionLabelGutterWidth;

  /// A row's extent along the rail: [layerControlsWidth] past the
  /// [sectionLabelGutterWidth] — a layer row's, a lane label's, the empty
  /// rail's, and the effects panel's floor (I-199).
  double get railRowExtent => layerControlsWidth - sectionLabelGutterWidth;

  /// The rail's word-holding columns where the grid is shown
  /// ([layerRailColumnWidthsIn], text-scale-rail-columns). Every rail
  /// row, the legend and the sheet's stood-up headers lay their
  /// trailing run out from this one answer.
  final LayerRailColumnWidths railColumns;

  @override
  bool operator ==(Object other) {
    return other is TimelineGridMetrics &&
        other.minimumVisibleFrameCells == minimumVisibleFrameCells &&
        other.layerControlsWidth == layerControlsWidth &&
        other.frameCellWidth == frameCellWidth &&
        other.layerRowHeight == layerRowHeight &&
        other.verticalScrollbarWidth == verticalScrollbarWidth &&
        other.sectionLabelGutterWidth == sectionLabelGutterWidth &&
        other.railColumns == railColumns;
  }

  @override
  int get hashCode => Object.hash(
    minimumVisibleFrameCells,
    layerControlsWidth,
    frameCellWidth,
    layerRowHeight,
    verticalScrollbarWidth,
    sectionLabelGutterWidth,
    railColumns,
  );

  @override
  String toString() {
    return 'TimelineGridMetrics('
        'minimumVisibleFrameCells: $minimumVisibleFrameCells, '
        'layerControlsWidth: $layerControlsWidth, '
        'frameCellWidth: $frameCellWidth, '
        'layerRowHeight: $layerRowHeight, '
        'verticalScrollbarWidth: $verticalScrollbarWidth, '
        'railColumns: $railColumns)';
  }
}
