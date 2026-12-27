/// CHANNELS TAKEN FROM OTHERS — fx Shift Channels: each of a pixel's four
/// another of its own, or how bright it is, its hue, its lightness or its
/// saturation, or all, or none.
///
/// Its hue, lightness and saturation are HSL's (CSS Color 4 §7). ↩️A
/// saturation was how far the channels lie apart times what they could, as
/// After Effects was seen to have it, till 2026-12-26 (card
/// effects-made-our-own-way).
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `shift.wgsl`.
library;

import 'color_matrix.dart' show lumaOf;
import 'double_hexcone.dart';
import 'pixel_law.dart';

/// Where a channel is taken from, in the order of the menu.
enum ChannelSource {
  alpha,
  red,
  green,
  blue,
  luminance,
  hue,
  lightness,
  saturation,
  fullOn,
  fullOff,
}

final class ChannelShift {
  const ChannelShift({
    required this.alpha,
    required this.red,
    required this.green,
    required this.blue,
  });

  final ChannelSource alpha;
  final ChannelSource red;
  final ChannelSource green;
  final ChannelSource blue;

  /// The four as `shift.wgsl` reads them (its head has the layout).
  List<int> get words => [
    for (final source in [alpha, red, green, blue]) source.index,
  ];

  /// Whether what is clear comes out showing: a clear pixel is black, and of
  /// black's sources only this is any.
  bool get showsTheClear => alpha == ChannelSource.fullOn;

  /// One straight pixel's channels taken so — a clear one's from black.
  WidePixel through(WidePixel pixel) {
    final from = pixel.alpha == 0
        ? (red: 0, green: 0, blue: 0, alpha: 0)
        : pixel;
    final at = hlsOf([from.red, from.green, from.blue]);
    int of(ChannelSource source) => switch (source) {
      ChannelSource.alpha => from.alpha,
      ChannelSource.red => from.red,
      ChannelSource.green => from.green,
      ChannelSource.blue => from.blue,
      ChannelSource.luminance => lumaOf(from.red, from.green, from.blue),
      ChannelSource.hue => _roundOf(at.hue),
      ChannelSource.lightness => (at.light + 1) >> 1,
      ChannelSource.saturation => _saturationOf(at),
      ChannelSource.fullOn => 65535,
      ChannelSource.fullOff => 0,
    };
    return (red: of(red), green: of(green), blue: of(blue), alpha: of(alpha));
  }

  /// How far the channels of what lies [at] are apart of what they could be
  /// at that lightness — none of black and of white.
  static int _saturationOf(Hls at) {
    final most = mostChroma(at.light);
    final share = most == 0 ? 0 : shareOf(at.chroma, most);
    return share > 32768 ? share - 1 : share;
  }

  /// [hue] of all the way round, on the 16-bit scale: 65535 of its sixths,
  /// and the sixths over, apart, as they fit a word in the engine.
  static int _roundOf(int hue) {
    final (sixths, over) = (hue ~/ 6, hue % 6);
    return (sixths * 65535 + (over * 21845 >> 1) + 32768) >> 16;
  }
}
