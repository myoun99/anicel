import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart';
import '../../models/brush_blend_mode.dart';
import '../canvas/canvas_capsule.dart';
import '../shortcuts/editor_action_registry.dart' show blendModeActionId;
import '../sliced_value_listenable_builder.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../timeline/axis_turn.dart' show alongBox, sizedAlong;
import '../widgets/field_slider.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/strip_group_rule.dart';
import '../widgets/value_hands.dart' show ValuePencil;
import 'brush_bar.dart';
import 'brush_bar_place.dart';
import 'brush_tool_state.dart';

/// How long the size bar and the opacity bar each stand — their width
/// lying, their height stood.
typedef BrushBarWidths = ({double size, double opacity});

/// The size bar and the opacity bar, as one place lays them.
typedef BrushBars = ({FieldSlider size, FieldSlider opacity});

/// The pill's links from each bar to the readout its number stands in
/// ([FieldSliderReadout]).
typedef BrushBarReadouts = ({
  FieldSliderReadout size,
  FieldSliderReadout opacity,
});

/// How a bar stands where it is laid: what its key begins with there, the
/// way it runs, whether it writes its name, its thickness, its readout
/// where its number stands above it, and how far its ± run where that is
/// past its thickness ([FieldSlider.stepsRun]).
typedef _BarStand = ({
  String place,
  Axis axis,
  bool named,
  double thickness,
  FieldSliderReadout? readout,
  double? stepsRun,
});

/// What the bars show of the state ([BrushValueBars.build]).
typedef _BarsSlice = (bool, bool, double, double);

/// Where the brush's values stand, and so how they are laid.
enum BrushValuesLayout {
  /// The top strip: the two bars side by side, lying.
  strip,

  /// The strip's group button's popover: one bar over the other, lying.
  popover,

  /// The canvas's brush pill (I-34): one column, each bar stood up with its
  /// number alone — right above it, in its readout (I-135) — and its ±
  /// under it.
  pill;

  /// Whether the bars stand.
  bool get stood => this == pill;

  /// The way the bars run.
  Axis get axis => stood ? Axis.vertical : Axis.horizontal;

  /// What the bars' keys begin with — the strip's own for the two places
  /// that are the strip's.
  String get _keyPrefix => stood ? 'brush-pill' : 'top-strip';

  /// A bar [thickness] across as this place lays it.
  _BarStand _stand(
    double thickness, {
    FieldSliderReadout? readout,
    double? stepsRun,
  }) => (
    place: _keyPrefix,
    axis: axis,
    // 🗣️I-34 (유저 2026-10-18): 「숫자만으로 하자」 — the pill's bars.
    named: !stood,
    thickness: thickness,
    readout: readout,
    stepsRun: stepsRun,
  );
}

/// The size and the opacity.
///
/// Bars rather than value buttons: these are set WHILE drawing, against a
/// test mark on the canvas, and an anchored popover closes on the first
/// pointer-down outside it (R27 #5) — a button would force open-adjust-
/// close-draw every time. [FieldSlider] already puts the name and the
/// number inside the track, so one 140px run says everything.
///
/// 🗣️유저 2026-12-24 (the-response-curve-moves-into-the-brush-settings-Q1
/// 「그림대로」): the values alone. ↩️Each had its pressure curve's button
/// after it, on the reasoning that a curve belongs beside the value it
/// shapes; the size and the opacity have a row in the brush settings too
/// now, and the curves stand there, at the ends of those rows, with every
/// other setting's.
///
/// Its own listener: a size drag must not rebuild the popover buttons or
/// re-read the project name beside them.
///
/// ↩️It was the top strip's own until the canvas's pill took the same
/// bars (I-34, 2026-10-18): ONE group of bars for every place they stand,
/// laid as the place asks ([layout]).
class BrushValueBars extends StatelessWidget {
  const BrushValueBars({
    super.key,
    required this.brushTool,
    required this.widths,
    this.layout = BrushValuesLayout.strip,
    this.readouts,
  }) : assert(
         (readouts != null) == (layout == BrushValuesLayout.pill),
         'the pill\'s bars, and only they, write their numbers in readouts',
       );

