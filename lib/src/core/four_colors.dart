/// FOUR COLOURS OF FOUR PLACES — After Effects' 4-Color Gradient as one
/// pixel's law, by where it lies: each colour goes in by one over how far
/// off its place lies, squared, and the blend's square more.
///
/// 🔬Read off After Effects 2027 (검증 2026-12-23, on
/// what-moves-the-pixels-joins-the-fx-list), on a square paper and a wide
/// one, at blends of 20, 100 and 300: to a value a byte cannot tell. Its
/// Jitter throws each channel by a number of its own, as many hundredths of
/// a byte's step up or down.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `four_colours.wgsl`,
/// from the same words.
library;

import 'dart:math' as math;

import 'argb_channels.dart';
import 'color_noise.dart';
import 'pixel_law.dart';

final class FourColors {
  FourColors({
    required List<((double, double) place, int color)> of,
    required double blend,
    required double jitter,
  }) : _words = [
         for (final (place, _) in of) ...[_parted(place.$1), _parted(place.$2)],
         for (final (_, color) in of) argbAsRgbWord(color),
         _parted(blend).clamp(1, _farthest),
         (2 * jitter / 100 * 257).round(),
       ];

  /// How finely a place is held, so many to the pixel, and the farthest one.
  static const int _parts = 16;
  static const int _farthest = (1 << 20) - 1;

  /// What the throws are drawn for (`FOUR_DRAW`).
  static const int _draw = 0x34434F4C;

  static int _parted(double pixels) =>
      (pixels * _parts).round().clamp(-_farthest, _farthest);

  /// The words its kernel reads before what it is laid by.
  final List<int> _words;

  /// It as its kernel reads it: [share] of it, of 65535, laid by the
  /// engine's [blend].
  List<int> words({required int blend, required int share}) => [
    ..._words,
    share,
    blend,
  ];

  /// The colour of the pixel [at].
  WideColour shownAt(({int x, int y}) at) {
    final far = [
      for (var one = 0; one < 4; one += 1)
        _squared(at.x * _parts - _words[2 * one]) +
            _squared(at.y * _parts - _words[2 * one + 1]) +
            _squared(_words[12]),
    ];
    final whole = far.reduce(math.min) << 15;
    final goes = [for (final off in far) whole ~/ off];
    final all = goes.reduce((a, b) => a + b);
    int channel(int shift) {
      var sum = 0;
      for (var one = 0; one < 4; one += 1) {
        sum += goes[one] * ((_words[8 + one] >> shift) & 0xff);
      }
      return sum ~/ all * 257 + (sum % all * 257 + all ~/ 2) ~/ all;
    }

    return ColorNoise.thrownWide(
      _words[13],
      frame: _draw,
    ).through(channel(0), channel(8), channel(16), at);
  }

  static int _squared(int way) => way * way;
}
