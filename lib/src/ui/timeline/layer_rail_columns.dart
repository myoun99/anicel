import 'package:flutter/material.dart';

import 'axis_turn.dart';

import '../../models/attached_placement.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_kind_choices.dart';
import '../input/control_press_claim.dart';
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/named.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/rail_glyph_button.dart';
import 'layer_label_controls.dart';
import 'row_control_surface.dart';

/// The rail row's COLUMN SKELETON — the one declaration of slot ORDER and
/// slot WIDTH, shared by every surface that draws a horizontal rail row.
///
/// R9 #22 is what this file exists to prevent. Four surfaces hand-listed
/// the same columns — the timeline rows, the rail legend header, and the
/// storyboard's V and S rows — and they had drifted apart:
///
/// * the storyboard's V row omitted the sheet and mark slots and drew an
///   18px icon where the canonical type button is 22, so its name and
///   everything measured from it sat **44px** left of every other row's;
/// * the legend header's kind cell was 18 where the rows' is 22, a 4px
///   drift under the LAYER heading;
/// * the storyboard's S row put its kind icon INSIDE the name area, so the
///   name started 6px early.
///
/// The lesson R9 keeps re-learning: what gets shared must be the RAW value
/// (here the slot widths and their order), not each surface's derived
/// arrangement of it. Passing null RESERVES a slot — an empty box of the
/// same width — because every row reserves every slot (the Excel-grid
/// rule) so the legend's column icons sit over their columns.

/// The BIG-ROW button's slot (I-187): one rail button's, between the take
/// and the lane twirl.
///
/// 🗣️I-187-Q2 (유저 2026-12-02, 「틈을 버튼 한 칸(16)으로」, asked against
/// the button squeezed into the 8): 「애초부터 미묘하게 0.5칸정도 비어있으니
/// 이를통해 패딩없애고 버튼채움」 — the controls move 8 along and the name
/// gives the 8. ↩️An empty 8 stood here (`layerRailSectionGap`, A6
/// 2026-08-17): the room the label and the controls breathed apart by,
/// which the button now keeps.
const double layerBigRowSlotWidth = layerLaneToggleSlotWidth;

/// What a rail row keeps past its last column, along the rail — the room
/// after the blend chip (F-443, 유저 2026-10-23: 「합성모드버튼의 오른쪽에
/// 쓸데없는 패딩이 너무 큰데, 다른 패딩이랑 규칙 통일해서 적용. 예를들어
/// 불투명도랑 블렌드모드 사이의 공간정도만 패딩주면 될듯. 통일감우선」): half
/// a chip gap, which with the chip's own half ([_plateIn]) is the gap the
/// bar and the chip stand apart by. ↩️8, written into every surface that
/// ends a rail row.
const double layerRailEndPadding = layerControlChipGap / 2;

/// The TYPE BUTTON's slot (UI-R24 #7) — the row's KIND icon, on every row
/// kind including attach rows (R10 R3 moved their placement arrow to the
/// sheet slot). A fixed column of its own, so attach rows align with every
/// other row instead of indenting.
const double layerTypeSlotWidth = 22;

/// Where a rail row's NAME begins, measured from the row's left edge at
/// zero indent. Every rail surface must agree on this number; the parity
/// test asserts it against the real rendered geometry, not against this
/// constant, so a drift cannot be papered over by editing it.
const double layerRailLeadingWidth =
    // A6 (2026-08-17): the colour label LEADS the layer area — flush
    // against the section zone, left of the twirl (it used to sit between
    // the timesheet and type buttons, framed by two chip gaps; one gap
    // died in the move and the name column absorbs the 4px).
    layerSectionLabelSlotWidth +
    // I-5: the take label sits immediately right of the colour label and
    // the pair reserves one slot, so a row with no take does not let the
    // name slide left (⛔없다가 생기는 UI 금지).
    layerLabelSlotWidth +
    layerBigRowSlotWidth +
    layerLaneToggleSlotWidth +
    layerTimesheetSlotWidth +
    layerControlChipGap +
    layerTypeSlotWidth +
    layerControlChipGap;

/// Where the colour label's slot begins along a rail row — past the section
/// slot when the row has one ([layerRailLeadingCells] lays them in this
/// order). A big row stands its label the whole row from here (I-187-Q9).
double layerRailLabelSlotStart({required bool includeSectionSlot}) =>
    includeSectionSlot ? layerSectionLabelSlotWidth : 0;