  final ValueNotifier<BrushToolState> brushTool;

  /// How long the two bars stand — [full] where the strip has room; the
  /// pill's one length for both ([pillTrackIn] and the ± under it).
  final BrushBarWidths widths;

  /// Side by side in the strip; one over the other in the group's popover;
  /// stood, one over the other, in the canvas's pill.
  final BrushValuesLayout layout;

  /// The pill's links to the readouts its bars' numbers stand in
  /// ([BrushValuesPill]); null in the strip and its popover, whose bars
  /// write their own.
  final BrushBarReadouts? readouts;

  /// A bar at its full width — its track as it was at 140 and its pencil
  /// after it ([ValuePencil.reach]), so a bar that took its pencil writes
  /// in the room it always had (at twice the OS text its widest number
  /// ran past its track without it).
  static const double fullBar = 140 + ValuePencil.reach;
  static const BrushBarWidths full = (size: fullBar, opacity: fullBar);

  /// A lying bar's thickness — the strip's and its popover's.
  static const double barHeight = 42;
  static const double gap = 4;

  /// Between two lines laid one over the other — the popover's.
  static const double lineGap = 6;

  /// Between a stood bar and its number over it, as I-135-Q1's sheet drew
  /// it.
  static const double _readoutGap = 2;

  /// A stood bar's thickness at 1× — the pill's, and every part of it but
  /// the ± under the bars is as wide.
  ///
  /// 🗣️유저 2026-10-18 (I-34): 「크기나 압력이나 다른 버튼이나 알약에
  /// 맞출수있어? 슬라이더는 특히 표준 버튼정도가 슬림하고 적당한거같은데」 —
  /// as slim as the x-sheet's blend chip stood up (its 「표준」), which is 20.
  static const double _stoodThickness = 20;

  /// [_stoodThickness] as it is shown: grown with the OS text, as a bar's
  /// one line is ([FieldSlider.growthIn]).
  static double stoodThicknessIn(BuildContext context) =>
      _stoodThickness + FieldSlider.growthIn(context);

  /// The size bar as a row of the tool settings holds it: its name in the
  /// row, a grid's bar ([FieldSlider.cell]). Whoever lays one listens for
  /// the rack its ± step through, as [build] does.
  static FieldSlider sizeCell({
    required double value,
    required ValueChanged<double> onChanged,
  }) => _sizeBar(
    (
      place: 'tool-settings',
      axis: Axis.horizontal,
      named: false,
      thickness: FieldSlider.defaultHeight,
      readout: null,
      stepsRun: null,
    ),
    value: value,
    onChanged: onChanged,
  );

  /// How long the pill's column of bars runs, each bar [length]: its number
  /// over it, and itself.
  static double stoodRunIn(BuildContext context, double length) =>
      2 * (readoutSizesIn(context).height + _readoutGap + length) + gap;

  /// The size bar as [stand] lays it — the one a place shows, and the one
  /// its measures read.
  static FieldSlider _sizeBar(
    _BarStand stand, {
    required double value,
    required ValueChanged<double>? onChanged,
  }) => FieldSlider(
    key: ValueKey<String>('${stand.place}-size-bar'),
    label: AppText.strings.brSize,
    value: value,
    min: BrushToolState.minSize,
    max: BrushToolState.maxSize,
    // Equal travel multiplies the value, so the left half covers the small
    // sizes where a pixel matters.
    scale: FieldSliderScale.exponential,
    // F-325 (유저 2026-10-09): the +/− and the wheel step through the tool
    // size panel's rack, as it is — as the user has it now (I-170), which
    // is why [build] listens for it.
    stops: AppInput.settings.value.toolSizes,
    stopsFollow: AppText.strings.stepsFollowToolSizes,
    // 🗣️I-125-Q1 (유저 2026-10-23): in the pill, 「px는 필요없어보임」 — and
    // its readout over it writes 「20.0」 (I-135).
    unit: stand.axis == Axis.vertical ? '' : ' px',
    height: stand.thickness,
    axis: stand.axis,
    nameInside: stand.named,
    readout: stand.readout,
    stepsRun: stand.stepsRun,
    onChanged: onChanged,
  );

