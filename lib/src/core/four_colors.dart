/// FOUR COLOURS OF FOUR PLACES — fx 4-Color Gradient as one pixel's law, by
/// where its middle lies: each colour goes in by one over how far off its
/// place lies, squared (Shepard, "A two-dimensional interpolation function
/// for irregularly-spaced data", 1968), and the blend's square more. They
/// mix in OKLab, as CSS Color 4 §12 has colours mixed: as light between two
/// as those are, and no muddier.
///
/// It is thrown by a byte's step, so that it lies in no bands
/// ([ColorNoise.aBytesStep]), and as many hundredths more as its Jitter
/// says, each channel by a number of its own.
///
/// ↩️Read off After Effects 2027 (2026-12-23) till 2026-12-26 (card
/// effects-made-our-own-way): mixed as they are stored, whose middle is a
/// grey darker than any of the four, a pixel by its corner.
/// 「at blends of 20, 100 and 300: to a value a byte cannot tell. Its Jitter
/// throws each channel by a number of its own, as many hundredths of a byte's
/// step up or down.」 ⚠️The blend's square and the Jitter's hundredths are the
/// same still, and Shepard says nothing of either.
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
         _parted(blend).clamp(1, _farthest),
         (ColorNoise.aBytesStep * (1 + jitter / 100)).round(),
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
            _squared(y - _words[2 * one + 1]) +
            _squared(_words[8]),
    ];
    final whole = far.reduce(math.min) << 15;
    final goes = [for (final off in far) whole ~/ off];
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
    return ColorNoise.thrownWide(
      _words[9],
      frame: _draw,
    ).through(red, green, blue, at);
  }

  static int _squared(int way) => way * way;
}