/// ONE slot, measured along the rail's OWN axis.
///
/// R10 R6: the horizontal rail spends a slot's extent as width, the x-sheet's
/// stood-up column header spends it as height. Both read the same numbers
/// from the same list — an axis parameter, not a second skeleton, because a
/// second skeleton is exactly what R9 #22 was.
/// 🚨H1 (유저 2026-08-21): a slot that HOLDS something is a CONTROL, and a
/// control is not a place to grab the row by — 「버튼쪽 클릭하면 선택범위
/// 작동 안 하도록 … 레이어이름영역이나 그 외 버튼 요소가 아닌 부분만」.
///
/// Marked HERE, in the one builder every rail surface goes through, rather
/// than at each control: a control added later is covered by construction.
/// ⛔An EMPTY slot stays grabbable on purpose — reserved space is not a
/// button, and this rail reserves a great deal of it.
///
/// A swipe column is a control already, so it stands as the slot itself
/// ([RailSwipeColumnSlot]) rather than inside one.
Widget layerRailSlot(Axis axis, double extent, [Widget? child]) =>
    switch (child) {
      null => alongBox(axis, extent),
      final RailSwipeColumnPointer column => RailSwipeColumnSlot(
        axis: axis,
        extent: extent,
        column: column,
      ),
      _ => RowControlSurface(axis: axis, extent: extent, child: child),
    };

/// A rail button's box, tight to its slot: [slot] along the rail, [across]
/// the other way. The rail's law, read off the onion column rather than
/// invented per cell — `layerLaneToggleSlotWidth` is 16 and an IconButton
/// left alone asks for 48. The slot is the PARENT's number, so it travels as
/// an [AppIconButtonBox] rather than a token.
AppIconButtonBox railSlotBox(
  Axis axis, {
  required double slot,
  required double across,
  required double iconSize,
}) {
  final box = sizeAlong(axis, along: slot, across: across);
  return AppIconButtonBox(
    width: box.width,
    height: box.height,
    iconSize: iconSize,
  );
}

/// The TWIRL glyph, for every rail surface in either orientation.
///
/// R10 R6 shipped two of them disagreeing: the layer's lane toggle drew
/// `▾ = open` while the lane GROUP header beside it drew `▸ = open`, so the
/// identical state read as opposite arrows two columns apart. `▾ open, ▸
/// shut` is what every other twirl in the app says, and pointing the glyph
/// at where the lanes physically open would have made the sheet disagree
/// with the timeline instead — one convention beats two geometries.
///
/// ↩️Save a half of a base's attach fold, open (🗣️I-175-Q4 (나) 「펼치면 제
/// 쪽을 가리킨다」): [side] above points up, below down; shut is ▸ as
/// every twirl's. Its sheet half is the rail's turned on its side
/// (「엑스시트는 그냥 90도 회전시키면 되잖아」), glyph and all.
IconData layerRailTwirlIcon({
  required bool expanded,
  AttachedPlacement? side,
}) => switch ((expanded, side)) {
  (false, _) => Icons.arrow_right,
  (true, AttachedPlacement.above) => Icons.arrow_drop_up,
  (true, _) => Icons.arrow_drop_down,
};

/// THE TWIRL — the app's one: what a row holds under it hangs open or folds
/// by this. A folder's members and an attach base's attach rows (UI-R20 #9)
/// at the far edge of the row's name (F-29, 유저 2026-08-24: 「위치는 항상
/// 고정으로 두고싶기때문에 레이어 이름영역의 오른쪽정렬로 고정」); a row's
/// property lanes in its leading lane slot; a lane group's members on the
/// group's header.
///
/// One button for every surface that lists the stack: the timeline's rail
/// and the export window's list (F-289, 유저 2026-10-06: 「타임라인처럼
/// 어태치레이어 펼치는 버튼 똑같이 통일해서 넣어서」). ↩️The lane twirls were
/// each their own until I-57 ①: the timeline row's an icon button, the
/// storyboard rows' an `InkWell` in a colour of their own with no tooltip
/// (「the timeline rows' lane chevron, storyboard-prefixed」), the lane
/// group header's an `InkWell` with a circle of its own.
class LayerFoldTwirl extends StatelessWidget {
  const LayerFoldTwirl({
    super.key,
    required this.name,
    required this.expanded,
    required this.onToggle,
    this.axis = Axis.horizontal,
    this.tooltip = '',
    this.across = layerRailCellAcross,
    this.iconSize = 16,
    this.side,
    this.lit = true,
  });

  /// What a finder calls the twirl — its [RailGlyphButton.name], or the
  /// glyph's own where the twirl only shows ([Named]).
  final String name;
  final bool expanded;

  /// What a press on the twirl does — or null where the twirl only SHOWS
  /// the fold and the row around it is what is pressed (the shortcut
  /// window, 유저 2026-10-09: 「누르는건 그 항목 전체니까 접기펼치기 위젯은
  /// 그냥 보이기만할뿐인것임」).
  final VoidCallback? onToggle;
  final Axis axis;

  /// What the twirl does, where it says ([layerLaneTwirlTooltip]).
  final String tooltip;

  /// The box across the rail, where it is not the one a layer row's cells
  /// stand in: a storyboard row's own height, a lane group header's glyph,
  /// a half of a base's attach fold, a line of no rail's.
  final double across;

