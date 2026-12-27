/// GRAIN — fx Noise as one pixel's law: each colour thrown up or down by a
/// number of the pixel's own, any as likely as another — noise evenly
/// spread, which has a width and no other number, as Roberts' has
/// ("Picture coding using pseudo-random noise", 1962): the Amount is that
/// width, of all there is from black to white, half of it up and half down,
/// held at the two.
///
/// ↩️Till 2026-12-26 it said here:
///   「🔬Read off After Effects 2027 (관제 2026-12-23, on
///   levels-shadow-and-choker-join-the-fx-list): an Amount of 20 throws a
///   tenth of all there is each way, evenly, and one of 100 a half, held at
///   black and white.
///
///   ↩️Its Clipping is not here: at 16 bits a channel the Noise of its menu
///   (`ADBE Noise2`) gave the same picture with it on as off, value for value
///   (2026-12-23). Coming round from the other end with it off is the older
///   `ADBE Noise`'s, which its menu does not have.」
/// The sums are the same still; what they stand on is told anew since (유저:
/// our own, on published formulas — card effects-made-our-own-way). ⚠️Roberts
/// has noise evenly spread, and says nothing of which width an Amount is.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `noise.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same [ColorNoise.words], and the two give the same number
/// (the_engine_throws_a_grain_as_the_eyedropper_reads_it_test).
library;

import 'drawn_numbers.dart';

/// The whole of a channel.
const int _one = 65535;

/// A grain as the engine runs it.
final class ColorNoise {
  const ColorNoise._(this.words);

  /// Grain [amount] of the way across (0…1), half of it up and half down —
  /// as [frame] throws it; [eachChannel] by a number of its own, or all by
  /// one.
  factory ColorNoise.of(
    double amount, {
    required int frame,
    required bool eachChannel,
  }) => ColorNoise._(
    List.unmodifiable([
      frame.toUnsigned(32),
      (amount * _one).round(),
      if (eachChannel) 1 else 0,
    ]),
  );

  /// Each channel by a number of its own — or all by one, that a grey stays
  /// one —, the highest throw [wide] of 65535 over the lowest, as [frame]
  /// throws it.
  ColorNoise.thrownWide(
    int wide, {
    required int frame,
    bool eachChannel = true,
  }) : words = List.unmodifiable([
         frame.toUnsigned(32),
         wide,
         if (eachChannel) 1 else 0,
       ]);

  /// How wide a colour finer than a byte tells is thrown so that it lies in
  /// no bands (dithering — Roberts, "Picture coding using pseudo-random
  /// noise", 1962): a byte's step, half of it up and half down. A 257th
  /// under a whole one, so that what is a byte's own colour stays it.
  static const int aBytesStep = 256;

  /// The three words the engine's `noise.wgsl` reads.
  final List<int> words;

  /// One straight colour of the pixel [at] under the grain, each channel
  /// 0…65535.
  ({int red, int green, int blue}) through(
    int red,
    int green,
    int blue,
    ({int x, int y}) at,
  ) {
    final (first, second, third) = drawnNumbers(at.x, at.y, words[0]);
    final each = words[2] != 0;
    return (
      red: _thrown(red, first),
      green: _thrown(green, each ? second : first),
      blue: _thrown(blue, each ? third : first),
    );
  }

  int _thrown(int value, int drawn) {
    final wide = words[1];
    return (value + _part(drawn >> 16, wide) - wide ~/ 2).clamp(0, _one);
  }

  /// As much of [a] as [b] of 65535 is, as the engine's `blend_mul`.
  static int _part(int a, int b) {
    final t = a * b + 0x8000;
    return (t + (t >> 16)) >> 16;
  }
}
