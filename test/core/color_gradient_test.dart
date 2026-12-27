import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/color_gradient.dart';

/// A gradient as fx Gradient Ramp lays it, one pixel at a time — what the
/// engine's `gradient.wgsl` runs, step for step, and the eyedropper reads.
void main() {
  /// How far along the way a pixel lies, of 255: from black to white, over
  /// ink of another colour — each thrown by a byte's step, half of it either
  /// way.
  double greyAt(
    (int, int) at, {
    required (double, double) from,
    required (double, double) to,
    bool round = false,
  }) {
    final made = ColorGradient.between(
      from,
      to,
      startColor: 0xFF000000,
      endColor: 0xFFFFFFFF,
      round: round,
      share: 1,
      scatter: 0,
    ).through(2313, 51400, 19789, (x: at.$1, y: at.$2));
    expect((made.green, made.blue), (made.red, made.red), reason: '$at a grey');
    return made.red / 257;
  }

  Matcher near(double told) => closeTo(told, 0.51);

  test('goes straight along its way, each pixel where its middle is, and '
      'past either end is that end\'s', () {
    double across(int x, int y) =>
        greyAt((x, y), from: (0.5, 9), to: (100.5, 9));
    for (final (x, grey) in const [
      (-7, 0.0),
      (0, 0.0),
      (1, 2.55),
      (2, 5.1),
      (50, 127.5),
      (99, 252.45),
      (100, 255.0),
      (300, 255.0),
    ]) {
      expect(across(x, 0), near(grey), reason: '$x');
      expect(across(x, 200), near(grey), reason: '$x, whatever lies across');
    }
    // 30 across and 40 down: 50 long.
    double slanted(int x, int y) =>
        greyAt((x, y), from: (10.5, 20.5), to: (40.5, 60.5));
    expect(slanted(16, 28), near(51));
    expect(slanted(24, 22), near(51));
  });

  test('goes round its start by how far a pixel is from it', () {
    for (final (x, y, grey) in const [
      (100, 100, 0.0),
      (103, 96, 25.5),
      (94, 108, 51.0),
      (130, 140, 255.0),
      (0, 0, 255.0),
    ]) {
      expect(
        greyAt((x, y), from: (100.5, 100.5), to: (100.5, 150.5), round: true),
        near(grey),
        reason: '($x, $y)',
      );
    }
  });

  test('starts between two pixels as well as on one', () {
    for (final (x, grey) in const [(10, 0.0), (11, 191.25), (12, 255.0)]) {
      expect(greyAt((x, 0), from: (10.75, 0), to: (11.75, 0)), near(grey));
    }
  });

  test('of no length is the colour it starts at, whatever the shape', () {
    for (final round in [false, true]) {
      expect(
        greyAt((300, 7), from: (7, 7), to: (7, 7), round: round),
        near(0),
      );
    }
  });

  test('takes each channel its own way, and lies over the pixel\'s own '
      'colour as much as its share says', () {
    ({int red, int green, int blue}) at(double share) => ColorGradient.between(
      (0.5, 0),
      (100.5, 0),
      startColor: 0xFFC8003C,
      endColor: 0xFF00643C,
      round: false,
      share: share,
      scatter: 0,
    ).through(100 * 257, 100 * 257, 100 * 257, (x: 50, y: 0));
    void isNear(({int red, int green, int blue}) of, List<double> told) {
      for (final (n, channel) in [of.red, of.green, of.blue].indexed) {
        expect(channel / 257, near(told[n]));
      }
    }

    isNear(at(1), [100, 50, 60]);
    isNear(at(0.2), [100, 90, 92]);
    expect(at(0), (red: 25700, green: 25700, blue: 25700));
  });

  test('is thrown as far along its way as it is told, any place there as '
      'likely as another', () {
    List<double> thrown(double scatter, {bool round = false}) {
      final made = ColorGradient.between(
        (0.5, 0.5),
        (256.5, 0.5),
        startColor: 0xFF000000,
        endColor: 0xFFFFFFFF,
        round: round,
        share: 1,
        scatter: scatter,
      );
      return [
        for (var y = 80; y < 176; y += 1)
          for (var x = 80; x < 176; x += 1)
            made.through(0, 0, 0, (x: x, y: y)).red / 65535 * 256 -
                (round ? math.sqrt(x * x + y * y) : x),
      ];
    }

    double mean(Iterable<num> of) => of.fold(0.0, (a, b) => a + b) / of.length;
    for (final round in [false, true]) {
      // Round, what lies past its end is all of it: none there here.
      for (final scatter in round ? const [1.0, 7.5] : const [1.0, 7.5, 60.0]) {
        final off = thrown(scatter, round: round);
        final reason = '$scatter, round: $round';
        // Of any as likely as another from one end to the other, the root of
        // the mean square is the one's third's.
        expect(
          math.sqrt(mean([for (final at in off) at * at])),
          closeTo(scatter / math.sqrt(3), 0.08 + scatter * 0.01),
          reason: reason,
        );
        expect(mean(off), closeTo(0, 0.02 + scatter * 0.02), reason: reason);
        expect(
          off.map((at) => at.abs()).reduce(math.max),
          inInclusiveRange(scatter * 0.99, scatter + 0.52),
          reason: reason,
        );
      }
      expect(
        thrown(0, round: round).map((at) => at.abs()).reduce(math.max),
        lessThan(0.52),
      );
    }
  });

  test('a colour a byte has is thrown to no other', () {
    final flat = ColorGradient.between(
      (0, 0),
      (90, 40),
      startColor: 0xFF1234FE,
      endColor: 0xFF1234FE,
      round: false,
      share: 1,
      scatter: 9,
    );
    final low = <int>{};
    for (var x = 0; x < 3000; x += 1) {
      final (:red, :green, :blue) = flat.through(0, 0, 0, (x: x, y: x ~/ 7));
      expect([
        for (final channel in [red, green, blue]) (channel / 257).round(),
      ], [0x12, 0x34, 0xFE]);
      low.add(red - 0x12 * 257);
    }
    expect((low.reduce(math.min), low.reduce(math.max)), (-128, 128));
  });

  test('is told the engine in 256ths of a pixel, no farther than its sums '
      'hold', () {
    final told = ColorGradient.between(
      (-1.5, 1e9),
      (3, -1e9),
      startColor: 0xFF112233,
      endColor: 0xFFAABBCC,
      round: true,
      share: 0.5,
      scatter: 100,
    ).words;
    expect(told, [
      0xFFFFFE80,
      (1 << 28) - 1,
      768,
      (1 << 32) - (1 << 28) + 1,
      0x332211,
      0xCCBBAA,
      1,
      32768,
      25600,
      256,
    ]);
    for (final round in [false, true]) {
      expect(
        greyAt((0, 0), from: (-1e9, -1e9), to: (1e9, 1e9), round: round),
        near(127.5),
        reason: 'half way between two ends out of reach',
      );
    }
  });
}