  /// The glyph's square — a half of a base's attach fold draws it smaller.
  final double iconSize;

  /// The side a half of a base's attach fold folds ([layerRailTwirlIcon]),
  /// or null on every other twirl.
  final AttachedPlacement? side;

  /// Whether what the twirl folds shows anything — off-coloured
  /// ([railGlyphOffInk]) where it does not (I-175: a group fold's twirl;
  /// every other twirl stays lit).
  final bool lit;

  /// The rail's button (I-57 ①), so it hovers in the shape every rail
  /// button hovers in — R26 #28's 「like every other」, which a hand-rolled
  /// `InkWell` with a circle of its own kept it from.
  ///
  /// ⛔A twirl that only SHOWS is the glyph alone — no claim, no dead
  /// button: a claim, even one that fires nothing, is the deepest on its
  /// spot and would take the press from the row that IS the button.
  @override
  Widget build(BuildContext context) {
    final toggle = onToggle;
    final icon = layerRailTwirlIcon(expanded: expanded, side: side);
    final ink = lit ? null : railGlyphOffInk(context);
    if (toggle == null) {
      return Named(
        name,
        child: alongBox(
          axis,
          layerLaneToggleSlotWidth,
          child: acrossBox(
            axis,
            across,
            child: Icon(icon, size: iconSize, color: ink),
          ),
        ),
      );
    }
    return RailGlyphButton(
      name: name,
      tooltip: tooltip,
      glyph: RailIconGlyph(icon, color: ink),
      onPressed: toggle,
      size: railSlotBox(
        axis,
        slot: layerLaneToggleSlotWidth,
        across: across,
        iconSize: iconSize,
      ),
    );
  }
}

/// The box across the rail a HALF of a split slot stands in — half the
/// folder twirl's — and the glyph it draws: smaller than the twirl's 16, as
/// the half is (I-175-Q4).
const double railHalfAcross = layerRailCellAcross / 2;
const double railHalfIcon = 12;

/// THE SPLIT SLOT: two buttons in one slot's box, [upper] over [lower] —
/// a base's attach fold (🗣️I-175, 유저 2026-11-15: 「어태치 접기/펼치기
/// 버튼을 위아래로 나눠서 위 펼치기 아래 펼치기 이렇게 두개」) and the blend's
/// steps (🗣️I-203, 유저 2026-12-09: 「위아래버튼은 같은 칸 안에 위 아래
/// 공간 나눠서. 어태치 버튼 위아래처럼」). Each half stands
/// [railHalfAcross] across. The sheet's is the rail's turned a quarter
/// clockwise (I-175-Q4: 「엑스시트는 그냥 90도 회전시키면 되잖아」), glyphs
/// and all — the upper half to the right.
Widget railSlotHalves(
  Axis axis, {
  required Widget upper,
  required Widget lower,
}) {
  final halves = Column(
    mainAxisSize: MainAxisSize.min,
    children: [upper, lower],
  );
  return axis == Axis.horizontal
      ? halves
      : RotatedBox(quarterTurns: 1, child: halves);
}

/// Two STEPS in a split slot ([railSlotHalves]): ▲ to the one before in a
/// list and ▼ to the one after, [nameOf] what a finder calls each. One that
/// goes nowhere is dark, its place kept.
///
/// The blend's (🗣️I-203) and the cut's in the legend (🗣️F-784, 유저
/// 2027-01-02: 「그 버튼 오른쪽에 위아래 버튼둬서 컷버튼의 리스트 순서상 전/후
/// 컷 버튼으로 이동」).
Widget railStepHalves(
  Axis axis, {
  required String Function(String way) nameOf,
  required ({String tooltip, VoidCallback? onPressed}) up,
  required ({String tooltip, VoidCallback? onPressed}) down,
}) {
  Widget half(
    String way,
    IconData glyph,
    ({String tooltip, VoidCallback? onPressed}) step,
  ) => RailGlyphButton(
    name: nameOf(way),
    tooltip: step.tooltip,
    glyph: RailIconGlyph(glyph),
    onPressed: step.onPressed,
    size: railSlotBox(
      Axis.horizontal,
      slot: layerBlendStepSlotWidth,
      across: railHalfAcross,
      iconSize: railHalfIcon,
    ),
  );
  return railSlotHalves(
    axis,
    upper: half('up', Icons.arrow_drop_up, up),
    lower: half('down', Icons.arrow_drop_down, down),
  );
}

/// What a row's LANE twirl says it will do.
String layerLaneTwirlTooltip({required bool expanded}) => expanded
    ? AppText.strings.railCollapseLanes
    : AppText.strings.railExpandLanes;

/// What a row's twirl says where it opens the row's cels — the layer
/// panel's.
String layerCelTwirlTooltip({required bool expanded}) => expanded
    ? AppText.strings.railCollapseCels
    : AppText.strings.railExpandCels;