  /// The opacity bar as [stand] lays it — as [_sizeBar]. In the pill its
  /// number stands alone, no % (F-460, 유저 2026-10-23: 「불투명도는 %
  /// 없앰」 — ↩️I-125-Q1 had kept it, 「%는 괜찮은데」).
  static FieldSlider _opacityBar(
    _BarStand stand, {
    required double value,
    required ValueChanged<double>? onChanged,
  }) => FieldSlider.opacity(
    key: ValueKey<String>('${stand.place}-opacity-bar'),
    label: AppText.strings.brOpacity,
    value: value,
    height: stand.thickness,
    axis: stand.axis,
    nameInside: stand.named,
    readout: stand.readout,
    stepsRun: stand.stepsRun,
    onChanged: onChanged,
  );

  /// The two bars as [layout] writes them, at the ends of their ranges —
  /// what the measures below read, and the hold ([heldSize]).
  static BrushBars _measured(BrushValuesLayout layout, double thickness) {
    final stand = layout._stand(thickness);
    return (
      size: _sizeBar(stand, value: BrushToolState.maxSize, onChanged: null),
      opacity: _opacityBar(stand, value: 1, onChanged: null),
    );
  }

  /// [size] as the size bar holds it ([FieldSlider.held]) — for the hand
  /// that sets the size with no bar under it, the canvas's size drag:
  /// 「슬라이더를 전부 그렇게」 (F-488) — the size it sets is one the bar
  /// writes.
  static double heldSize(double size) =>
      _measured(BrushValuesLayout.strip, barHeight).size.held(size);

  /// Where one step [direction] (+1 up, −1 down) from [size] lands on the
  /// size bar — its ±, for the hand that steps the size with no bar under
  /// it, the keys (I-149). Null past the rack's ends.
  static double? steppedSize(double size, int direction) => _measured(
    BrushValuesLayout.strip,
    barHeight,
  ).size.stepFrom(size, direction, fine: false);

  /// The narrowest each bar goes: where it still writes its name and its
  /// widest number whole ([FieldSlider.narrowestIn]).
  ///
  /// Each its OWN: the answer's words are 「이름과 숫자가 막대 안에 들어가는
  /// 최소 폭」, and the two bars do not write the same words.
  ///
  /// Never past [fullBar]: where the writing asks for more than the full
  /// bar (a long name under a large OS text size) there is nothing to
  /// narrow, and the bar cuts its name short at 140 as it always has.
  static BrushBarWidths narrowestIn(BuildContext context) {
    double of(FieldSlider bar) =>
        math.min(fullBar, bar.narrowestIn(context));
    final bars = _measured(BrushValuesLayout.strip, barHeight);
    return (size: of(bars.size), opacity: of(bars.opacity));
  }

  /// The pill's bars' one TRACK: as long as the longer of the two's widest
  /// number would stand in it, a glyph to a cell
  /// ([FieldSlider.standingRunIn]) — so the two stand alike. Their ± stand
  /// under it ([FieldSlider.readoutHandsReach]).
  ///
  /// 🗣️I-34 (유저 2026-10-18): 「크기랑 불투명도 막대길이 다른거
  /// 신경쓰이니 길이는 통일하는방향. 그리고 가로길이 좀 더 슬림하게
  /// 할수있나? 최대한 슬림했으면」.
  ///
  /// ↩️The numbers stood IN the tracks (I-125 → F-460) until they stepped
  /// out of them (I-135) — beside them in bubbles for a day, then above
  /// them; the tracks kept the length the numbers had given them, as
  /// I-135-Q1's sheet drew them and the user took it (「a로가자」).
  static double pillTrackIn(BuildContext context) {
    final bars = _measured(BrushValuesLayout.pill, stoodThicknessIn(context));
    return math
        .max(
          bars.size.standingRunIn(context),
          bars.opacity.standingRunIn(context),
        )
        .ceilToDouble();
  }

