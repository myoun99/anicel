/// A COLOUR THAT GOES FROM ONE TO ANOTHER ACROSS THE PICTURE — After
/// Effects' Gradient Ramp as one pixel's law, by where it lies.
///
/// 🔬Read off After Effects 2027 (관제 2026-12-23, on
/// levels-shadow-and-choker-join-the-fx-list): within a 40th of a byte.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `gradient.wgsl`: the
/// engine runs it over a picture and this over the eyedropper's one pixel,
/// from the same [ColorGradient.words], and the two give the same number
/// (the_engine_lays_a_gradient_as_the_eyedropper_reads_it_test).
library;

import 'dart:math' as math;

import 'argb_channels.dart';

/// The whole of a way, of a share and of a channel.
const int _one = 65535;

/// How finely a place is held: so many to the pixel.
const int _perPixel = 256;

/// How far away an end may lie, in those: what the engine's sums hold.
const int _farthest = (1 << 28) - 1;

/// A gradient as the engine runs it.
final class ColorGradient {
  const ColorGradient._(this.words);

  /// From [startColor] at [from] to [endColor] at [to] and past it, in
  /// pixels — straight along the way between them, or, [round], the same
  /// all round the first — [share] of it, 0…1, over the picture's own
  /// colours.
  factory ColorGradient.between(
    (double, double) from,
    (double, double) to, {
    required int startColor,
    required int endColor,
    required bool round,
    required double share,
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
      ]),
    );
  }

  /// The eight words the engine's `gradient_words` takes.
  final List<int> words;

  /// One straight colour of the pixel ([x], [y]) under the gradient, each
  /// channel 0…65535.
  ({int red, int green, int blue}) through(
    int red,
    int green,
    int blue, {
    required int x,
    required int y,
  }) {
    final along = _along(x, y);
    int laid(int own, int shift) {
      int end(int word) => ((words[word] >> shift) & 0xff) * 257;
      return _between(own, _between(end(4), end(5), along), words[7]);
    }

    return (red: laid(red, 0), green: laid(green, 8), blue: laid(blue, 16));
  }

  /// How far along the way the pixel ([x], [y]) lies, at its top left
  /// corner: none before its start, all of it past its end.
  int _along(int x, int y) {
    final [fromX, fromY, toX, toY] = [
      for (final word in words.take(4)) word.toSigned(32),
    ];
    final (wayX, wayY) = (toX - fromX, toY - fromY);
    final (atX, atY) = (x * _perPixel - fromX, y * _perPixel - fromY);
    final squared = wayX * wayX + wayY * wayY;
    final (past, length) = words[6] == 1
        ? (_rootOf(atX * atX + atY * atY), _rootOf(squared))
        : (atX * wayX + atY * wayY, squared);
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

  /// The whole of the square root of [n], under 2^62: a double's root is
  /// one out at the most.
  static int _rootOf(int n) {
    final near = math.sqrt(n).floor();
    return near * near > n
        ? near - 1
        : (near + 1) * (near + 1) <= n
        ? near + 1
        : near;
  }
}
