import 'dart:math' as math;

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
/// each side's tint on the shared color-wheel swatch — and over those, how
/// many drawings each side shows ([_OnionCounts]).
///
/// There is NO master switch (UI-R17 #5): onion applies PER LAYER via the
/// timeline rows' toggles — this panel only shapes the ghosts.
class OnionSkinPanel extends StatefulWidget {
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
  /// strip's bars and the two counts need — a narrower group scrolls it on
  /// that floor, as the colour panel is ([EditorPanelTab.minContentWidth]).
  ///
  /// ↩️It had none, and shared whatever it was given among seventeen bars:
  /// on a phone held upright each was 3 px wide, which no finger takes hold
  /// of (the-onion-skin-count-is-there-but-not-found, 2026-12-19).
  static double minContentWidthIn(BuildContext context) =>
      _padding * 2 +
      math.max(
        _OnionFalloffStrip.leastWidthIn(context),
        // Measured at the ends of its range, whatever it shows.
        _OnionCounts(
          settings: const OnionSkinSettings(),
          onChanged: (_, _) {},
        ).leastWidthIn(context),
      );

  static const double _padding = 8;

  @override
  State<OnionSkinPanel> createState() => _OnionSkinPanelState();
}

class _OnionSkinPanelState extends State<OnionSkinPanel> {
  OnionSkinSettings get settings => widget.settings;
  ValueChanged<OnionSkinSettings> get onChanged => widget.onChanged;
  int Function() get currentColorOf => widget.currentColorOf;

  /// What each peg was worth before it was silenced — by its number or by
  /// its side's count —, so what turns it on again brings the same falloff
  /// back instead of a guess.
  final Map<(_Side, int), double> _silenced = {};

  void _write(_Side side, List<OnionPeg> pegs) => onChanged(
    switch (side) {
      _Side.before => settings.copyWith(beforePegs: pegs),
      _Side.after => settings.copyWith(afterPegs: pegs),
    },
  );

  /// [pegs] of [side] with peg [index] silent, what it was worth kept.
  List<OnionPeg> _silence(_Side side, List<OnionPeg> pegs, int index) {
    _silenced[(side, index)] = pegs[index].opacity;
    return _writePeg(pegs, index, 0);
  }

  /// [pegs] of [side] with peg [index] on: at what it was worth, or where
  /// it never was anything, at what the fall-off from the side's nearest
  /// peg gives it ([OnionPeg.fading]).
  List<OnionPeg> _light(_Side side, List<OnionPeg> pegs, int index) {
    final nearest = _pegAt(pegs, 0);
    final fresh = OnionPeg.fading(
      nearest.shows ? nearest.opacity : side.defaultFirst,
      away: index,
    );
    return _writePeg(pegs, index, _silenced[(side, index)] ?? fresh.opacity);
  }

  void _toggle(_Side side, int index) {
    final pegs = side.pegsOf(settings);
    _write(
      side,
      _pegAt(pegs, index).shows
          ? _silence(side, pegs, index)
          : _light(side, pegs, index),
    );
  }

  /// [side] showing [count] drawings: the nearest silent ones turned on, or
  /// the farthest that show silenced, till as many show.
  void _showAsMany(_Side side, int count) {
    var pegs = side.pegsOf(settings);
    for (var more = count - _shownIn(pegs); more > 0; more -= 1) {
      final nearest = [
        for (var at = 0; at < OnionSkinSettings.maxPegs; at += 1)
          if (!_pegAt(pegs, at).shows) at,
      ].first;
      pegs = _light(side, pegs, nearest);
    }
    for (var less = _shownIn(pegs) - count; less > 0; less -= 1) {
      pegs = _silence(side, pegs, pegs.lastIndexWhere((peg) => peg.shows));
    }
    _write(side, pegs);
  }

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
      padding: EdgeInsets.all(
        DeviceGrid.of(context).position(OnionSkinPanel._padding),
      ),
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
            _OnionCounts(settings: settings, onChanged: _showAsMany),
            const SizedBox(height: 8),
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
            _OnionFalloffStrip(
              settings: settings,
              onOpacity: (side, index, opacity) => _write(
                side,
                _writePeg(side.pegsOf(settings), index, opacity),
              ),
              onPressed: _toggle,
            ),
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

