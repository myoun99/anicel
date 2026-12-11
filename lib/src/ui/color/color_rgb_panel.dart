import 'package:flutter/material.dart';

import 'color_channel_bars.dart';
import 'color_hex.dart';

/// The RGB bars (R10 R5): the same colour, said in the three numbers that
/// a spec sheet, a client's note and a paint bucket all speak.
///
/// The wheel is for finding a colour; this is for BEING GIVEN one.
class ColorRgbPanel extends StatelessWidget {
  const ColorRgbPanel({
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
    final channels = colorChannels(color);
    ColorChannelBar bar(String label, int value, int Function(int) withValue) =>
        (
          label: label,
          keyValue: 'color-rgb-${label.toLowerCase()}',
          max: 255,
          value: value.toDouble(),
          onChanged: (v) => onColorChanged(withValue(v.round())),
        );
    return ColorChannelBars(
      bars: [
        bar(
          'R',
          channels.r,
          (v) => colorFromChannels(r: v, g: channels.g, b: channels.b),
        ),
        bar(
          'G',
          channels.g,
          (v) => colorFromChannels(r: channels.r, g: v, b: channels.b),
        ),
        bar(
          'B',
          channels.b,
          (v) => colorFromChannels(r: channels.r, g: channels.g, b: v),
        ),
      ],
    );
  }
}