  /// The pill's readouts' one box and their letters, read off both bars
  /// ([FieldSliderReadoutSizes.of]) — 「불투명도도 그 고정크기로 통일」
  /// (I-135), 「불투명도도 규칙은 통일」 (F-493).
  static FieldSliderReadoutSizes readoutSizesIn(BuildContext context) {
    final bars = _measured(BrushValuesLayout.pill, stoodThicknessIn(context));
    return FieldSliderReadoutSizes.of(context, [bars.size, bars.opacity]);
  }

  /// What the bars show of [state] — a drag elsewhere, or a colour, moves
  /// none of them ([build]).
  static _BarsSlice _sliceOf(BrushToolState state) => (
    state.supports(ToolParameter.size),
    state.supports(ToolParameter.opacity),
    BrushToolState.clampSize(state.activeSize),
    BrushToolState.clampOpacity(state.activeOpacity),
  );

  /// The two bars as this place lays them from [state] — the ones it
  /// shows, and the ones the pill's readouts read their numbers off.
  ///
  /// ⛔Every write reads the notifier when it happens, never [state] — a
  /// field outside the slice may have moved since it was built.
  BrushBars _barsFor(BuildContext context, BrushToolState state) {
    final thickness = layout.stood ? stoodThicknessIn(context) : barHeight;
    final stepsRun = layout.stood ? BrushValuesPill.stepsRunIn(context) : null;
    return (
      size: _sizeBar(
        layout._stand(thickness, readout: readouts?.size, stepsRun: stepsRun),
        // The ACTIVE tool's size, as the bar beside it is the active
        // tool's opacity: the shape tool's plain line keeps its own.
        value: BrushToolState.clampSize(state.activeSize),
        onChanged: state.supports(ToolParameter.size)
            ? (value) =>
                  brushTool.value = brushTool.value.withActiveSize(value)
            : null,
      ),
      opacity: _opacityBar(
        layout._stand(
          thickness,
          readout: readouts?.opacity,
          stepsRun: stepsRun,
        ),
        // TP1: the ACTIVE tool's opacity — the fill and the stamp keep
        // their own, so this bar stops being the brush's alone (유저: 툴마다
        // 기억하게해서 필 툴도 불투명도 설정하면 그걸로 채워지게).
        value: BrushToolState.clampOpacity(state.activeOpacity),
        onChanged: state.supports(ToolParameter.opacity)
            ? (value) =>
                  brushTool.value = brushTool.value.withActiveOpacity(value)
            : null,
      ),
    );
  }

  /// The two bars' widths where [room] is what they may take between them:
  /// [full] where there is room; where there is not, each gives up the same
  /// share of what it can spare, so both reach their [narrowest] together;
  /// and null where even those do not fit.
  ///
  /// In whole pixels, rounded down — a bar's edge stays on the grid, and
  /// the two never take more than [room]. (The pixel that rounding can take
  /// from a bar at its narrowest comes out of the breath between its name
  /// and its number, never out of either.)
  static BrushBarWidths? widthsIn(double room, BrushBarWidths narrowest) {
    final short = fullBar * 2 - room;
    if (short <= 0) {
      return full;
    }
    final spare = fullBar * 2 - narrowest.size - narrowest.opacity;
    if (short > spare) {
      return null;
    }
    final share = short / spare;
    double narrowed(double least) =>
        (fullBar - (fullBar - least) * share).floorToDouble();
    return (
      size: narrowed(narrowest.size),
      opacity: narrowed(narrowest.opacity),
    );
  }

  /// The bars, built again when the rack changes: a size put on it or taken
  /// off it (I-170) is the size bar's next step ([_sizeBar]), and nothing
  /// else in the input settings moves them — a copy that leaves the rack
  /// alone hands on the same list.
  @override
  Widget build(BuildContext context) =>
      SlicedValueListenableBuilder<AppInputSettings, List<double>>(
        valueListenable: AppInput.settings,
        slice: (settings) => settings.toolSizes,
        builder: (context, _) => _onTheTool(context),
      );

