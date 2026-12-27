/// WHAT KEEPS A LONG RUN OF COLOUR OUT OF BANDS — each channel thrown up or
/// down by a number of the pixel's own, any as likely as another, by as much
/// as a step of what shows it (Roberts, "Picture coding using pseudo-random
/// noise", 1962): fx Gradient Ramp's and 4-Color Gradient's, held at black and
/// at white.
///
/// ↩️Till 2026-12-28 fx Noise threw by it too; that is a grain, and has a law
/// of its own (`grain.dart`).
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `drawn.wgsl`: the engine
/// runs it over a picture and this over the eyedropper's one pixel, and the
/// two give the same number.
library;

import 'drawn_numbers.dart';

/// The whole of a channel.
const int _one = 65535;

/// A throw of so much, as a frame throws it.
final class ColorNoise {
  /// Each channel by a number of its own — or all by one, that a grey stays
  /// one —, the highest throw [wide] of 65535 over the lowest, as [frame]
  /// throws it.
  const ColorNoise.thrownWide(
    this.wide, {
    required this.frame,
    this.eachChannel = true,
  });

  final int wide;
  final int frame;
  final bool eachChannel;

  /// How wide a colour finer than a byte tells is thrown so that it lies in
  /// no bands (dithering — Roberts, "Picture coding using pseudo-random
  /// noise", 1962): a byte's step, half of it up and half down. A 257th
  /// under a whole one, so that what is a byte's own colour stays it.
  static const int aBytesStep = 256;

  /// One straight colour of the pixel [at] under the grain, each channel
  /// 0…65535.
  ({int red, int green, int blue}) through(
    int red,
    int green,
    int blue,
    ({int x, int y}) at,
  ) {
    final (first, second, third) = drawnNumbers(at.x, at.y, frame);
    return (
      red: _thrown(red, first),
      green: _thrown(green, eachChannel ? second : first),
      blue: _thrown(blue, eachChannel ? third : first),
    );
  }

  int _thrown(int value, int drawn) =>
      (value + _part(drawn >> 16, wide) - wide ~/ 2).clamp(0, _one);

  /// As much of [a] as [b] of 65535 is, as the engine's `blend_mul`.
  static int _part(int a, int b) {
    final t = a * b + 0x8000;
    return (t + (t >> 16)) >> 16;
  }
}
