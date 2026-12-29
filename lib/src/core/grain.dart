/// GRAIN — fx Noise as one pixel's law: each channel thrown a little up or
/// down by a number of the pixel's own, a little far oftener than far — one
/// number for all three, or where the grain is a colour's one for each.
///
/// 📐The number is the sum of four each as likely anywhere as anywhere
/// (Irwin, and Hall, both in Biometrika 19, 1927): a bell, and one that ends,
/// so there is a farthest throw for the Amount to be — in hundredths of the
/// way from black to white, either way. At 100 one goes all of it, black to
/// white: there is no farther to go, which is why the Amount ends there. Five
/// throws of six lie in the nearest two fifths.
///
/// It is put on what each channel stores, as noise is on a picture's levels
/// (Gonzalez and Woods, "Digital Image Processing" §5.2), and up as often as
/// down: a flat colour stays the colour it was in the mean, but for what of
/// it lies nearer black or white than it is thrown and is held there.
///
/// ⛔NOT IN OKLAB, where it was tried: thrown there a light yellow or a skin
/// leaves what a screen shows one way and not the other, and the mean goes
/// along. 🔬2026-12-28, thrown up to three tenths each way in all three: a
/// flat of (250, 215, 90) came out 49 of 255 bluer.
///
/// ↩️Till 2026-12-28 each channel was thrown evenly (Roberts, "Picture coding
/// using pseudo-random noise", 1962). Of that it
/// said here: 「🔬Read off After Effects 2027 (관제 2026-12-23, on
/// levels-shadow-and-choker-join-the-fx-list): an Amount of 20 throws a tenth
/// of all there is each way, evenly, and one of 100 a half, held at black and
/// white. ↩️Its Clipping is not here: at 16 bits a channel the Noise of its
/// menu (`ADBE Noise2`) gave the same picture with it on as off, value for
/// value (2026-12-23). Coming round from the other end with it off is the
/// older `ADBE Noise`'s, which its menu does not have.」 — and since
/// 2026-12-26: 「⚠️Roberts has noise evenly spread, and says nothing of which
/// width an Amount is」. 🗣️유저 12-28 (card effects-made-our-own-way-Q1): 「공개
/// 전까지 새로 세우고」 — every effect such an answer was left in, set up
/// anew.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `noise.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same [Grain.words], and the two give the same number
/// (the_engine_throws_a_grain_as_the_eyedropper_reads_it_test).
library;

import 'drawn_numbers.dart';
import 'pixel_law.dart';

/// A grain as the engine runs it.
final class Grain {
  /// Grain whose farthest throw is [amount] of the way from black to white,
  /// 0…1, up or down — as [frame] throws it; [coloured], each channel by a
  /// number of its own.
  Grain(double amount, {required int frame, required bool coloured})
    : words = List.unmodifiable([
        frame.toUnsigned(32),
        (amount * _whole).round(),
        if (coloured) 1 else 0,
      ]);

  /// What the engine's `noise.wgsl` reads.
  final List<int> words;

  static const int _whole = 65535;

  /// The sum of four bytes in the middle of all it may be.
  static const int _middle = 510;

  /// One straight colour of the pixel [at] under the grain, each channel
  /// 0…65535.
  WideColour through(
    int red,
    int green,
    int blue,
    ({int x, int y}) at,
  ) {
    final (first, second, third) = drawnNumbers(at.x, at.y, words[0]);
    final coloured = words[2] != 0;
    return (
      red: _thrown(red, first),
      green: _thrown(green, coloured ? second : first),
      blue: _thrown(blue, coloured ? third : first),
    );
  }

  /// [held] thrown by what is [drawn], the four bytes of it the four numbers.
  int _thrown(int held, int drawn) {
    final four =
        (drawn & 255) +
        (drawn >> 8 & 255) +
        (drawn >> 16 & 255) +
        (drawn >> 24);
    return (held + (four - _middle) * words[1] ~/ _middle).clamp(0, _whole);
  }
}
