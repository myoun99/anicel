/// A COLOUR THAT GOES FROM ONE TO ANOTHER ACROSS THE PICTURE — fx Gradient
/// Ramp as one pixel's law, by where its middle lies: a straight one or one
/// round its start, as SVG's two gradients go (SVG 2 §14.2), its colours
/// mixed as they are stored.
///
/// It is thrown by a byte's step ([ColorNoise.aBytesStep]), so that a long
/// one lies in no bands, and its scatter is how many pixels along the way a
/// pixel may be thrown to read its colour, either way.
///
/// ↩️Read off After Effects 2027 (2026-12-23) till 2026-12-26 (card
/// effects-made-our-own-way): a pixel lay at its corner, and its scatter
/// threw it across and down by a bell .39 of the number's 0.7th power wide.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `gradient.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same [ColorGradient.words], and the two give the same number
/// (the_engine_lays_a_gradient_as_the_eyedropper_reads_it_test).
library;

import 'argb_channels.dart';
import 'color_noise.dart';
import 'drawn_numbers.dart';
import 'whole_root.dart';

/// The whole of a way, of a share and of a channel.
const int _one = 65535;

/// How finely a place is held: so many to the pixel.
const int _perPixel = 256;

/// How far away an end may lie, in those: what the engine's sums hold.
const int _farthest = (1 << 28) - 1;

/// What the throws are drawn for beside a pixel's place, where a grain's
/// are for its frame: no frame's grain goes with them.
const int _draw = 0x52414D50;

/// A gradient as the engine runs it.
final class ColorGradient {
  const ColorGradient._(this.words);

  /// From [startColor] at [from] to [endColor] at [to] and past it, in
  /// pixels — straight along the way between them, or, [round], the same
  /// all round the first — [share] of it, 0…1, over the picture's own
  /// colours, each pixel's read up to [scatter] pixels off along the way.
  factory ColorGradient.between(
    (double, double) from,
    (double, double) to, {
    required int startColor,
    required int endColor,
    required bool round,
    required double share,
    required double scatter,
  }) {
    int place(double at) =>
        (at * _perPixel).round().clamp(-_farthest, _farthest).toUnsigned(32);
    return ColorGradient._(
      List.unmodifiable([
        place(from.$1),
        place(from.$2),
        place(to.$1),
        place(to.$2),
        argbAsRgbWord(startColor),
        argbAsRgbWord(endColor),
        if (round) 1 else 0,
        (share * _one).round(),
        (scatter * _perPixel).round(),
        ColorNoise.aBytesStep,
      ]),
    );
  }

  /// The ten words the engine's `gradient_words` takes.
  final List<int> words;

  /// One straight colour of the pixel [at] under the gradient, each channel
  /// 0…65535.
  ({int red, int green, int blue}) through(
    int red,
    int green,
    int blue,
    ({int x, int y}) at,
  ) {
    final along = _along(at.x, at.y, _thrown(at.x, at.y));
    int shown(int shift) {
      int end(int word) => ((words[word] >> shift) & 0xff) * 257;
      return _between(end(4), end(5), along);
    }

    final laid = ColorNoise.thrownWide(
      words[9],
      frame: _draw,
      eachChannel: false,
    ).through(shown(0), shown(8), shown(16), at);
    return (
      red: _between(red, laid.red, words[7]),
      green: _between(green, laid.green, words[7]),
      blue: _between(blue, laid.blue, words[7]),
    );
  }

  /// How far along the way the pixel ([x], [y]) reads its colour, so many
  /// 256ths of a pixel, as likely any as another as far as it may.
  int _thrown(int x, int y) {
    final far = words[8];
    return ((drawnNumbers(x, y, _draw).$3 * (2 * far + 1)) >> 32) - far;
  }

  /// How far along the way the pixel ([x], [y]) lies, thrown on by [thrown]:
  /// none before its start, all of it past its end.
  int _along(int x, int y, int thrown) {
    final [fromX, fromY, toX, toY] = [
      for (final word in words.take(4)) word.toSigned(32),
    ];
    final (wayX, wayY) = (toX - fromX, toY - fromY);
    const half = _perPixel ~/ 2;
    final (atX, atY) = (
      x * _perPixel + half - fromX,
      y * _perPixel + half - fromY,
    );
    final squared = wayX * wayX + wayY * wayY;
    final long = wholeRootOf(squared);
    final (past, length) = words[6] == 1
        ? (wholeRootOf(atX * atX + atY * atY) + thrown, long)
        : (atX * wayX + atY * wayY + thrown * long, squared);
    if (length == 0 || past < 0) {
      return 0;
    }
    if (past >= length) {
      return _one;
    }
    // The product passes 63 bits; what comes of it is a share.
    final whole = BigInt.from(length);
    final twice = BigInt.from(past) * BigInt.from(2 * _one) + whole;
    return (twice ~/ (whole + whole)).toInt();
  }

  /// [none] at none of [share], [all] at all of it.
  static int _between(int none, int all, int share) =>
      (none * (_one - share) + all * share + _one ~/ 2) ~/ _one;
}
