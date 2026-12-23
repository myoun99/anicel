import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/color_noise.dart';

/// Grain as After Effects' Noise throws it, one pixel at a time — what the
/// engine's `noise.wgsl` runs, step for step, and the eyedropper reads.
void main() {
  /// What a grey of [ink] becomes at each pixel of 100 by 100.
  List<({int red, int green, int blue})> thrown(
    int ink, {
    double amount = 0.2,
    int frame = 0,
    bool eachChannel = true,
  }) {
    final noise = ColorNoise.of(
      amount,
      frame: frame,
      eachChannel: eachChannel,
    );
    return [
      for (var y = 0; y < 100; y += 1)
        for (var x = 0; x < 100; x += 1)
          noise.through(ink, ink, ink, (x: x, y: y)),
    ];
  }

  const middle = 32768;

  test('throws a colour half its amount up and half down, as often anywhere '
      'between', () {
    for (final (amount, reach) in [(0.2, 6553), (1.0, 32767)]) {
      final reds = [for (final made in thrown(middle, amount: amount)) made.red]
        ..sort();
      expect(reds.first, inInclusiveRange(middle - reach, middle - reach + 40));
      expect(reds.last, inInclusiveRange(middle + reach - 40, middle + reach));
      for (final part in [0.25, 0.5, 0.75]) {
        expect(
          reds[(reds.length * part).round()],
          closeTo(middle - reach + 2 * reach * part, reach * 0.05),
          reason: '$part of the way up at $amount',
        );
      }
    }
  });

  test('throws each channel by its own number, or all three by red\'s', () {
    final each = thrown(middle);
    final one = thrown(middle, eachChannel: false);
    expect([for (final made in one) made.red], [
      for (final made in each) made.red,
    ]);
    expect(one.every((made) => made.green == made.red), isTrue);
    expect(one.every((made) => made.blue == made.red), isTrue);
    expect(each.where((made) => made.green == made.red).length, lessThan(20));
    expect(each.where((made) => made.blue == made.red).length, lessThan(20));
    expect(each.where((made) => made.blue == made.green).length, lessThan(20));
  });

  test('another frame is another grain, and a frame\'s is always the same', () {
    expect(thrown(middle, frame: 7), thrown(middle, frame: 7));
    final of = thrown(middle, frame: 7);
    for (final frame in [0, 6, 8, -7]) {
      final other = thrown(middle, frame: frame);
      expect(
        [for (final (n, made) in of.indexed) made.red == other[n].red]
            .where((alike) => alike)
            .length,
        lessThan(20),
        reason: 'frame $frame beside 7',
      );
    }
  });

  // After Effects' own at an Amount of 100: over white half of what it
  // throws is white still, and none comes round (관제 2026-12-23).
  test('is held at black and at white', () {
    for (final ink in [0, 65535]) {
      final reds = [for (final made in thrown(ink)) made.red];
      final held = reds.where((red) => red == ink).length;
      expect(held, closeTo(5000, 250), reason: 'half of them, at $ink');
      expect(reds.every((red) => (red - ink).abs() <= 6554), isTrue);
    }
  });

  test('of no amount changes nothing', () {
    expect(thrown(1234, amount: 0).toSet(), {
      (red: 1234, green: 1234, blue: 1234),
    });
  });

  // 🚨A CUT'S GRAIN IS ITS PICTURE: the numbers a pixel is thrown by are
  // what a finished frame looks like, so another table of them is another
  // picture of every cut that has one.
  test('each pixel of each frame has the number it has', () {
    final noise = ColorNoise.of(1, frame: 24, eachChannel: true);
    expect(noise.words, [24, 65535, 1]);
    // Half the way down is thrown off, so this grey tells the number itself.
    const ink = 65535 ~/ 2;
    expect(
      [
        for (final (x, y) in [(0, 0), (1, 0), (0, 1), (-1, -1), (1919, 1079)])
          noise.through(ink, ink, ink, (x: x, y: y)),
      ],
      [
        (blue: 16613, green: 6294, red: 46365),
        (blue: 26058, green: 56228, red: 1342),
        (blue: 3068, green: 54694, red: 52908),
        (blue: 25202, green: 15930, red: 59018),
        (blue: 25613, green: 16474, red: 5013),
      ],
    );
  });
}