/// The BIG-ROW slot's cell (I-187): the button that stands [layer]'s row
/// [timelineBigRowRows] rows tall, or back — a swipe column like every
/// toggle on the row (「버튼이면 다 가능하도록」, `railSwipeColumns`). None
/// where the host hands no verb: the slot stays reserved.
///
/// 🗣️I-187-Q1 (유저 2026-12-02): 「B 위아래 화살표(height)」 — a glyph the
/// app used nowhere, apart from the lane twirl beside it.
Widget? layerRailBigRowCell({
  required String name,
  required Axis axis,
  required bool big,
  required VoidCallback? onPressed,
}) {
  if (onPressed == null) return null;
  return RailSwipeColumnPointer(
    column: RailSwipeColumn.bigRow,
    child: RailGlyphButton(
      name: name,
      tooltip: big
          ? AppText.strings.railShowRowSmall
          : AppText.strings.railShowRowBig,
      glyph: const RailIconGlyph(Icons.height),
      onPressed: onPressed,
      isSelected: big,
      size: railSlotBox(
        axis,
        slot: layerBigRowSlotWidth,
        across: layerRailCellAcross,
        iconSize: 16,
      ),
    ),
  );
}

/// The cells BEFORE a rail row's name, in order. Null cells reserve their
/// slot.
///
/// [axis] is the rail's own direction: horizontal for the timeline's rows
/// and the storyboard's, vertical for the x-sheet's column headers, where
/// the identical list runs top-to-bottom instead of left-to-right.
List<Widget> layerRailLeadingCells({
  Axis axis = Axis.horizontal,
  bool includeSectionSlot = true,
  bool includeBigRowSlot = true,
  Widget? sectionBand,
  Widget? bigRow,

  Widget? laneToggle,
  Widget? timesheet,
  Widget? mark,
  Widget? typeButton,
}) {
  return [
    // The reserved section slot (UI-R7 #2): the section ZONE — tint,
    // upright label, flyout tap — overlays the whole run from the grid
    // (SectionBandZone), old-gutter style. The legend header is the one
    // surface that puts something IN the slot (its sections flyout).
    //
    // [includeSectionSlot] false is the x-sheet's column header (R10 R6):
    // its section band is a strip of its OWN above the headers, spanning
    // each run's columns, so reserving the slot again inside every header
    // would count the band twice.
    if (includeSectionSlot)
      if (sectionBand == null)
        LayerSectionBandCell(axis: axis)
      else
        layerRailSlot(axis, layerSectionLabelSlotWidth, sectionBand),
    // A6 (2026-08-17): the colour label is the layer area's FIRST cell —
    // a full-row plate flush against the section zone, left of the twirl
    // (「위치 = 레이어 영역 맨 왼쪽(펼치기 버튼 왼쪽)」, 「패딩 절대 금지」).
    // Nesting indents the cells AFTER it, so the label holds the far left
    // on foldered rows too. ↩️An empty gap followed it, the label and the
    // controls breathing apart; the big-row button stands there now
    // (I-187-Q2, [layerBigRowSlotWidth]).
    layerRailSlot(axis, layerLabelSlotWidth, mark),
    //
    // [includeBigRowSlot] false is the layer panel's rows, which no button
    // makes big — 🗣️F-767 (유저 2027-01-01): 「셀 접기버튼이랑 테이크버튼
    // 사이 공간도 필요없는데 공간 비어있는거 신경쓰이고」.
    if (includeBigRowSlot) layerRailSlot(axis, layerBigRowSlotWidth, bigRow),
    // 🪦THE NESTING RUN IS GONE — one blank cell per level plus a ↳ cell
    // used to sit here, and it pushed every button right by 32px at depth 1
    // and 16 more per level after that (유저 2026-08-29: 「무한으로 늘리면
    // 점점 화살표아이콘등으로 1칸 밀리는데 계속밀려서 제대로 안보이게된다」).
    //
    // ⇒ Depth now lives inside the NAME column ([layerRailNameIndent]), so
    // every button sits at the same x whatever the depth. The name is what
    // gets narrower, and a clipped name still reads while a clipped button
    // cannot be pressed.
    //
    // ⛔That also retires the exception this run needed: an attach row used
    // to keep its nesting CELL and give up the glyph, because two arrows a
    // column apart answered 「what is this attached to」 with different
    // nouns (R5 #18). With no nesting cell there is one arrow again.
    layerRailSlot(axis, layerLaneToggleSlotWidth, laneToggle),
    layerRailSlot(axis, layerTimesheetSlotWidth, timesheet),
    layerRailSlot(axis, layerControlChipGap),
    layerRailSlot(axis, layerTypeSlotWidth, typeButton),
    layerRailSlot(axis, layerControlChipGap),
  ];
}

