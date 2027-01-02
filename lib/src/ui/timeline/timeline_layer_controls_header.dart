import '../widgets/app_tooltip.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_mark.dart';
import '../theme/app_theme.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/field_slider.dart';
import '../widgets/fixed_label.dart' show FixedLabel;
import '../widgets/live_sheet.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/rail_glyph_button.dart' show RailPlateButton;
import '../widgets/tick_layer.dart';
import 'axis_turn.dart' show alongBox;
import 'layer_label_controls.dart';
import 'layer_matte_button.dart' show layerMatteIcon;
import 'layer_rail_columns.dart';
import 'memo_token.dart' show BySet, KeptPiece;
import 'axis_turn.dart' show sizeAlong;
import 'timeline_grid_metrics.dart';
import 'timeline_legend_menus.dart';
import 'timeline_row_filter.dart';
import '../text/app_strings.dart';
import '../text/vertical_writing_text.dart';
import '../widgets/drawn_icons.dart';
import '../widgets/icon_while_on.dart';

/// A button the legend's heading slot is
/// ([TimelineLayerControlsHeader.heading]):
/// its words, its tooltip, and the list it opens.
///
/// 🗣️I-150 (유저 2026-11-03): 「콘티패널에서 레전드의 레이어 텍스트
/// 없애고, 트랙이란 버튼 신설 … 해당 영역 전부 버튼」 — the conte panel's
/// timeline list; and 🗣️I-154 (유저 2026-11-04): 「타임라인패널의 레전드행의
/// 레이어부분 … 현재컷 이름을 여기로 옮겨서」 — the timeline panel's cut list.
class LegendHeadingButton {
  const LegendHeadingButton({
    required this.label,
    required this.tooltip,
    required this.entries,
    this.steps,
  });

  /// Its words, heard where they change: the cut stood in turns over at a
  /// crossing, and only the words are drawn again for it — on a tick layer
  /// of their own, as the bar's cut name was (I-22 ③) — while the legend
  /// is kept (I-57). A [FixedLabel] where they do not.
  final ValueListenable<String> label;
  final String tooltip;

  /// Built as the list opens, so it reads what stands then.
  final LegendFlyout entries;

  /// The steps past the button, in the slot with it; null where there are
  /// none, and the button has the slot whole.
  final LegendHeadingSteps? steps;

  /// [words] as this button: the heading slot whole, its words where the
  /// rows' heading stands, on a clear plate the legend's own shows through
  /// — and its hover with it (유저: 「호버하면 버튼 흰색호버색 된다던가」).
  Widget around(Widget words, {required double rowHeight}) =>
      RailFlyoutTrigger(
        key: const ValueKey<String>('legend-heading'),
        name: 'legend-heading',
        tooltip: tooltip,
        entriesBuilder: entries,
        shape: AppShapes.control(rowHeight),
        child: words,
      );
}

/// The steps beside a [LegendHeadingButton], from one of its list to the one
/// before or after it ([railStepHalves]).
///
/// 🗣️F-784 (유저 2027-01-02): 「지금 컷버튼의 영역 안그래도 넓으니 해당
/// 영역에서 둘이 공간 나눠쓰는느낌으로. 굳이 이 버튼때문에 전체적인 가로길이
/// 늘리지 않는다는뜻」.
class LegendHeadingSteps {
  const LegendHeadingSteps({
    required this.ways,
    required this.before,
    required this.after,
    required this.onStep,
  });

  /// Which of the two go anywhere, heard as the words are
  /// ([LegendHeadingButton.label]), on a tick layer of their own.
  final ValueListenable<({bool before, bool after})> ways;

  /// What each says it does.
  final String before;
  final String after;

  final void Function(int by) onStep;

