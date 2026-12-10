import 'package:flutter/material.dart';

import '../widgets/field_slider.dart';

/// One bar of a [ColorChannelBars]: a channel from 0 to [max] in whole
/// steps.
typedef ColorChannelBar = ({
  String label,
  String keyValue,
  int max,
  double value,
  ValueChanged<double> onChanged,
});

/// A colour said as a stack of channel bars — the RGB bars' and the HSV
/// bars' one stack (F-684, 유저 2026-12-10: two views of the colour panel).
///
/// The bars carry no numeric entry of their own — typing a channel is the
/// status bar's job, one tap on the number itself, so the panel has one
/// place where numbers are typed rather than three.
class ColorChannelBars extends StatelessWidget {
  const ColorChannelBars({super.key, required this.bars});

  final List<ColorChannelBar> bars;

  /// What [count] bars and the gaps between them cost.
  ///
  /// Stated so the panel that hosts them can promise them the room — the
  /// bars are a fixed stack and there is nothing here that can shrink.
  static double extentOf(int count) =>
      count * _barHeight + (count - 1) * _barGap;

  static const double _barHeight = 24;
  static const double _barGap = 8;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, bar) in bars.indexed)
          Padding(
            // 🐛BETWEEN the bars, not under the last one. The trailing 8px
            // was padding the panel's own bottom padding, and the stack
            // overflowed its box by 7 at the colour group's default height
            // — 8px of dead space below the clip.
            padding: EdgeInsets.only(
              bottom: index == bars.length - 1 ? 0 : _barGap,
            ),
            child: FieldSlider(
              height: _barHeight,
              key: ValueKey<String>(bar.keyValue),
              min: 0,
              max: bar.max.toDouble(),
              value: bar.value,
              label: bar.label,
              // A channel is a whole number of steps, so the bar snaps to
              // them instead of handing 137.4 to a byte — and that is also
              // what tells the bar's own readout to write no decimal (F-34).
              divisions: bar.max,
              onChanged: bar.onChanged,
            ),
          ),
      ],
    );
  }
}