  /// What its count is called.
  String get countLabel => switch (this) {
    before => AppText.strings.onionCountBefore,
    after => AppText.strings.onionCountAfter,
  };

  /// What its peg [index] is called.
  String pegName(int index) => switch (this) {
    before => AppText.strings.onionPegBefore(index + 1),
    after => AppText.strings.onionPegAfter(index + 1),
  };
}

/// How many of [pegs] show.
int _shownIn(List<OnionPeg> pegs) => pegs.where((peg) => peg.shows).length;

/// HOW MANY DRAWINGS EACH SIDE SHOWS, a bar a side — the app's one slider
/// in the side's tint, 0 to [OnionSkinSettings.maxPegs] —, over everything
/// else in the panel.
///
/// 🗣️the-onion-skin-count-is-there-but-not-found-Q1 (유저 2026-12-19, 「ok」
/// to 「패널 맨 위에 「앞 n장 · 뒤 n장」 막대 두 개를 둘까요?」): the count was
/// there as bars to be pulled up one by one, and a first user asked for it.
/// What it says is what shows, so a peg silenced in the middle is one less.
class _OnionCounts extends StatelessWidget {
  const _OnionCounts({required this.settings, required this.onChanged});

  final OnionSkinSettings settings;
  final void Function(_Side side, int count) onChanged;

  /// Between the two.
  static const double _gap = 6;

  /// What the two need side by side, each as wide as the other.
  double leastWidthIn(BuildContext context) =>
      _gap +
      _Side.values.length *
          [
            for (final side in _Side.values)
              _bar(context, side).narrowestIn(context),
          ].reduce(math.max);

  FieldSlider _bar(BuildContext context, _Side side) => FieldSlider(
    key: ValueKey<String>('onion-count-${side.name}'),
    label: side.countLabel,
    value: _shownIn(side.pegsOf(settings)).toDouble(),
    min: 0,
    max: OnionSkinSettings.maxPegs.toDouble(),
    divisions: OnionSkinSettings.maxPegs,
    height: FieldSlider.defaultHeight + FieldSlider.growthIn(context),
    color: side.tintOf(settings),
    onChanged: (count) => onChanged(side, count.round()),
  );

  @override
  Widget build(BuildContext context) => Row(
    spacing: _gap,
    children: [
      for (final side in _Side.values) Expanded(child: _bar(context, side)),
    ],
  );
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
class _OnionFalloffStrip extends StatelessWidget {
  const _OnionFalloffStrip({
    required this.settings,
    required this.onOpacity,
    required this.onPressed,
  });

  final OnionSkinSettings settings;

  /// A peg's bar was moved.
  final void Function(_Side side, int index, double opacity) onOpacity;

  /// A peg's number was pressed.
  final void Function(_Side side, int index) onPressed;

  static const double _stripHeight = 72;

  /// The order row's — the switches' — height.
  static const double _numberHeight = 16;

  /// Between two bars.
  static const double _gap = 1;

  /// The narrowest a bar is laid at. ⚠️My number, not a ruling: a hair
  /// under what a side dock opens at gives each, so it scrolls only where
  /// it was too narrow to be held.
  static const double _leastBar = 12;

  static int get _slots => OnionSkinSettings.maxPegs;
  static int get _columns => _slots * 2 + 1;

  /// What its columns need: [_leastBar] each and the digits' growth, which
  /// stand a glyph across one.
  static double leastWidthIn(BuildContext context) =>
      _columns * (_leastBar + FieldSlider.growthIn(context)) +
      (_columns - 1) * _gap;

  /// The peg a column stands for; null for the current-drawing column.
  (_Side, int)? _pegForColumn(int column) {
    if (column == _slots) {
      return null;
    }
    return column < _slots
        ? (_Side.before, _slots - 1 - column)
        : (_Side.after, column - _slots - 1);
  }

  /// The [_columns] columns, [_gap] apart, each [cell] built for its
  /// column at the width it gets — the bars' row and the numbers' row are
  /// laid out by this one walk, so a number sits under its own bar.
  Widget _row(Widget Function(int column, double width) cell) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var column = 0; column < _columns; column += 1) ...[
        if (column > 0) const SizedBox(width: _gap),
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
        onChanged: (opacity) => onOpacity(side, index, opacity),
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
      onPressed: () => onPressed(side, index),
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