/// The TIMESHEET slot's cell for [layer]'s row on any rail surface — the
/// timeline's rows and the storyboard's label rows raise the same cell
/// through this one factory (the round-8 audit, 2026-09-06: each surface
/// had spelled the gate and the wrap itself, and the storyboard copies
/// had no attach-arrow branch).
///
/// Timesheet + mark chips lead the label. Attach rows (W5) hide the sheet
/// toggle — they are display accessories of their base, never sheet
/// columns — and R10 R3 put their ARROW in the slot the toggle vacates, so
/// the column reads "sheet, or what this row is attached to". The gate is
/// the same on both surfaces: the sheet once had no `attachedToLayerId`
/// check, so an attach column showed a live sheet toggle the rail hides.
///
/// I-1: the column the report named 「타임시트버튼이든 뭐 그런것들」. The
/// claim goes on at the RAIL, not inside the button.
///
/// [attachArrow] non-null is the attach row's arrow; otherwise
/// the toggle when [layerCarriesTimesheetToggle], else null (the slot
/// stays reserved and empty). A host that hands in no [onToggle] mounts no
/// toggle on the row.
Widget? layerRailTimesheetCell({
  required String keyPrefix,
  required Layer layer,
  required ValueChanged<LayerId>? onToggle,
  LayerAttachArrow? attachArrow,
}) {
  if (attachArrow != null) {
    return LayerAttachArrowCell(
      keyPrefix: keyPrefix,
      layer: layer,
      arrow: attachArrow,
    );
  }
  if (onToggle == null || !layerCarriesTimesheetToggle(layer)) {
    return null;
  }
  return RailSwipeColumnPointer(
    column: RailSwipeColumn.timesheet,
    child: LayerTimesheetToggleButton(
      keyPrefix: keyPrefix,
      layerId: layer.id,
      onTimesheet: layer.onTimesheet,
      onToggle: onToggle,
    ),
  );
}

/// How far a row at [depth] indents its NAME — the whole of nesting now.
///
/// 🚨Guides, not cells: a level costs [layerRailGuideWidth] instead of the
/// 16px slot the leading run used to spend, and it comes out of the name
/// rather than out of the buttons.
const double layerRailGuideWidth = 8;

double layerRailNameIndent(int depth) => depth * layerRailGuideWidth;

