import '../widgets/app_tooltip.dart';
import 'package:flutter/material.dart';

import '../../models/onion_skin_settings.dart';
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/rail_glyph_button.dart' show RailPlateButton;
import '../widgets/color_swatch_button.dart';
import '../widgets/field_slider.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/static_raster.dart';
import '../layout/device_grid.dart';

/// The onion-skin dock panel: the light-table graph every 2D package
/// speaks (TVPaint's light table, Krita's onion docker) — ONE strip
/// centred on the current drawing with EVERY peg on screen at once, before
/// pegs left, after pegs right, each peg's bar height being its opacity
/// and the peg's index under it.
///
/// Drag a bar — the app's one slider, stood up — to set that peg's
/// opacity; press the peg's number under it to silence it (press again to
/// bring back the value it had). Zero is a legal value and the only "off"
/// there is — a peg can't be on and invisible at once.
///
/// Above the graph: what a peg step counts (drawing blocks or raw frames),
/// the Colors/Images mode, where the ghosts lie (on top or in place), and
/// each side's tint on the shared color-wheel swatch.
///
/// ⛔No count of its own for how many drawings show: the numbers under the
/// bars are that. 🗣️유저 2026-12-20 (the-onion-skin-count-is-there-but-not-
/// found): 「사실상 그냥 막대쪽 클릭하면 되는 문제라 굳이 이렇게까지 할
/// 이유가 없어보여. 그냥 어니언스킨패널은 지금대로」 — ↩️two bars of counts
/// stood over the rest for a day.
///
/// There is NO master switch (UI-R17 #5): onion applies PER LAYER via the
/// timeline rows' toggles — this panel only shapes the ghosts.
class OnionSkinPanel extends StatelessWidget {
  const OnionSkinPanel({
    super.key,
    required this.settings,
    required this.onChanged,
    required this.currentColorOf,
  });

  final OnionSkinSettings settings;
  final ValueChanged<OnionSkinSettings> onChanged;

  /// The tool's colour, for the picker's 「현재 색 반영」 — see
  /// [ColorSwatchButton.currentColorOf] for why it is a callback.
  final int Function() currentColorOf;

  /// The least width it is laid at where [context] shows it: what the
  /// strip's bars need — a narrower group scrolls it on that floor, as the
  /// colour panel is ([EditorPanelTab.minContentWidth]).
  ///
  /// ↩️It had none, and shared whatever it was given among seventeen bars:
  /// on a phone held upright each was 3 px wide, which no finger takes hold
  /// of (the-onion-skin-count-is-there-but-not-found, 2026-12-19).
  static double minContentWidthIn(BuildContext context) =>
      _padding * 2 + _OnionFalloffStrip.leastWidthIn(context);

  static const double _padding = 8;

  static String _stepLabel(OnionSkinStep step) => switch (step) {
    OnionSkinStep.blocks => AppText.strings.onionStepBlocks,
    OnionSkinStep.frames => AppText.strings.onionStepFrames,
  };

  static String _modeLabel(OnionSkinMode mode) => switch (mode) {
    OnionSkinMode.colors => AppText.strings.onionModeColors,
    OnionSkinMode.images => AppText.strings.onionModeImages,
  };

