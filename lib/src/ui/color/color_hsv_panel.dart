import 'package:flutter/material.dart';

import 'color_channel_bars.dart';
import 'held_hsv.dart';

/// The HSV bars (F-684, 유저 2026-12-10): the colour said as hue in
/// degrees and saturation and value in percent, on the RGB bars' stack —
/// the hue held through a grey as the wheel holds it ([HeldHsv]).
class ColorHsvPanel extends StatelessWidget {
  const ColorHsvPanel({
    super.key,
    required this.color,
    required this.onColorChanged,
  });

  final int color;
  final ValueChanged<int> onColorChanged;

  /// What the three bars and the two gaps between them cost.
  static final double contentHeight = ColorChannelBars.extentOf(3);

  @override
  Widget build(BuildContext context) {
    return HeldHsv(
      color: color,
      onColorChanged: onColorChanged,
      builder: (context, hsv, onChanged) => ColorChannelBars(
        bars: [
          (
            label: 'H',
            keyValue: 'color-hsv-h',
            max: 360,
            value: hsv.hue,
            onChanged: (v) => onChanged(hsv.withHue(v)),
          ),
          (
            label: 'S',
            keyValue: 'color-hsv-s',
            max: 100,
            value: hsv.saturation * 100,
            onChanged: (v) => onChanged(hsv.withSaturation(v / 100)),
          ),
          (
            label: 'V',
            keyValue: 'color-hsv-v',
            max: 100,
            value: hsv.value * 100,
            onChanged: (v) => onChanged(hsv.withValue(v / 100)),
          ),
        ],
      ),
    );
  }
}