/// The nesting guides — one hairline per folder level, drawn in the indent
/// the name gives up (유저 2026-08-29: the buttons keep one x at every
/// depth, the NAME is what gives ground). Null at depth 0 so the caller
/// adds nothing.
///
/// 🚨ONE DRAWING FOR EVERY SURFACE THAT LISTS THE STACK: the timeline row
/// and the export window's layer list (유저 2026-09-09: 「폴더는 지금 폴더
/// 내부 레이어를 ㅣ 로 표현하는데 그런거 전부」).
///
/// 🚨F-81 (유저 2026-09-11): 「일반 폴더의 내부 레이어에 이름영역 왼쪽에 ㅣ
/// 아이콘? 있는데 너무 어두우니 좀 더 밝게」. The hairline's colour belongs to
/// the drawing, so it is picked HERE — `outline`, a step up from the
/// `outlineVariant` both callers used to pass on their own.
Widget? layerRailDepthGuides(
  Axis axis,
  int depth, {
  required ColorScheme colorScheme,
}) {
  if (depth == 0) return null;
  return alongBox(
    axis,
    layerRailNameIndent(depth),
    child: Flex(
      direction: axis,
      children: [
        for (var level = 0; level < depth; level += 1)
          alongBox(
            axis,
            layerRailGuideWidth,
            child: Center(
              child: sizedAlong(
                axis,
                along: 1,
                across: double.infinity,
                child: ColoredBox(color: colorScheme.outline),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The cells AFTER a rail row's name, in order. Null cells reserve
/// their slot; a column [optionalColumns] does not carry is dropped outright,
/// which is the HOST's answer, as distinct from a row that merely has
/// nothing to put there.
List<Widget> layerRailTrailingCells({
  Axis axis = Axis.horizontal,
  required LayerRailColumnWidths columns,
  required LayerRailOptionalColumns optionalColumns,
  Widget? clip,
  Widget? matte,
  Widget? fx,
  Widget? onion,
  Widget? visibility,
  Widget? opacity,
  Widget? blendStep,
  Widget? blend,
  Widget? trailingRegion,
}) {
  // 🗣️audio-fx-grows-like-the-pros-Q4 (「이름표 머리로 옮긴다」): a header
  // wearing a region and a [blend] both — the name tag's preview and its
  // pose's basis chip — keeps the chip in its column, the region running
  // up to it.
  final blendBesideRegion =
      trailingRegion != null && blend != null && optionalColumns.blend;
  return [
    ...layerRailLaidCells(axis: axis, clip: clip, matte: matte, fx: fx),
    // R5 #7: everything AFTER fx as ONE region instead of its columns — a
    // group header has no eye and, but for a basis chip, no blend, so the
    // space is free and a preview wants it whole. The EXTENT is identical
    // either way (it comes from [layerRailTrailingWidth]), which is what
    // keeps the fx column pinned however this branches.
    if (trailingRegion != null) ...[
      layerRailSlot(
        axis,
        layerRailTrailingWidth(
              columns: columns,
              from: LayerRailTrailingSlot.onion,
              optionalColumns: optionalColumns,
            ) -
            (blendBesideRegion ? columns.blend : 0),
        trailingRegion,
      ),
      if (blendBesideRegion)
        layerRailSlot(axis, columns.blend, _plateIn(axis, blend)),
    ] else ...[
      ...layerRailShownCells(
        axis: axis,
        columns: columns,
        optionalColumns: optionalColumns,
        cells: (onion: onion, visibility: visibility, opacity: opacity),
      ),
      if (optionalColumns.blend)
        ...layerRailBlendCells(
          axis: axis,
          columns: columns,
          step: blendStep,
          blend: blend,
        ),
    ],
  ];
}

/// The run's first cells: what lays the row on those under it.
List<Widget> layerRailLaidCells({
  required Axis axis,
  required Widget? clip,
  required Widget? matte,
  required Widget? fx,
}) => [
  layerRailSlot(axis, layerClipSlotWidth, clip),
  layerRailSlot(axis, layerMatteSlotWidth, matte),
  layerRailSlot(axis, layerFxSlotWidth, fx),
];

/// The run's middle cells: how the row shows.
List<Widget> layerRailShownCells({
  required Axis axis,
  required LayerRailColumnWidths columns,
  required LayerRailOptionalColumns optionalColumns,
  required ({Widget? onion, Widget? visibility, Widget? opacity}) cells,
}) => [
  if (optionalColumns.onion)
    layerRailSlot(axis, layerOnionSlotWidth, cells.onion),
  layerRailSlot(axis, layerVisibilitySlotWidth, cells.visibility),
  layerRailSlot(axis, columns.opacity, _plateIn(axis, cells.opacity)),
];

/// The run's last two cells, the blend column's: the end of the row's one
/// line, or of its lower one (`LayerRowOnTwoLines`).
List<Widget> layerRailBlendCells({
  required Axis axis,
  required LayerRailColumnWidths columns,
  required Widget? step,
  required Widget? blend,
}) => [
  layerRailSlot(axis, layerBlendStepSlotWidth, step),
  layerRailSlot(axis, columns.blend, _plateIn(axis, blend)),
];

/// A PLATE in its slot — the opacity bar, the blend chip — with half the
/// rail's [layerControlChipGap] at each end of it along the rail, so a
/// plate stands off what is beside it as the buttons stand off each other.
///
/// 🚨F-409 (유저 2026-10-19): 「불투명도랑 합성모드 버튼이랑 이상하게 얘네만
/// 딱붙어있음. 다른것처럼 통일해서 패딩주도록」. ↩️Each plate filled its slot
/// to the edge, so the two met.
Widget? _plateIn(Axis axis, Widget? plate) => plate == null
    ? null
    : Padding(
        padding: axis == Axis.horizontal
            ? const EdgeInsets.symmetric(horizontal: layerControlChipGap / 2)
            : const EdgeInsets.symmetric(vertical: layerControlChipGap / 2),
        child: plate,
      );

/// How long a plate stands in a [column] that long: the column less the
/// chip gap [_plateIn] gives it — the opacity bar's own length in its
/// column, which the S row's Total keeps in the blend column (F-577 ·
/// I-177; ↩️half again it, F-606).
double layerRailPlateLength(double column) => column - layerControlChipGap;

/// The trailing run's slots, in the order [layerRailTrailingCells] emits
/// them. Naming them lets a host LOCATE a column instead of re-adding the
/// widths in a comment — see [layerRailTrailingWidth].
enum LayerRailTrailingSlot {
  clip,
  matte,
  fx,
  onion,
  visibility,
  opacity,
  blendStep,
  blend,
}

/// Which of the rail's OPTIONAL columns a HOST carries — its answer, as
/// distinct from a row that merely has nothing to put in one: a null cell
/// reserves its slot, a column the host does not carry is not there at all
/// (a timeline host that hands no onion verb carries no onion). ↩️The
/// storyboard rail carried none until I-89-Q22.
///
/// ONE answer to every question asked of the run — the cells a row lays
/// out, what the run costs, where a swipe finds a column, how tall the
/// sheet's header block stands — so a column cannot be there for one of
/// them and not for another. The timeline and the sheet read theirs off
/// what they were handed ([TimelineGridHooks.optionalRailColumns]); each
/// of their surfaces used to write that reading out again.
///
/// ↩️It carried the header graph's (I-89 ③) as a column of its own, the
/// legend's graph over it, from 2026-10-11 to 10-12: a graph's button is
/// a row's own, at the end of its name (유저 2026-10-12: 「추가로 공간
/// 만드는게아니라 이름공간을 줄여서 오른쪽정렬로 두는방식으로. 그러니까
/// 레전드에 있는 그래프버튼 삭제」).
typedef LayerRailOptionalColumns = ({bool onion, bool blend});

/// A host that carries none of them.
const LayerRailOptionalColumns noOptionalRailColumns = (
  onion: false,
  blend: false,
);

/// [LayerRailOptionalColumns] asked about one slot of the run.
extension LayerRailCarries on LayerRailOptionalColumns {
  /// Whether [slot] is in the host's run — every slot that is not optional
  /// is.
  bool carries(LayerRailTrailingSlot slot) => switch (slot) {
    LayerRailTrailingSlot.onion => onion,
    LayerRailTrailingSlot.blendStep || LayerRailTrailingSlot.blend => blend,
    _ => true,
  };
}

double _trailingSlotWidth(
  LayerRailTrailingSlot slot,
  LayerRailColumnWidths columns,
) => switch (slot) {
  LayerRailTrailingSlot.clip => layerClipSlotWidth,
  LayerRailTrailingSlot.matte => layerMatteSlotWidth,
  LayerRailTrailingSlot.fx => layerFxSlotWidth,
  LayerRailTrailingSlot.onion => layerOnionSlotWidth,
  LayerRailTrailingSlot.visibility => layerVisibilitySlotWidth,
  LayerRailTrailingSlot.opacity => columns.opacity,
  LayerRailTrailingSlot.blendStep => layerBlendStepSlotWidth,
  LayerRailTrailingSlot.blend => columns.blend,
};

/// What the trailing cells cost, counting only from [from] onward.
///
/// The default counts the whole run. Starting part-way through answers
/// "how much sits to the right of this column" — which is how the
/// eye-swipe band finds the eye without restating the control order, and
/// therefore without going stale the next time a column is added.
double layerRailTrailingWidth({
  required LayerRailColumnWidths columns,
  required LayerRailOptionalColumns optionalColumns,
  LayerRailTrailingSlot from = LayerRailTrailingSlot.clip,
}) {
  var total = 0.0;
  for (final slot in LayerRailTrailingSlot.values) {
    if (slot.index < from.index || !optionalColumns.carries(slot)) {
      continue;
    }
    total += _trailingSlotWidth(slot, columns);
  }
  return total;
}

/// What a row's type button turns it with (F-613): whether a row can take
/// a kind now, asked as the list opens, and the pick.
typedef LayerKindMenu = ({
  bool Function(LayerId layerId, LayerKind kind) takes,
  void Function(LayerId layerId, LayerKind kind) pick,
});

/// The list [layer]'s type button opens ([LayerTypeButton.kindChoices]):
/// [layerKindChoices], its own kind the current one, and one it cannot take
/// shown and shut (「셀이 여럿인 곳은 그 차이를 보여 주되 고를 수 없다」) —
/// the app's one list of values to pick from ([asFlyoutValueChoices]).
List<PanelFlyoutEntry> layerKindChoiceEntries(
  Layer layer, {
  required String keyPrefix,
  required LayerKindMenu menu,
}) => layerKindChoices.asFlyoutValueChoices(
  current: layer.kind,
  choiceOf: (kind) => PanelFlyoutChoice(
    key: '$keyPrefix-layer-kind-${kind.name}-${layer.id}',
    label: layerKindDisplayName(kind),
    icon: layerKindIcon(kind),
    enabled: menu.takes(layer.id, kind),
  ),
  onPicked: (kind) => menu.pick(layer.id, kind),
);

/// The row's TYPE BUTTON (UI-R24 #7): the kind icon, in the rail's fixed
/// type slot. Always the kind — an attach row's placement arrow rides the
/// sheet slot ([LayerAttachArrowCell], R10 R3).
///
/// R9: ONE widget, so every surface that states a row's identity states it
/// the same way. The x-sheet's column headers had no type slot at all (no
/// kind icon anywhere, and no way to see that a column is an attach row),
/// and the storyboard's two rail rows hand-rolled their own icons outside
/// the slot.
class LayerTypeButton extends StatelessWidget {
  const LayerTypeButton({
    super.key,
    required this.keyPrefix,
    required this.idValue,
    this.kind,
    this.folderCollapsed = false,
    this.icon,
    this.semanticLabel,
    this.onTap,
    this.kindChoices,
    this.height = layerRailCellAcross,
  });

  /// Addresses the surface: 'timeline' | 'xsheet' | 'storyboard'.
  final String keyPrefix;

  /// The subject's stable id for the names — a [LayerId]'s string, or a
  /// track's on the storyboard's V row.
  final String idValue;

  /// Null only on the rows that are not layers (the storyboard's V row is
  /// a TRACK); those pass [icon] instead.
  final LayerKind? kind;

  /// A folder's glyph reads its own fold.
  final bool folderCollapsed;

  /// Overrides the glyph for rows that are not layers (the V row's film
  /// strip).
  final IconData? icon;

  final String? semanticLabel;

  final VoidCallback? onTap;

  /// The kinds a press offers the row, as a list opened from the button —
  /// read as it opens (🗣️F-613: 「레이어의 아이콘 누르면 변경가능한 대상
  /// 뜨고 변경가능하게」). Null: a press is [onTap].
  final List<PanelFlyoutEntry> Function()? kindChoices;

  /// Rows shorter than the default (the storyboard's floor-height V row)
  /// pass their own so the button never overflows.
  final double height;

  /// What a press does: opens [kindChoices] where the row offers them, else
  /// [onTap].
  VoidCallback? _press(BuildContext context) => switch (kindChoices) {
    final choices? => () => showPanelFlyout(context, entries: choices()),
    null => onTap,
  };

  @override
  Widget build(BuildContext context) {
    // R10 R3: the type cell is ALWAYS the kind. The attach arrow used to
    // take this slot on attach rows, which cost them the one column that
    // says what kind of row they are — and the sheet slot beside it was
    // reserved and empty on exactly those rows. The arrow lives there now
    // ([LayerAttachArrowCell]).
    final folder = kind?.groupsLayers ?? false;
    final label =
        semanticLabel ??
        (kind == null ? 'Row' : layerTypeSemanticLabel(kind!));
    final glyph = folder
        ? (folderCollapsed ? Icons.folder : Icons.folder_open)
        : icon ?? layerKindIcon(kind!);
    final color = folder
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : null;
    final iconSize = folder ? 16.0 : 18.0;
    final name = '$keyPrefix-layer-type-button-$idValue';
    final onTap = _press(context);
    if (onTap == null) {
      // Nothing answers a press here (the export window's list), so it is
      // the kind's glyph alone, not a dead button worn dim — the claim
      // still stands, so the press is not a scroll.
      return ControlPressClaim(
        onPressed: null,
        child: Named(
          name,
          child: SizedBox(
            width: layerTypeSlotWidth,
            height: height,
            child: Center(
              child: Semantics(
                label: label,
                container: true,
                child: ExcludeSemantics(
                  child: Icon(glyph, size: iconSize, color: color),
                ),
              ),
            ),
          ),
        ),
      );
    }
    // The rail's button (I-57 ①): it hovers in the shape every rail button
    // hovers in, R26 #28's 「like every other」.
    return RailGlyphButton(
      name: name,
      tooltip: '',
      semanticLabel: label,
      glyph: RailIconGlyph(glyph, color: color),
      onPressed: onTap,
      size: AppIconButtonBox(
        width: layerTypeSlotWidth,
        height: height,
        iconSize: iconSize,
      ),
    );
  }
}

/// What a screen reader says about a row's kind button.
///
/// This was a SECOND table of the same ten names with ' layer' glued on —
/// hardcoded English, so the rail announced `Transition layer` while the
/// toolbar beside it said 「트랜지션」. It is not a table any more: the name
/// comes from [layerKindDisplayName] and the sentence around it from a
/// template, because 'X layer' is not a suffix in every language (fr puts
/// the noun first; ja and zh take no space).
String layerTypeSemanticLabel(LayerKind kind) {
  // A FOLDER is not "a folder layer" in any of them — it is a folder, which
  // is why the old table quietly broke its own pattern on this one row.
  if (kind == LayerKind.folder) {
    return AppText.strings.tlKindFolder;
  }
  return AppText.strings.tlKindSemanticTemplate.replaceAll(
    '{kind}',
    layerKindDisplayName(kind),
  );
}

/// What a rail row's EYE shows: the LIVE answer when the host gives one, and
/// the row's own captured flag when it does not.
///
/// 🚨★★★ONE PLACE, and `hidden_folder_is_hidden`'s ratchet is why. Three
/// rails need the same fallback, and spelling it at each of them raised the
/// count of places that answer 「is this row shown」 for themselves from 11
/// to 14. The ledger says that number only ever goes DOWN.
///
/// ⚠️[live] is a frame ahead of [layer] during a gesture: the button under
/// the finger fires on the DOWN (유저 2026-08-30) and a captured [Layer]
/// still reports what the last build saw. The bulk-drag needs the live one;
/// a host that has none still DRAWS the right thing from the capture.
///
/// ⛔NOT [LayerFolderQueries.rowVisible] — that folds in ancestor folders,
/// and the eye is this row's own switch.
bool layerRailEyeIsOn(Layer layer, {bool Function(LayerId id)? live}) =>
    live?.call(layer.id) ?? layer.isVisible;