  static String _placementLabel(OnionSkinPlacement placement) =>
      switch (placement) {
        OnionSkinPlacement.onTop => AppText.strings.onionPlacementOnTop,
        OnionSkinPlacement.inPlace => AppText.strings.onionPlacementInPlace,
      };

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      // ⚠️Quantized because this panel scrolls: the scroll body
      // cancels the OFFSET fraction and nothing else, so an
      // unquantized padding keeps its own. 8 × 1.35 = 10.8.
      padding: EdgeInsets.all(DeviceGrid.of(context).position(_padding)),
      // This panel is baked like every other, and its history is worth a
      // line because it was the one that would not: the parity test found
      // a band inside the strip that was present painting through and
      // transparent when baked, so the bake was switched off here rather
      // than shipped unexplained.
      //
      // The cause was not in this file. `StaticRaster` was blitting its
      // capture at whatever fractional device rectangle layout gave it,
      // which nearest-neighbour resampling then snapped — and this panel,
      // being 117 logical pixels tall, is a fractional number of device
      // pixels at every display scaling except 100% and 200%. It just
      // happened to be the panel that showed it. See the measurements in
      // `static_raster_parity_test.dart`.
      child: StaticRaster(
        debugLabel: 'body:onion',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: PanelFlyoutButton(
                    key: const ValueKey<String>('onion-step-button'),
                    label: _stepLabel(settings.step),
                    tooltip: AppText.strings.onionPegCountHelp,
                    expand: true,
                    entriesBuilder: () => OnionSkinStep.values.asFlyoutChoices(
                      current: settings.step,
                      keyPrefix: 'onion-step-',
                      labelOf: (step) => switch (step) {
                        OnionSkinStep.blocks =>
                          AppText.strings.onionStepBlocksDrawings,
                        OnionSkinStep.frames => AppText.strings.onionStepFrames,
                      },
                      onPicked: (step) =>
                          onChanged(settings.copyWith(step: step)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: PanelFlyoutButton(
                    key: const ValueKey<String>('onion-mode-button'),
                    label: _modeLabel(settings.mode),
                    tooltip: AppText.strings.onionGhostColorHelp,
                    expand: true,
                    entriesBuilder: () => OnionSkinMode.values.asFlyoutChoices(
                      current: settings.mode,
                      keyPrefix: 'onion-mode-',
                      labelOf: _modeLabel,
                      onPicked: (mode) =>
                          onChanged(settings.copyWith(mode: mode)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: PanelFlyoutButton(
                    key: const ValueKey<String>('onion-placement-button'),
                    label: _placementLabel(settings.placement),
                    tooltip: AppText.strings.onionPlacementHelp,
                    expand: true,
                    entriesBuilder: () =>
                        OnionSkinPlacement.values.asFlyoutChoices(
                          current: settings.placement,
                          keyPrefix: 'onion-placement-',
                          labelOf: _placementLabel,
                          onPicked: (placement) => onChanged(
                            settings.copyWith(placement: placement),
                          ),
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                ColorSwatchButton(
                  keyValue: 'onion-tint-before',
                  tooltip: AppText.strings.onionBeforeTint,
                  color: settings.tintBefore,
                  currentColorOf: currentColorOf,
                  onChanged: (color) =>
                      onChanged(settings.copyWith(tintBefore: color)),
                ),
                const SizedBox(width: 6),
                ColorSwatchButton(
                  keyValue: 'onion-tint-after',
                  tooltip: AppText.strings.onionAfterTint,
                  color: settings.tintAfter,
                  currentColorOf: currentColorOf,
                  onChanged: (color) =>
                      onChanged(settings.copyWith(tintAfter: color)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _OnionFalloffStrip(settings: settings, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// A side of the current drawing, and what the settings keep for it.
enum _Side {
  before,
  after;

  List<OnionPeg> pegsOf(OnionSkinSettings settings) => switch (this) {
    before => settings.beforePegs,
    after => settings.afterPegs,
  };

  Color tintOf(OnionSkinSettings settings) => Color(switch (this) {
    before => settings.tintBefore,
    after => settings.tintAfter,
  });

  /// What its nearest peg starts at.
  double get defaultFirst => switch (this) {
    before => OnionSkinSettings.defaultFirstBefore,
    after => OnionSkinSettings.defaultFirstAfter,
  };


  /// What its peg [index] is called.
  String pegName(int index) => switch (this) {
    before => AppText.strings.onionPegBefore(index + 1),
    after => AppText.strings.onionPegAfter(index + 1),
  };
}


/// The peg at [index] — slots past a short list read as silent, so the
/// strip can always offer all [OnionSkinSettings.maxPegs] of them.
OnionPeg _pegAt(List<OnionPeg> pegs, int index) =>
    index < pegs.length ? pegs[index] : const OnionPeg(opacity: 0);

/// Writes one peg's opacity, growing the list to reach [index] with silent
/// pegs (peg k stays "the k-th step" whatever the list length).
List<OnionPeg> _writePeg(List<OnionPeg> pegs, int index, double opacity) {
  final next = List<OnionPeg>.of(pegs);
  while (next.length <= index) {
    next.add(const OnionPeg(opacity: 0));
  }
  next[index] = next[index].copyWith(opacity: opacity);
  return next;
}

/// The light table itself: `[before 8..1] ● [after 1..8]`, always all of
/// them — each peg a bar standing up, its height its opacity, and its
/// number under it.
class _OnionFalloffStrip extends StatefulWidget {
  const _OnionFalloffStrip({required this.settings, required this.onChanged});

  final OnionSkinSettings settings;
  final ValueChanged<OnionSkinSettings> onChanged;

  /// The narrowest a bar is laid at. ⚠️My number, not a ruling: a hair
  /// under what a side dock opens at gives each, so it scrolls only where
  /// it was too narrow to be held.
  static const double _leastBar = 12;

  /// Between two bars.
  static const double _gap = 1;

  static const int _columns = OnionSkinSettings.maxPegs * 2 + 1;

  /// What its columns need: [_leastBar] each and the digits' growth, which
  /// stand a glyph across one.
  static double leastWidthIn(BuildContext context) =>
      _columns * (_leastBar + FieldSlider.growthIn(context)) +
      (_columns - 1) * _gap;

  @override
  State<_OnionFalloffStrip> createState() => _OnionFalloffStripState();
}

class _OnionFalloffStripState extends State<_OnionFalloffStrip> {
  static const double _stripHeight = 72;

  /// The order row's — the switches' — height.
  static const double _numberHeight = 16;

  OnionSkinSettings get settings => widget.settings;

  /// What each peg was worth before its number silenced it, so the second
  /// press brings the same falloff back instead of a guess.
  final Map<(_Side, int), double> _silenced = {};

  /// Peg [index] of [side] at [opacity], the rest as they stand.
  void _write(_Side side, int index, double opacity) {
    final pegs = _writePeg(side.pegsOf(settings), index, opacity);
    widget.onChanged(
      switch (side) {
        _Side.before => settings.copyWith(beforePegs: pegs),
        _Side.after => settings.copyWith(afterPegs: pegs),
      },
    );
  }

  /// Silences peg [index] of [side], or turns it on: at what it was worth,
  /// or where it never was anything, at what the fall-off from the side's
  /// nearest peg gives it ([OnionPeg.fading]).
  void _toggle(_Side side, int index) {
    final pegs = side.pegsOf(settings);
    final peg = _pegAt(pegs, index);
    if (peg.shows) {
      _silenced[(side, index)] = peg.opacity;
      return _write(side, index, 0);
    }
    final nearest = _pegAt(pegs, 0);
    final fresh = OnionPeg.fading(
      nearest.shows ? nearest.opacity : side.defaultFirst,
      away: index,
    );
    _write(side, index, _silenced[(side, index)] ?? fresh.opacity);
  }

  /// The peg a column stands for; null for the current-drawing column.
  (_Side, int)? _pegForColumn(int column) {
    const slots = OnionSkinSettings.maxPegs;
    if (column == slots) {
      return null;
    }
    return column < slots
        ? (_Side.before, slots - 1 - column)
        : (_Side.after, column - slots - 1);
  }

  /// The [_columns] columns, [_gap] apart, each [cell] built for its
  /// column at the width it gets — the bars' row and the numbers' row are
  /// laid out by this one walk, so a number sits under its own bar.
  Widget _row(Widget Function(int column, double width) cell) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (
        var column = 0;
        column < _OnionFalloffStrip._columns;
        column += 1
      ) ...[
        if (column > 0) const SizedBox(width: _OnionFalloffStrip._gap),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => cell(column, box.maxWidth),
          ),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: _stripHeight, child: _row(_buildBar)),
        const SizedBox(height: 2),
        SizedBox(
          height: _numberHeight + FieldSlider.growthIn(context),
          child: _row(_buildNumber),
        ),
      ],
    );
  }

  /// 🚨★★★**THE BAR IS THE APP'S ONE SLIDER** (F-461, 유저 2026-10-23:
  /// 「우선 슬라이더를 지금 쓰는 공용화된 슬라이더 사용」 — ↩️F-150 ②, 유저
  /// 2026-09-16: 「공용슬라이더 사용해서 통일화」, had it only ride
  /// [FieldSlider]'s drag in a strip of its own). Stood up, its number
  /// standing down it a glyph to a cell ([FieldSlider.upright]), in the
  /// side's tint at rest and while dragged ([FieldSlider.color], F-474) —
  /// the bar tap, drag, wheel and claim of every other bar in the app.
  Widget _buildBar(int column, double width) {
    final target = _pegForColumn(column);
    if (target == null) {
      // The current drawing: no peg, nothing to set — the full bar.
      return AppTooltip(
        key: const ValueKey<String>('onion-peg-current'),
        message: AppText.strings.onionCurrentDrawing,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: AppColors.accent,
            shape: AppShapes.container(FieldSlider.radiusFor(width)),
          ),
        ),
      );
    }
    final (side, index) = target;
    final peg = _pegAt(side.pegsOf(settings), index);
    final name = side.pegName(index);
    // The per cent is the bar's own to write (F-34) — the tooltip names the
    // peg, and says `off` where the bar has nothing to show.
    return AppTooltip(
      key: ValueKey<String>('onion-peg-${side.name}-${index + 1}'),
      message: peg.shows ? name : '$name · ${AppText.strings.commonOff}',
      child: FieldSlider.opacity(
        key: ValueKey<String>('onion-peg-bar-${side.name}-${index + 1}'),
        value: peg.opacity,
        height: width,
        axis: Axis.vertical,
        upright: true,
        color: side.tintOf(settings),
        onChanged: (opacity) => _write(side, index, opacity),
      ),
    );
  }

  /// 🚨★★★**THE NUMBER UNDER THE BAR IS THE SWITCH** (F-461, 유저
  /// 2026-10-23: 「1번 2번 등 슬라이더 아래의 순서 숫자를 버튼으로서 누르면
  /// on/off」 — ↩️F-150 ③, 유저 2026-09-16: 「숫자 써있는곳 버튼으로만들어서」,
  /// had been read as the percentage at the bar's floor). Zero is the only
  /// off; a second press brings back the value the peg had.
  ///
  /// ⛔A claim, like every other button in the app: a press that lands here
  /// must not become the panel's scroll, and 「released inside」 is what
  /// makes it a click — the plate's own ([RailPlateButton]).
  ///
  /// 🚨A CLEAR PLATE, as a colour swatch is: its hover fills its shape
  /// under the number, on the sheet the panel stands on — and the dock
  /// keeps its image (card an-ink-well-repaints-its-material-for-a-hover-
  /// it-lays-no-ink-for, 2026-11-25). ↩️A [Material] and an [InkWell],
  /// whose highlight had the Material paint again: a pointer onto each of
  /// the sixteen numbers took the dock's image again.
  Widget _buildNumber(int column, double width) {
    final target = _pegForColumn(column);
    if (target == null) {
      return Center(
        child: Text(
          '●',
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: TextStyle(fontSize: 10, color: AppColors.accent),
        ),
      );
    }
    final (side, index) = target;
    final shows = _pegAt(side.pegsOf(settings), index).shows;
    return RailPlateButton(
      key: ValueKey<String>('onion-peg-switch-${side.name}-${index + 1}'),
      tooltip: '',
      onPressed: () => _toggle(side, index),
      shape: AppShapes.container(FieldSlider.radiusFor(width)),
      child: Center(
        child: Text(
          '${index + 1}',
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: TextStyle(
            fontSize: 10,
            color: shows ? AppColors.text : AppColors.textDim,
          ),
        ),
      ),
    );
  }
}
