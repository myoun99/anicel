/// FOUR COLOURS OF FOUR PLACES — fx 4-Color Gradient as one pixel's law, by
/// where its middle lies: each colour goes in by a Gaussian of how far off
/// its place lies, as much of the four's sum as that is (Moody and Darken,
/// "Fast learning in networks of locally-tuned processing units", 1989).
/// Between two places the one goes over to the other in one even S, and past
/// them its own colour stays, however far. They mix in OKLab, as CSS Color 4
/// §12 has colours mixed: as light between two as those are, and no muddier.
///
/// Its Blend is how soon they go over: between two as far apart as the four
/// are in the mean, from an eighth of the one to an eighth of the other in
/// four times it. A Gaussian's change-over is its width squared over how far
/// apart the two lie, so the width is the geometric mean of the two.
///
/// It is thrown by a byte's step, so that it lies in no bands
/// ([ColorNoise.aBytesStep]), and once more by as many hundredths of one as
/// its Jitter says, each channel by numbers of its own: at a hundred the two
/// make a triangle, by which no grain swells and thins along the gradient
/// (Lipshitz, Wannamaker and Vanderkooy, "Quantization and dither: a
/// theoretical survey", 1992), and past it there is grain to see.
///
/// ↩️Till 2026-12-28 by one over how far off its place lies, squared
/// (Shepard, "A two-dimensional interpolation function for irregularly-spaced
/// data", 1968), and the blend's square more — past the places all four ran
/// into one mean of them —, and its throw one, so much wider. Read off After
/// Effects 2027 (2026-12-23) till the 26th (card effects-made-our-own-way):
/// mixed as they are stored, whose middle is a grey darker than any of the
/// four, a pixel by its corner. 「at blends of 20, 100 and 300: to a value a
/// byte cannot tell. Its Jitter throws each channel by a number of its own, as
/// many hundredths of a byte's step up or down.」 (🗣️유저 12-28, -Q1 of that
/// card: each such spot anew.)
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `four_colours.wgsl`,
/// from the same words.
library;

import 'dart:math' as math;

import 'argb_channels.dart';
import 'color_noise.dart';
import 'oklab.dart';
import 'pixel_law.dart';

final class FourColors {
  FourColors({
    required List<((double, double) place, int color)> of,
    required double blend,
    required double jitter,
  }) : _words = [
         for (final (place, _) in of) ...[_parted(place.$1), _parted(place.$2)],
         _goes([for (final (place, _) in of) place], blend),
         ColorNoise.aBytesStep,
         (ColorNoise.aBytesStep * jitter / 100).round(),
       ],
       _colors = [
         for (final (_, color) in of)
           oklabOf([
             for (final byte in [argbRed(color), argbGreen(color), argbBlue(color)])
               byte * 257,
           ]),
       ];

  /// How finely a place is held, so many to the pixel, and the farthest one.
  static const int _parts = 16;
  static const int _farthest = (1 << 20) - 1;

  /// What the four go in together.
  static const int _shares = 4096;

  /// What the throws are drawn for (`FOUR_DRAW`).
  static const int _draw = 0x34434F4C;

  static int _parted(double pixels) =>
      (pixels * _parts).round().clamp(-_farthest, _farthest);

  /// How soon a colour of [places] goes as its own lies farther, by [blend]:
  /// 2^48 over how much farther, squared, one lies that goes in half as much
  /// (`four_goes`).
  static int _goes(List<(double, double)> places, double blend) {
    var apart = 0.0;
    for (final (at, (x, y)) in places.indexed) {
      for (final (u, v) in places.skip(at + 1)) {
        apart += (x - u) * (x - u) + (y - v) * (y - v);
      }
    }
    // The root of the mean of the six ways between them.
    final squared = blend * math.sqrt(apart / 6);
    final half = 2 * squared * _parts * _parts * math.ln2;
    return half <= 0 ? _most : math.min((_whole / half).round(), _most);
  }

  static const int _whole = 0x1000000000000;
  static const int _most = 0xFFFFFFFF;

  /// The words its kernel reads before what it is laid by.
  final List<int> _words;

  /// Where the four lie in OKLab.
  final List<Oklab> _colors;

  /// It as its kernel reads it: [share] of it, of 65535, laid by the
  /// engine's [blend].
  List<int> words({required int blend, required int share}) => [
    ..._words,
    share,
    blend,
    ...oklabWords,
    for (final (:light, :red, :yellow) in _colors) ...[light, red, yellow],
  ];

  /// The colour of the pixel [at].
  WideColour shownAt(({int x, int y}) at) {
    final (x, y) = (at.x * _parts + _parts ~/ 2, at.y * _parts + _parts ~/ 2);
    final far = [
      for (var one = 0; one < 4; one += 1)
        _squared(x - _words[2 * one]) +
            _squared(y - _words[2 * one + 1]),
    ];
    final nearest = far.reduce(math.min);
    final goes = [for (final off in far) _goesIn(off - nearest)];
    final all = goes.reduce((a, b) => a + b);
    final [_, ...others] = [
      for (final go in goes) (go * _shares + all ~/ 2) ~/ all,
    ];
    // All of them together, whatever each was rounded by.
    final shares = [_shares - others.reduce((a, b) => a + b), ...others];
    int mixed(int Function(Oklab color) of) {
      var sum = _shares ~/ 2;
      for (final (one, share) in shares.indexed) {
        sum += share * of(_colors[one]);
      }
      return sum >> 12;
    }

    final [red, green, blue] = oklabColour((
      light: mixed((color) => color.light),
      red: mixed((color) => color.red),
      yellow: mixed((color) => color.yellow),
    ));
    var shown = (red: red, green: green, blue: blue);
    for (final (which, wide) in _words.skip(9).indexed) {
      shown = ColorNoise.thrownWide(
        wide,
        frame: _draw + which,
      ).through(shown.red, shown.green, shown.blue, at);
    }
    return shown;
  }

  /// How much a colour goes in whose place lies so much [farther], squared,
  /// than the nearest: the kernel's `four_goes`.
  int _goesIn(int farther) {
    final each = _words[8];
    // The product is more than an int holds: its low part first.
    final far =
        ((farther >> 24) * each + ((farther & 0xFFFFFF) * each >> 24)) >> 8;
    if (far >> 16 > 16) {
      return 0;
    }
    final on = far & 0xFFFF;
    final square = on * on >> 16;
    final cube = square * on >> 16;
    final part =
        65536 -
        (45426 * on >> 16) +
        (15261 * square >> 16) -
        (2603 * cube >> 16);
    return part >> (far >> 16);
  }

  static int _squared(int way) => way * way;
}
