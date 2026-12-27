import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/grain.dart';
import 'package:anicel/src/core/pixel_law.dart' show WideColour;

/// Grain as fx Noise throws it, one pixel at a time — what the engine's
/// `noise.wgsl` runs, step for step, and the eyedropper reads.
void main() {
  /// What [ink] becomes at each pixel of 100 by 100.
  List<WideColour> thrown(
    List<int> ink, {
    double amount = 0.2,
    int frame = 0,
    bool coloured = false,
  }) {
    final grain = Grain(amount, frame: frame, coloured: coloured);
    final [r, g, b] = ink;
    return [
      for (var y = 0; y < 100; y += 1)
        for (var x = 0; x < 100; x += 1) grain.through(r, g, b, (x: x, y: y)),
    ];
  }

  /// How far each of [made] lies from [ink], of black to white, by channel.
  List<List<double>> throws(List<int> ink, List<WideColour> made) => [
    for (final (:red, :green, :blue) in made)
      [
        (red - ink[0]) / 65535,
        (green - ink[1]) / 65535,
        (blue - ink[2]) / 65535,
      ],
  ];

  double mean(Iterable<double> of) =>
      of.fold(0.0, (sum, by) => sum + by) / of.length;

  const grey = [32768, 32768, 32768];
  const slate = [20000, 34000, 46000];

  // The sum of four each as likely anywhere as anywhere (Irwin, Hall): as
  // widely spread as the root of a third of a quarter of its farthest, and a
  // byte's 256 steps, 255 apart, a hair more.
  const spread = 0.2898;

  test('throws each channel by a bell, near far oftener than far, and no '
      'farther than its amount either way', () {
    for (final (amount, ink) in [(0.2, grey), (0.3, slate), (0.45, grey)]) {
      final made = throws(ink, thrown(ink, amount: amount, coloured: true));
      for (var c = 0; c < 3; c += 1) {
        final by = [for (final each in made) each[c] / amount];
        expect(mean(by), closeTo(0, 0.01), reason: '$ink at $amount, $c');
        expect(
          math.sqrt(mean(by.map((by) => by * by))),
          closeTo(spread, 0.006),
        );
        final most = by.map((by) => by.abs()).reduce(math.max);
        expect(most, inInclusiveRange(0.8, 1.00001));
        final near = by.where((by) => by.abs() < 0.4).length / by.length;
        expect(near, closeTo(0.828, 0.015));
      }
    }
  });

  test('an amount of all goes from black to white and back', () {
    // The farthest there is: every one of the four at its end.
    int farthest(int ink) {
      final grain = Grain(1, frame: 0, coloured: false);
      var most = 0;
      for (var y = 0; y < 300; y += 1) {
        for (var x = 0; x < 300; x += 1) {
          final made = grain.through(ink, ink, ink, (x: x, y: y));
          most = math.max(most, (made.red - ink).abs());
        }
      }
      return most;
    }

    expect([farthest(0), farthest(65535)], everyElement(greaterThan(58000)));
  });

  // 🗣️관제 2026-12-28, of a grain in OKLab: 「고른 면의 평균 색이 옮겨 간
  // 것처럼 보입니다」. A flat of these keeps its colour but for what is held
  // back at black and at white: of 255, the part of a bell 44 of it wide
  // that lies past either.
  test('a flat colour is what it was in the mean', () {
    for (final coloured in [false, true]) {
      for (final (ink, off) in const [
        ([120, 60, 40], [0.0, 1.8, 4.4]),
        ([80, 120, 200], [0.6, 0.0, -2.3]),
        ([250, 215, 90], [-15.3, -4.4, 0.3]),
      ]) {
        final wide = [for (final of255 in ink) of255 * 257];
        final by = throws(wide, thrown(wide, amount: 0.6, coloured: coloured));
        for (var c = 0; c < 3; c += 1) {
          expect(
            mean(by.map((by) => by[c])) * 255,
            closeTo(off[c], 1.5),
            reason: '$ink, $c, coloured $coloured',
          );
        }
      }
    }
  });

  test('a grey stays one, and a coloured one throws all three, each by its '
      'own number', () {
    final one = throws(slate, thrown(slate));
    for (final [red, green, blue] in one) {
      expect([green, blue], everyElement(closeTo(red, 1e-9)));
    }
    final each = throws(slate, thrown(slate, coloured: true));
    expect([for (final by in each) by[0]], [for (final by in one) by[0]]);
    final all = math.pow(0.2 * spread, 2);
    for (final (first, second) in [(0, 1), (0, 2), (1, 2)]) {
      expect(
        mean(each.map((by) => by[first] * by[second])) / all,
        closeTo(0, 0.05),
      );
    }
  });

  test('another frame is another grain, and a frame\'s is always the same', () {
    final of = thrown(grey, frame: 7);
    expect(thrown(grey, frame: 7), of);
    for (final frame in [0, 6, 8, -7]) {
      final other = thrown(grey, frame: frame);
      final alike = [
        for (final (n, made) in of.indexed)
          if (made.red == other[n].red) n,
      ];
      expect(alike.length, lessThan(60), reason: 'frame $frame beside 7');
    }
  });

  test('is held at black and at white, and none comes round', () {
    for (final ink in [0, 65535]) {
      final reds = [for (final made in thrown([ink, ink, ink])) made.red];
      final held = reds.where((red) => red == ink).length;
      expect(held, inInclusiveRange(4800, 5200));
      expect(reds.every((red) => (red - ink).abs() <= 13107), isTrue);
    }
  });

  // 🚨A CUT'S GRAIN IS ITS PICTURE: the numbers a pixel is thrown by are
  // what a finished frame looks like, so another table of them is another
  // picture of every cut that has one.
  test('each pixel of each frame has the number it has', () {
    final grain = Grain(0.5, frame: 24, coloured: true);
    expect(grain.words, [24, 32768, 1]);
    final [r, g, b] = slate;
    expect(
      [
        for (final (x, y) in [(0, 0), (1, 0), (0, 1), (-1, -1), (1919, 1079)])
          grain.through(r, g, b, (x: x, y: y)),
      ],
      const [
        (red: 22570, green: 25455, blue: 44908),
        (red: 11262, green: 50512, blue: 49598),
        (red: 19486, green: 33229, blue: 54609),
        (red: 27260, green: 31045, blue: 42338),
        (red: 13318, green: 40746, blue: 47991),
      ],
    );
  });
}