  Widget _onTheTool(BuildContext context) {
    // 🚨Sliced to what the bars SHOW (2026-09-26): the whole state moved them
    // on every colour-wheel frame and every other bar's drag, rebuilt for
    // news neither of them draws.
    // ⛔Every write reads the notifier when it happens, never the builder's
    // state — a field outside the slice may have moved since it was built.
    return SlicedValueListenableBuilder<BrushToolState, _BarsSlice>(
      valueListenable: brushTool,
      slice: _sliceOf,
      builder: (context, state) {
        // TP2: one group, and each member is DIMMED rather than hidden when
        // the armed tool has no use for it (유저: 뭐가 적용되고 뭐가
        // 적용안되는지 몰라할거같으니까 … 적용안되는툴이나 모드면
        // 비활성화시키도록). The table lives on the state — see
        // [BrushToolState.supports] — so the strip cannot disagree with the
        // commit about what a tool reads.
        //
        // Dimmed, never removed: a control that comes and goes is one you
        // have to look for, and the layout would jump every tool switch.
        Widget placed(double length, FieldSlider bar) => sizedAlong(
          layout.axis,
          along: length,
          across: bar.reachAcross,
          child: bar,
        );
        final bars = _barsFor(context, state);
        final sizes = readouts == null ? null : readoutSizesIn(context);
        final step = alongBox(layout.axis, gap);
        final sizeLine = [
          ..._readoutOver('size', bars.size, sizes),
          placed(widths.size, bars.size),
        ];
        final opacityLine = [
          ..._readoutOver('opacity', bars.opacity, sizes),
          placed(widths.opacity, bars.opacity),
        ];
        return switch (layout) {
          BrushValuesLayout.strip => Row(
            mainAxisSize: MainAxisSize.min,
            children: [...sizeLine, step, ...opacityLine],
          ),
          BrushValuesLayout.popover => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: sizeLine),
              const SizedBox(height: lineGap),
              Row(mainAxisSize: MainAxisSize.min, children: opacityLine),
            ],
          ),
          // Every part centred across the pill (유저 2026-10-18: 「넘치더라도
          // 알약에서 가로로 중앙정렬이도록」).
          BrushValuesLayout.pill => Column(
            mainAxisSize: MainAxisSize.min,
            children: [...sizeLine, step, ...opacityLine],
          ),
        };
      },
    );
  }

  /// [bar]'s number right above it, in its readout, and the room between
  /// them — where [bar] has one, the pill's (I-135: 「그냥 해당하는 막대
  /// 슬라이더 위에 이 텍스트 두자」); nothing where a bar writes its own.
  ///
  /// [sizes] are the pill's readouts' ([readoutSizesIn]), measured once for
  /// both.
  List<Widget> _readoutOver(
    String name,
    FieldSlider bar,
    FieldSliderReadoutSizes? sizes,
  ) => [
    if (bar.readout != null && sizes != null) ...[
      FieldSliderValueReadout(
        keyValue: '${layout._keyPrefix}-$name-readout',
        bar: bar,
        sizes: sizes,
      ),
      alongBox(layout.axis, _readoutGap),
    ],
  ];
}

/// The blend mode and its lock — at the strip's left-most right-group
/// slot, and at the head of the canvas's pill.
///
/// The BRUSH BLEND dropdown (BB-2) moved here whole from the tool settings
/// panel (유저 확정) — the PS/CSP vocabulary where the LABEL is the current
/// mode, plus the pin that keeps a brush on one blend. A named button beats
/// the icon popover the strip briefly wore: a blend you cannot read without
/// opening it is a blend you check by opening it.
///
/// It is one of the three settings a preset deliberately never carries
/// (R26 #10), which is what makes it belong out here with the hand's other
/// standing choices rather than inside a preset.
///
/// The width is FIXED (유저 확정): the label is the mode name, and letting
/// the button breathe with the text meant every blend change shoved the
/// bars beside it sideways. Long names ellipsize instead.
class BrushBlendModeControl extends StatelessWidget {
  const BrushBlendModeControl({
    super.key,
    required this.brushTool,
    this.axis = Axis.horizontal,
    this.length = buttonWidth,
    this.thickness,
  });

