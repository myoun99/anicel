import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:anicel/src/core/gradient_noise.dart';
import 'package:anicel/src/core/let_go.dart';
import 'package:anicel/src/core/stirred_about.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨HOW FAR A STIR READS A PIXEL FROM IS SAID IN ONE PLACE, AND THE ENGINE
/// GOES BY IT (card a-wide-turbulent-displace-is-refused-by-the-engine,
/// 2026-12-29): so here it is held to the noise itself.
void main() {
  /// What a slope of a corner comes to at the most over [across] and [down]
  /// of it: one points 5/4 · (1 − p²) one way and 5/4 · (2p − p²) the other,
  /// 0 ≤ p ≤ 1, to any side.
  double most(double across, double down) =>
      across + down == 0 ? 0 : 1.25 * (across + down * down / (across + down));

  double faded(double t) => t * t * t * (t * (6 * t - 15) + 10);
  double rises(double t) => 30 * t * t * (1 - t) * (1 - t);

  /// The highest a noise is and the steepest it goes across, of every slope
  /// there is at the eight corners round a place, over a cell's places.
  (double, double) farthest() {
    var (high, steep) = (0.0, 0.0);
    const each = 40;
    for (var i = 0; i <= each; i += 1) {
      for (var j = 0; j <= each; j += 1) {
        for (var k = 0; k <= each / 2; k += 1) {
          final place = [i / each, j / each, k / each];
          var (all, slope) = (0.0, 0.0);
          for (var corner = 0; corner < 8; corner += 1) {
            final off = [
              for (var way = 0; way < 3; way += 1)
                (place[way] - (corner >> way & 1)).abs(),
            ];
            double share(int way) => faded(1 - off[way]);
            final others = share(1) * share(2);
            // Nine sixteenths of five quarters into time.
            all +=
                share(0) * others * (most(off[0], off[1]) + .703125 * off[2]);
            // What it weighs less a little farther from it, and what it
            // rises there.
            final less = rises(off[0]) * others;
            slope +=
                most(
                  (share(0) * others - less * off[0]).abs(),
                  less * off[1],
                ) +
                .703125 * less * off[2];
          }
          high = math.max(high, all);
          steep = math.max(steep, slope);
        }
      }
    }
    return (high, steep);
  }

  /// How far across a stir of [kind] says it reads a pixel from.
  int said(StirKind kind, {double amount = 100, double size = 1000}) =>
      StirredAbout(
        kind,
        GradientNoise(turns: 0),
        paper: const Rect.fromLTWH(0, 0, 1920, 1080),
        amount: amount,
        size: size,
        offset: (0, 0),
        deep: 1,
        seed: 0,
        pins: Pinning.none,
      ).words[13];

  test('a pixel is read from no farther than a stir says, and that is no '
      'more than a hundredth over', () {
    final (high, steep) = farthest();
    for (final (kind, most) in [
      (StirKind.turbulent, high),
      (StirKind.horizontal, high),
      (StirKind.bulge, steep * 3 / 8),
      (StirKind.twist, steep * 3 / 8),
    ]) {
      final far = said(kind);
      expect(far, greaterThan(most * 100000), reason: '$kind');
      expect(far, lessThan(most * 101000), reason: '$kind');
      // And the pixel after the one it falls on.
      expect(said(kind, amount: 0), 2, reason: '$kind');
    }
    expect(said(StirKind.vertical), 2);
  });
}