  /// [button], and these after it along [axis], in the one slot.
  Widget beside(Widget button, Axis axis) => Flex(
    direction: axis,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: button),
      alongBox(
        axis,
        layerBlendStepSlotWidth,
        child: TickLayer(
          child: Center(
            child: ValueListenableBuilder<({bool before, bool after})>(
              valueListenable: ways,
              builder: (context, goes, _) => railStepHalves(
                axis,
                nameOf: (way) => 'legend-heading-step-$way',
                up: (
                  tooltip: before,
                  onPressed: goes.before ? () => onStep(-1) : null,
                ),
                down: (
                  tooltip: after,
                  onPressed: goes.after ? () => onStep(1) : null,
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// The legend's heading: the rows' name — or [heading]'s words, and the slot
/// is that button (I-150) — in [ink].
///
/// Plain heading (R4 #3): the old LAYER ▾ flyout's jobs moved to the command
/// bar (add) and the lane-column toggle (fold all). Stood up it writes
/// vertically, the same table the columns' own names use.
///
/// 🗣️F-548 (유저 2026-11-04): 「콘티패널 레전드의 타임라인1이라는 버튼의
/// 텍스트가 너무 작음. 일반 행 텍스트랑 똑같이 할수있나」 — the button's
/// words wear a row's name whole ([layerRowNameStyle]). The card named the
/// button; the plain heading keeps its own.
Widget _legendHeading(
  BuildContext context, {
  required bool isVertical,
  required LegendHeadingButton? heading,
  required double rowHeight,
  required Color ink,
}) {
  final rowName = heading == null ? null : layerRowNameStyle(context);
  Widget text(String words) => isVertical
      ? VerticalWritingText(
          key: const ValueKey<String>('legend-layer'),
          // The same word as lying down: F-37 tabled the timeline's heading
          // and left this one English.
          text: words,
          // Stands up with the names it heads (user, 2026-08-08): a heading
          // lying down over a column of upright names reads as a different
          // kind of label than the thing it labels.
          latinForm: VerticalLatinForm.upright,
          mainAlignment: 0,
          style:
              rowName ??
              TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: ink),
        )
      : Align(
          alignment: Alignment.centerLeft,
          child: EllipsisText(
            words,
            key: const ValueKey<String>('legend-layer'),
            maxLines: 1,
            style:
                rowName ??
                TextStyle(
                  fontSize: 9,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
          ),
        );
  if (heading == null) {
    return text(AppText.strings.tlLegendLayer);
  }
  final button = heading.around(
    // The slot whole, as a tick layer asks to be laid out: tight.
    SizedBox.expand(
      child: TickLayer(
        child: ValueListenableBuilder<String>(
          valueListenable: heading.label,
          builder: (context, words, _) => isVertical
              // Where the stood-up legend's Flex put the column: its own
              // width, centred, from the slot's top.
              ? Align(alignment: Alignment.topCenter, child: text(words))
              : text(words),
        ),
      ),
    ),
    rowHeight: rowHeight,
  );
  return heading.steps?.beside(
        button,
        isVertical ? Axis.vertical : Axis.horizontal,
      ) ??
      button;
}

/// The rail header cell, reborn as the LEGEND (R-toolbar round): the wide
/// '+ Layer' button is gone — instead each control column gets an icon
/// lined up exactly over its slot (Excel-header reading), and clicking a
/// legend icon opens the shared flyout with that column's bulk commands.
/// The corner cell above the section gutter opens the sections flyout.
///
/// R10 R6: stood up ([axis] vertical) this is the X-SHEET'S CORNER — the
/// box above the frame-number rail that used to read 'Frame' and label
/// nothing. Same list, same order, same slot extents, turned 90°, so the
/// sheet's column headers get named by the icons that name the timeline's.
class TimelineLayerControlsHeader extends KeptPiece {
  const TimelineLayerControlsHeader({
    super.key,
    required this.metrics,
    this.axis = Axis.horizontal,
    this.railExtent,
    required this.optionalColumns,
    this.legend,
    this.sections = const TimelineSectionSwitches(),
    this.onCollapseAllLanes,
    this.onExpandAllLanes,
    this.rowFilter = TimelineRowFilter.none,
    this.marksInUse = TimelineLegendMenus.noMarks,
    this.kinds = const {},
    this.visibilitySoloEnabled = false,
    this.anyLanesExpanded = false,
    this.displayedLayerIds,
    this.displayedOpacity = 1.0,
    this.displayedOnionSkinOn = false,
    this.heading,
  }) : assert(
         axis == Axis.horizontal || railExtent != null,
         'a stood-up legend is told its extent',
       );

  final TimelineGridMetrics metrics;

  /// The rail's own direction (R10 R6): horizontal above the timeline's
  /// rail, vertical in the x-sheet's corner.
  final Axis axis;

  /// How far the legend runs along [axis]; null takes the rail's width,
  /// which is an answer only lying down. Stood up it is the x-sheet's
  /// corner, told the header block's extent
  /// ([XSheetTimelineGrid.naturalHeaderBlockExtent]) — the value the block
  /// and its window read. ↩️A stood-up legend used to sum one up for itself
  /// when it was told none, by a sum the block's had stopped matching (it
  /// never took the lane values' hands off); nothing ever stood it up
  /// without telling it.
  final double? railExtent;

  /// The optional columns the ROWS beside this legend carry — the host's
  /// answer, which the legend lays its headings out by and, stood up,
  /// sizes itself from. A legend that disagreed with its rows would stop
  /// naming their columns.
  ///
  /// ↩️It used to be inferred from [legend]'s bulk callbacks unless forced,
  /// which is why the x-sheet's corner had to force it: its rows carry
  /// onion and blend, and it has no flyouts to infer them from. Every host
  /// says it now, so the heading follows the column on every surface.
  final LayerRailOptionalColumns optionalColumns;

  /// Null renders a display-only legend (no flyouts) — passive hosts.
  final LayerLegendCallbacks? legend;

  /// The sections flyout's switches.
  final TimelineSectionSwitches sections;

  /// The active row filter (for the legend flyouts' check marks).
  final TimelineRowFilter rowFilter;

  /// The marks the active cut's layers wear — the colour and take solos
  /// are built from these, read when they are
  /// ([TimelineLegendMenus.marksInUse] has why).
  final Set<LayerMark> Function() marksInUse;

  /// The kinds this panel's rows can be — the "solo kind" list (R4 #8,
  /// [TimelineLegendMenus.kinds] has F-408's why).
  final Set<LayerKind> kinds;

  /// The rows the rail currently DISPLAYS (filter-passing, non-camera) —
  /// the master opacity bar's target set (R4 #6). Null disables the bar.
  final Set<LayerId> Function()? displayedLayerIds;

  /// The master bar's resting value: the LAST value committed through the
  /// bar (UI-R6 #2) — not a live average of the rows.
  final double displayedOpacity;

  /// Whether every displayed drawing layer is currently ghosting (the
  /// onion legend's engaged state, UI-R17 #5).
  final bool displayedOnionSkinOn;

  /// Whether the visibility SOLO MODE is on (eye legend state color +
  /// flyout check).
  final bool visibilitySoloEnabled;

  /// Whether any layer's lanes are expanded — the lane-column header
  /// toggle folds/unfolds ALL layers based on this (R3 feedback #5).
  final bool anyLanesExpanded;

  /// The heading as a button, where a host hands one in.
  final LegendHeadingButton? heading;

  /// Grid-provided lane sweeps (the grid owns lane expansion knowledge).
  final VoidCallback? onCollapseAllLanes;
  final VoidCallback? onExpandAllLanes;

  /// What the header shows and what its flyouts read when they open — its
  /// ~15 tooltip and flyout cells are built again only when one of these
  /// moves, on every grid that stands one up.
  ///
  /// ↩️(UI-R7 #1) the timeline gated it on a token of its own and the
  /// storyboard and the x-sheet built it again on every build; the one
  /// keep is the header's now (I-57, 10-14). The words are the program
  /// language's, read at build.
  ///
  /// ⛔Two kinds of slot outlive their mutants (10-14), kept because every
  /// fact the header shows is here, as a row's are
  /// ([LayerControlsRowFacts]): the legend's shape — its verbs are its
  /// host's, the same for the panel's life; and each metric alone — a text
  /// scale moves the three together (the controls width is the columns' sum
  /// on the rail, the row height on the sheet). ↩️The language was a third,
  /// said to ride the theme; it is every keep's fact now ([keptWhileSame]).
  @override
  Object? get facts => (
    metrics.layerControlsWidth,
    metrics.layerRowHeight,
    metrics.railColumns,
    axis,
    railExtent,
    optionalColumns,
    legend?.shape,
    sections.facts,
    rowFilter,
    marksInUse,
    BySet(kinds),
    visibilitySoloEnabled,
    anyLanesExpanded,
    displayedLayerIds != null,
    displayedOpacity,
    displayedOnionSkinOn,
    onCollapseAllLanes != null,
    onExpandAllLanes != null,
    heading?.label,
    heading?.tooltip,
    heading?.steps?.ways,
  );

  /// The legend's menus — this header's flyouts and, published by the panel
  /// that built this header, what a key presses one of (I-40). ONE place
  /// makes them from this header's own fields, so the rows a key presses
  /// are the rows this header shows.
  TimelineLegendMenus get menus => TimelineLegendMenus(
    legend: legend,
    sections: sections,
    rowFilter: rowFilter,
    marksInUse: marksInUse,
    kinds: kinds,
    visibilitySoloEnabled: visibilitySoloEnabled,
    displayedLayerIds: displayedLayerIds,
    displayedOnionSkinOn: displayedOnionSkinOn,
  );

  // R9 #22: the cell no longer carries its own width — the rail's shared
  // column skeleton sizes it, so a legend icon cannot drift off the
  // column it labels (its kind cell used to be 18 against the rows' 22).
  //
  // A cell is a RAIL PLATE BUTTON (I-57 ①, the rows' mark and take): the
  // legend is a plate on the rail, opaque, so the [InkWell] each cell wore
  // drew its ink on the Material UNDER it, unseen — and with its tooltip it
  // was ~35 elements a cell, ten of them a legend, mounted anew whenever a
  // frame panel is shown again (frame-panels-build-in-one-frame, 10-24).
  Widget _cell({
    required String keyValue,
    required String tooltip,
    required Widget child,
    LegendFlyout? entriesBuilder,
  }) {
    final content = Center(child: child);
    // The key stays on the cell whether or not it can open a flyout —
    // it's the column's stable address (legend alignment tests).
    final key = ValueKey<String>(keyValue);
    if (entriesBuilder == null) {
      return RailPlateButton(
        key: key,
        name: keyValue,
        tooltip: tooltip,
        onPressed: null,
        child: content,
      );
    }
    return RailFlyoutTrigger(
      key: key,
      name: keyValue,
      tooltip: tooltip,
      entriesBuilder: entriesBuilder,
      child: content,
    );
  }

  Widget _buildSectionBand(
    TimelineLegendMenus menus,
    ColorScheme colorScheme,
  ) {
    return _cell(
      keyValue: 'legend-sections',
      tooltip: AppText.strings.tlSections,
      entriesBuilder: menus.sectionsFlyout,
      child: Icon(
        Icons.view_agenda_outlined,
        size: 13,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget? _buildLaneToggle(Color restColor) {
    // The lane column's header: fold/unfold EVERY layer's lanes in one tap
    // (R3 feedback #5). The toggle has ONE handler, named once.
    final onToggle = anyLanesExpanded ? onCollapseAllLanes : onExpandAllLanes;
    return onExpandAllLanes != null && onCollapseAllLanes != null
        ? RailPlateButton(
            key: const ValueKey<String>('legend-lanes-toggle'),
            name: 'legend-lanes-toggle',
            // ↩️Written in English here, in every language, until I-40's
            // round on the legend found it (10-09).
            tooltip: anyLanesExpanded
                ? AppText.strings.tlCollapseAllLayers
                : AppText.strings.tlExpandAllLayers,
            onPressed: onToggle,
            child: Center(
              child: Icon(
                anyLanesExpanded ? Icons.unfold_less : Icons.unfold_more,
                size: 13,
                color: restColor,
              ),
            ),
          )
        : null;
  }

  Widget _buildTimesheet(TimelineLegendMenus menus, Color restColor) {
    return _cell(
      keyValue: 'legend-sheet',
      tooltip: AppText.strings.tlColTimesheet,
      entriesBuilder: menus.sheet,
      child: _legendIcon(
        DrawnIcons.timesheet,
        restColor: restColor,
        engaged: rowFilter.onTimesheetOnly,
      ),
    );
  }

  /// The label pair's column: the colour label's icon over the colour
  /// label, and the take's over the take — the rows' pair
  /// ([LayerMarkChip]), cell for cell.
  ///
  /// 🗣️take-legend-button (유저 2026-11-04): the take's half was held empty
  /// until the take had a solo of its own ([TimelineLegendMenus.take]).
  ///
  /// 🚨F-409 (유저 2026-10-19): 「레전드의 왼쪽 버튼(섹션버튼,색라벨버튼)이랑
  /// 밑의 색라벨이랑 테이크등의 위치가 어긋나서 행/열 구조란 느낌이 안듬」.
  /// ↩️The icon stood in the middle of the pair's slot, on the line between
  /// the two plates under it.
  Widget _buildMark(TimelineLegendMenus menus, Color restColor) {
    final markCell = _cell(
      keyValue: 'legend-mark',
      tooltip: AppText.strings.tlColMark,
      entriesBuilder: menus.mark,
      child: _legendIcon(
        Icons.label_outline,
        restColor: restColor,
        engaged: rowFilter.markColors.isNotEmpty,
      ),
    );
    final takeCell = _cell(
      keyValue: 'legend-take',
      tooltip: AppText.strings.tlColTake,
      entriesBuilder: menus.take,
      child: _legendIcon(
        Icons.looks_one_outlined,
        restColor: restColor,
        engaged: rowFilter.takes.isNotEmpty,
      ),
    );
    return Flex(
      direction: axis,
      children: [
        alongBox(axis, layerMarkSlotWidth, child: markCell),
        alongBox(axis, layerTakeSlotWidth, child: takeCell),
      ],
    );
  }

  Widget _buildTypeButton(TimelineLegendMenus menus, Color restColor) {
    return _cell(
      keyValue: 'legend-kind',
      tooltip: AppText.strings.tlColLayerKind,
      entriesBuilder: menus.kind,
      child: _legendIcon(
        Icons.interests_outlined,
        restColor: restColor,
        engaged: rowFilter.kinds.isNotEmpty,
      ),
    );
  }

  Widget _buildClip(TimelineLegendMenus menus, Color restColor) {
    return _cell(
      keyValue: 'legend-clip',
      tooltip: AppText.strings.tlColClip,
      entriesBuilder: menus.clip,
      child: _legendIcon(
        Icons.vertical_align_bottom,
        restColor: restColor,
        engaged: rowFilter.clippedOnly,
      ),
    );
  }

  Widget _buildMatte(TimelineLegendMenus menus, Color restColor) {
    return _cell(
      keyValue: 'legend-matte',
      tooltip: AppText.strings.tlColMatte,
      entriesBuilder: menus.matte,
      child: _legendIcon(
        layerMatteIcon,
        restColor: restColor,
        engaged: rowFilter.mattedOnly,
      ),
    );
  }

  Widget _buildFx(TimelineLegendMenus menus, Color restColor) {
    return _cell(
      keyValue: 'legend-fx',
      tooltip: AppText.strings.tlColFx,
      entriesBuilder: menus.fx,
      // The drawing the row switches wear.
      child: _legendIcon(
        DrawnIcons.effects,
        restColor: restColor,
        engaged: rowFilter.fxOnly,
      ),
    );
  }

  Widget? _buildOnion(
    TimelineLegendMenus menus,
    bool hasOnion,
    Color restColor,
  ) {
    return !hasOnion
        ? null
        : _cell(
            keyValue: 'legend-onion',
            tooltip: AppText.strings.tlColOnionSkin,
            entriesBuilder: menus.onion,
            // The drawing the row switches wear.
            child: _legendIcon(
              DrawnIcons.onionSkin,
              restColor: restColor,
              engaged: displayedOnionSkinOn,
            ),
          );
  }

  Widget _buildVisibility(TimelineLegendMenus menus, Color restColor) {
    return _cell(
      keyValue: 'legend-eye',
      tooltip: AppText.strings.tlColVisibility,
      entriesBuilder: menus.visibility,
      child: _legendIcon(
        Icons.visibility_outlined,
        restColor: restColor,
        engaged: visibilitySoloEnabled,
      ),
    );
  }

  /// The opacity column's heading — the master bar's resting text, and the
  /// heading where there is no bar.
  ///
  /// OPAC → OP (F-409, 유저 2026-10-19: 「100이라는 숫자가 딱 들어갈 정도면 됨.
  /// 레전드도 그로인해 OPAC라는 글자가 OPA나 OP로 되도됨」): the bar is as wide
  /// as 「100」, and of the two offered OP is the one that fits it.
  static const String _opacityHeading = 'OP';

  Widget _buildOpacity(
    BuildContext context,
    LayerLegendCallbacks? legend,
    ColorScheme colorScheme,
  ) {
    return legend != null && displayedLayerIds != null
        ? AppTooltip(
            message: AppText.strings.tlAllDisplayedOpacity,
            child: FieldSlider.opacity(
              key: const ValueKey<String>('legend-opacity'),
              axis: axis,
              value: displayedOpacity.clamp(0.0, 1.0).toDouble(),
              // The COLUMN's name while it rests, its number while it is
              // dragged (R4 #6) — the one bar whose resting text is not
              // its value.
              restingText: _opacityHeading,
              height: 18 + FieldSlider.growthIn(context),
              restingAccent: colorScheme.onSurfaceVariant.withValues(
                alpha: 0.45,
              ),
              onChanged: (value) =>
                  legend.onPreviewLayersOpacity(displayedLayerIds!(), value),
              onChangeEnd: (value) =>
                  legend.onCommitLayersOpacity(displayedLayerIds!(), value),
            ),
          )
        : _cell(
            keyValue: 'legend-opacity',
            tooltip: AppText.strings.tlColOpacity,
            child: _columnHeading(_opacityHeading, colorScheme, axis),
          );
  }

  Widget? _buildBlend(
    TimelineLegendMenus menus,
    bool hasBlend,
    ColorScheme colorScheme,
  ) {
    return !hasBlend
        ? null
        : _cell(
            keyValue: 'legend-blend',
            tooltip: AppText.strings.tlColBlendMode,
            entriesBuilder: menus.blend,
            child: _columnHeading('BLND', colorScheme, axis),
          );
  }

  /// Legend icons read like the row toggles now (R3 feedback #2): GRAY at
  /// rest, ACCENT while their column's display-solo/state is engaged.
  Widget _legendIcon(
    IconData icon, {
    required Color restColor,
    bool engaged = false,
  }) => Icon(
    iconWhileOn(icon, on: engaged),
    size: 13,
    color: engaged ? AppColors.accent : restColor,
  );

  @override
  Widget buildKept(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final legend = this.legend;
    final menus = this.menus;

    final restColor = colorScheme.onSurfaceVariant;

    final isVertical = axis == Axis.vertical;
    final optional = optionalColumns;

    // The legend spans the rail: the rail's extent along its own axis, one
    // row across it. Stood up, the two swap — and across it is the sheet's
    // `layerControlsWidth`, which there means its frame-number rail.
    final railExtent = this.railExtent ?? metrics.layerControlsWidth;
    final crossExtent = isVertical
        ? metrics.layerControlsWidth
        : metrics.layerRowHeight;

    final box = sizeAlong(axis, along: railExtent, across: crossExtent);
    return Container(
      width: box.width,
      height: box.height,
      decoration: BoxDecoration(
        // A PLATE on the rail, not a chrome surface: the rows below carry the
        // same border ink, so with one chrome fill the legend became a layer
        // row byte for byte and the eye lost the top of the rail.
        color: AppColors.washUp,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      // 🚨A SHEET ON THE PLATE ([LiveSheet], as a panel header's): what its
      // headings light is laid on it, over the plate, and the dock keeps its
      // image (card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-
      // again, 2026-11-24). ↩️Each heading painted its hover in its own
      // picture.
      // The legend is laid out WHOLE, always. Cutting it to a short panel
      // is the rail window's job, and it cuts the rows beside it at the
      // same line — which is exactly what the two mechanisms this replaces
      // could not promise (R6a clipped the legend while scaling the
      // headers, and below 494px they parted visibly).
      child: LiveSheet(
        child: Flex(
          direction: axis,
          children: [
            Expanded(
              child: Padding(
                // The rail's trailing breathing room. Stood up there is none
                // to give: the sheet's header block is sized to exactly this
                // list of slots, so any padding is that much overflow.
                padding: isVertical
                    ? EdgeInsets.zero
                    : const EdgeInsets.only(right: layerRailEndPadding),
                child: Flex(
                  direction: axis,
                  children: [
                    // The rows' own column skeleton, so every legend icon
                    // sits over the column it names (R9 #22). The sections
                    // cell rides the reserved band slot (UI-R5/R6 #5).
                    ...layerRailLeadingCells(
                      axis: axis,
                      // Over the rows' inline section band (UI-R5/R6 #5):
                      // the sections flyout.
                      sectionBand: _buildSectionBand(menus, colorScheme),
                      laneToggle: _buildLaneToggle(restColor),
                      timesheet: _buildTimesheet(menus, restColor),
                      mark: _buildMark(menus, restColor),
                      // Kind-solo flyout over the rows' TYPE BUTTON column
                      // (R4 #8): solo one layer TYPE like the mark colors.
                      typeButton: _buildTypeButton(menus, restColor),
                    ),
                    Expanded(
                      child: _legendHeading(
                        context,
                        isVertical: isVertical,
                        heading: heading,
                        rowHeight: metrics.layerRowHeight,
                        ink: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    ...layerRailTrailingCells(
                      axis: axis,
                      columns: metrics.railColumns,
                      optionalColumns: optional,

                      clip: _buildClip(menus, restColor),
                      matte: _buildMatte(menus, restColor),
                      fx: _buildFx(menus, restColor),
                      // Onion legend (UI-R17 #5): bulk apply/clear over the
                      // displayed layers + the panel reveal. A host that
                      // carries no onion column skips the CELL so its row
                      // columns stay aligned.
                      //
                      // The HEADING follows the COLUMN, and only the flyout
                      // follows the callbacks. It used to be the other way
                      // round, which is why the x-sheet — whose rows carry
                      // onion but which passed no legend bulk commands then —
                      // reserved the slot and left it blank: the one column
                      // on that surface with no heading over it.
                      onion: _buildOnion(menus, optional.onion, restColor),
                      visibility: _buildVisibility(menus, restColor),
                      // MASTER opacity bar (R4 #6): drags every DISPLAYED
                      // row's opacity (filter-passing — solo a color/kind
                      // first to scope it). Gray at rest on the LAST
                      // committed value (UI-R6 #2); accent + live % while
                      // adjusting; preview per move, ONE write on release.
                      // ↩️Stood up, the bar stood down (R10 R6, 08-01): a
                      // 28px-wide column was no slider, and a rotated one
                      // lost the arena. A bar runs down a column now, as the
                      // x-sheet's own rows' bars do ([FieldSlider.axis]), and
                      // the corner opens what the rail's header opens
                      // (F-408 ②).
                      opacity: _buildOpacity(context, legend, colorScheme),
                      // R27 #6: the BLEND column header — one pick applies
                      // the mode to every displayed compositing row, the
                      // master opacity bar's logic in a flyout. A host that
                      // does not carry the column skips it, so its row
                      // columns stay aligned (the onion precedent).
                      //
                      // Heading follows the COLUMN, flyout follows the bulk
                      // callback — see the onion cell above.
                      blend: _buildBlend(menus, optional.blend, colorScheme),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A column's short heading, written the way its rail runs.
  ///
  /// R5 #1: on the sheet these were the last two labels still lying down.
  /// Every other piece of text in that column stands up — the row names,
  /// the section band's ACTION/SE/CAM, the lane names — so OPAC and BLND
  /// were the only place left where reading the sheet meant tilting your
  /// head. The letters stand and the word runs down the column.
  ///
  /// `letterSpacing` goes with the turn: it is a HORIZONTAL notion and the
  /// vertical renderer zeroes it anyway (the leading comes from the cell
  /// extent), so carrying it across would only say something untrue.
  static Widget _columnHeading(
    String label,
    ColorScheme colorScheme,
    Axis axis,
  ) {
    final style = TextStyle(
      fontSize: 8.5,
      fontWeight: FontWeight.w600,
      color: colorScheme.onSurfaceVariant,
    );
    return axis == Axis.horizontal
        ? Text(label, style: style.copyWith(letterSpacing: 0.6))
        : ClipRect(
            child: VerticalWritingText(
              text: label,
              latinForm: VerticalLatinForm.upright,
              style: style,
            ),
          );
  }
}