  final ValueNotifier<BrushToolState> brushTool;

  /// Which way it reads: lying in the strip; stood in the pill, its word
  /// down the vertical-writing table as the x-sheet's blend chip writes
  /// its own (I-34).
  final Axis axis;

  /// Its FIXED extent along [axis] — [buttonWidth] in the strip; the pill's
  /// bars' track there, so the chip is as long as what it heads.
  final double length;

  /// Its extent across, stood — the pill's parts' thickness. Null lying:
  /// the button's own height.
  final double? thickness;

  /// Wider than the label needs on average, so the common modes read whole
  /// and only the long ones are cut.
  static const double buttonWidth = 116;

  @override
  Widget build(BuildContext context) {
    final stood = axis == Axis.vertical;
    Widget fixed(Widget child) => SizedBox(
      width: stood ? thickness : length,
      height: stood ? length : null,
      child: child,
    );
    // Sliced to what the button SHOWS, like the bars beside it — and its
    // pick reads the notifier when it happens, never the builder's state:
    // it writes to whichever drawer the armed tool owns, and names no tool
    // (유저 확정: 블렌드모드 선택도 툴에 산다).
    return SlicedValueListenableBuilder<
      BrushToolState,
      (bool, BrushBlendMode)
    >(
      valueListenable: brushTool,
      slice: (state) => (state.blendIsAChoice, state.activeBlendMode),
      builder: (context, state) => fixed(
        BrushBlendModeButton(
          key: const ValueKey<String>('brush-tool-blend-menu-button'),
          // TP2: tools that composite nothing get the control DIMMED, not
          // an empty gap. It used to be shown for every one of them (a
          // dropdown answering a question nobody downstream asked), then
          // reserved as blank space — and blank space says nothing about
          // why. Dim says "this exists and does not apply here", which is
          // the question the user actually had: 뭐가 적용되고 뭐가
          // 적용안되는지. The eraser's stands dimmed on its one mode
          // ([BrushToolState.blendIsAChoice]).
          enabled: state.blendIsAChoice,
          mode: state.activeBlendMode,
          onPicked: (mode) =>
              brushTool.value = brushTool.value.withActiveBlendMode(mode),
          axis: axis,
          // Stood, the x-sheet's blend chip's room around its word — the
          // chip the pill is as slim as.
          padding: stood
              ? const EdgeInsets.symmetric(horizontal: 2, vertical: 3)
              : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        ),
      ),
    );
  }
}

/// The button that says a tool's blend and lists the ones it can be — the
/// strip's and the pill's ([BrushBlendModeControl]), and the tool settings'
/// row.
class BrushBlendModeButton extends StatelessWidget {
  const BrushBlendModeButton({
    super.key,
    required this.mode,
    required this.enabled,
    required this.onPicked,
    this.axis = Axis.horizontal,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  });

  final BrushBlendMode mode;

  /// Whether the mode is there to choose ([BrushToolState.blendIsAChoice]).
  final bool enabled;
  final ValueChanged<BrushBlendMode> onPicked;
  final Axis axis;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final language = AppText.settings.value.programLanguage;
    return PanelFlyoutButton(
      label: mode.labelFor(language),
      tooltip: AppText.strings.brBlendMode,
      enabled: enabled,
      axis: axis,
      padding: padding,
      // `expand` is what makes the box it stands in hold: the label becomes
      // Flexible inside it, so it ellipsizes rather than overflowing.
      expand: true,
      // ONE list for every tool that composites — TS8 유저 법:
      // 「블렌드모드가 존재한다면 다 공통이야. 지우개만 이레이저만
      // 남기는거고. 나머지는 이레이저 포함 다 있어.」 The stamp joining
      // `toolHasBlendMode` is all it took: the eraser's one mode is the
      // button dimmed on it, so this list needs no per-tool filter to obey
      // that law.
      entriesBuilder: () => BrushBlendMode.values.asFlyoutValueChoices(
        current: mode,
        // 🗣️I-31 made every mode an action (F1–F12); the row it is picked
        // from says so, as every button does (I-40).
        choiceOf: (candidate) => PanelFlyoutChoice(
          key: 'brush-tool-blend-${candidate.name}',
          label: candidate.labelFor(language),
          shortcuts: [blendModeActionId(candidate)],
        ),
        onPicked: onPicked,
      ),
    );
  }
}

/// The brush's values in one row, lying: its blend, a rule, its size and its
/// opacity, each bar with its curve after it — the top strip's, and the bar
/// lying on the canvas's top and bottom edges ([BrushValuesPill]).
class BrushValuesRow extends StatelessWidget {
  const BrushValuesRow({super.key, required this.brushTool, required this.bars});

  final ValueNotifier<BrushToolState> brushTool;
  final BrushBarWidths bars;

  /// Between the blend, the rule and the bars — the rule's own margin.
  static const double _gap = StripGroupRule.margin;

  /// Everything of the row that is not a bar.
  static const double fixedWidth =
      BrushBlendModeControl.buttonWidth +
      _gap +
      StripGroupRule.width +
      _gap +
      BrushValueBars.gap;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      // 유저 확정 order, left to right: blend + its lock, a rule, then
      // size and opacity, then the colour.
      // The rule is what makes the first two read as one group rather
      // than as a button that has wandered next to a slider.
      BrushBlendModeControl(brushTool: brushTool),
      const SizedBox(width: _gap),
      const StripGroupRule(),
      const SizedBox(width: _gap),
      BrushValueBars(brushTool: brushTool, widths: bars),
      // 컬러 창은 상단띠에서 오른쪽 서브띠 맨 위로 (유저 확정). It was
      // the one surface that opened DOWNWARD out of a strip; as a rail
      // group it opens sideways like everything else, and the swatch
      // goes with it — the rail button IS the pair now. 42px back.
    ],
  );
}

/// The brush's values on the canvas — its grip, its blend, its size and its
/// opacity, in one capsule at an edge of the canvas: a slim column stood on
/// the left and the right edge, the strip's row lying on the top and the
/// bottom one.
///
/// 🗣️I-34 (유저 2026-10-18): the place the brush's values stand by
/// default — 「그리고 기본값은 알약으로 두는걸 기본값으로」 — drawn and
/// taken as https://claude.ai/artifact/UKKCxHqAwhRAXgpK9b6twP. A capsule as
/// the view pill is, ringed and opaque, so what it covers is cover to the
/// canvas's framing. Its grip carries it anywhere along the edges and onto
/// the top strip ([BrushBarPlace]).
///
/// Stood, its bars' numbers stand right above them, each in its readout
/// (I-135, [FieldSliderValueReadout]), and the capsule is as wide as they
/// ask.
class BrushValuesPill extends StatefulWidget {
  const BrushValuesPill({
    super.key,
    required this.brushTool,
    required this.bar,
    this.stood = true,
  });

  final ValueNotifier<BrushToolState> brushTool;

  /// The bar its grip carries.
  final BrushBar bar;

  /// Whether it stands up, as on the left and the right edge.
  final bool stood;

  /// Its size stood and lying — known before it is laid out, for where it
  /// stands is ([BrushBarGround.rectOf]).
  static BrushBarSizes sizesIn(BuildContext context) => (
    stood: Size(widthIn(context), _stoodLengthIn(context)),
    lying: const Size(
      CanvasCapsule.barPillEnd * 2 +
          BrushBarGrip.run +
          _gripGap +
          BrushValuesRow.fixedWidth +
          BrushValueBars.fullBar * 2,
      BrushValueBars.barHeight + _ringRoom * 2,
    ),
  );

  /// How far in from the bar's start a hand on its grip holds it.
  static const double heldAt = CanvasCapsule.barPillEnd + BrushBarGrip.run / 2;

  static double _stoodLengthIn(BuildContext context) {
    final track = BrushValueBars.pillTrackIn(context);
    return CanvasCapsule.barPillEnd * 2 +
        BrushBarGrip.run +
        _gripGap +
        track +
        StripGroupRule.margin * 2 +
        StripGroupRule.width +
        BrushValueBars.stoodRunIn(context, track + FieldSlider.readoutHandsReach);
  }

  /// How wide the pill stands: its widest part, and the room inside it on
  /// each side — its parts' thickness and the view pill's room
  /// ([CanvasCapsule.barPillEnd]), or its readouts, which run wider, and
  /// the ring's pixel (I-135-Q1: 37 where it stood 28).
  static double widthIn(BuildContext context) => math.max(
    BrushValueBars.stoodThicknessIn(context) + CanvasCapsule.barPillEnd * 2,
    BrushValueBars.readoutSizesIn(context).width + _ringRoom * 2,
  );

  /// How far its bars' ± run: all of it, inside the ring's pixel.
  ///
  /// 🗣️F-528 (유저 2026-11-01): 「브러시 사이즈쪽 알약의 한걸음
  /// 올리기,내리기 버튼들. 너무 작으니 좌우 길이 알약 다 차지하도록 크기
  /// 키우기」. ↩️They ran the bar's 20, each cell 10 across.
  static double stepsRunIn(BuildContext context) =>
      widthIn(context) - _ringRoom * 2;

  /// The ring's pixel inside the capsule's edge ([CanvasCapsule]), which a
  /// readout as wide as the pill keeps clear of.
  static const double _ringRoom = 1;

  /// Between the grip and the blend.
  static const double _gripGap = 2;

  @override
  State<BrushValuesPill> createState() => _BrushValuesPillState();
}

class _BrushValuesPillState extends State<BrushValuesPill> {
  /// Each bar's link to its readout, kept while the pill stands.
  final BrushBarReadouts _readouts = (
    size: FieldSliderReadout(),
    opacity: FieldSliderReadout(),
  );

  @override
  Widget build(BuildContext context) =>
      widget.stood ? _stood(context) : _lying(context);

  Widget _lying(BuildContext context) => CanvasCapsule(
    keyValue: 'canvas-brush-pill',
    height: BrushValuesPill.sizesIn(context).lying.height,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: CanvasCapsule.barPillEnd),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BrushBarGrip(bar: widget.bar, axis: Axis.horizontal),
          const SizedBox(width: BrushValuesPill._gripGap),
          BrushValuesRow(
            brushTool: widget.brushTool,
            bars: BrushValueBars.full,
          ),
        ],
      ),
    ),
  );

  Widget _stood(BuildContext context) {
    final track = BrushValueBars.pillTrackIn(context);
    final length = track + FieldSlider.readoutHandsReach;
    return CanvasCapsule(
      keyValue: 'canvas-brush-pill',
      width: BrushValuesPill.widthIn(context),
      child: Padding(
        // Across, every part stands centred in it (유저 2026-10-18: 「넘치더라도
        // 알약에서 가로로 중앙정렬이도록」).
        padding: const EdgeInsets.symmetric(vertical: CanvasCapsule.barPillEnd),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrushBarGrip(bar: widget.bar, axis: Axis.vertical),
            const SizedBox(height: BrushValuesPill._gripGap),
            // As long as the bars' TRACK — their ± are under it.
            BrushBlendModeControl(
              brushTool: widget.brushTool,
              axis: Axis.vertical,
              length: track,
              thickness: BrushValueBars.stoodThicknessIn(context),
            ),
            const SizedBox(height: StripGroupRule.margin),
            const StripGroupRule(run: Axis.vertical),
            const SizedBox(height: StripGroupRule.margin),
            BrushValueBars(
              brushTool: widget.brushTool,
              widths: (size: length, opacity: length),
              layout: BrushValuesLayout.pill,
              readouts: _readouts,
            ),
          ],
        ),
      ),
    );
  }
}
