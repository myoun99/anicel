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
    bool clipped = true,
  }) {
    final noise = ColorNoise.of(
      amount,
      frame: frame,
      eachChannel: eachChannel,
      clipped: clipped,
    );
    return [
      for (var y = 0; y < 100; y += 1)
        for (var x = 0; x < 100; x += 1)
          noise.through(ink, ink, ink, x: x, y: y),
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

  test('past black and white it stays there, or comes round from the other '
      'end', () {
    for (final (ink, back) in [(0, 65536), (65535, -65536)]) {
      final stays = thrown(ink);
      final round = thrown(ink, clipped: false);
      var came = 0;
      for (final (n, made) in round.indexed) {
        if (stays[n].red == ink && made.red != ink) {
          came += 1;
          expect((made.red - ink - back).abs(), lessThanOrEqualTo(6554));
        } else {
          expect(made.red, stays[n].red);
        }
      }
      expect(came, closeTo(5000, 250), reason: 'half of them, from $ink');
    }
  });

  test('of no amount changes nothing', () {
    expect(thrown(1234, amount: 0, clipped: false).toSet(), {
      (red: 1234, green: 1234, blue: 1234),
    });
  });

  // 🚨A CUT'S GRAIN IS ITS PICTURE: the numbers a pixel is thrown by are
  // what a finished frame looks like, so another table of them is another
  // picture of every cut that has one.
  test('each pixel of each frame has the number it has', () {
    final noise = ColorNoise.of(
      1,
      frame: 24,
      eachChannel: true,
      clipped: false,
    );
    expect(noise.words, [24, 65535, 3]);
    expect(
      [
        for (final (x, y) in [(0, 0), (1, 0), (0, 1), (-1, -1), (1919, 1079)])
          noise.through(0, 0, 0, x: x, y: y),
      ],
      [
        (blue: 49382, green: 39063, red: 13598),
        (blue: 58827, green: 23461, red: 34111),
        (blue: 35837, green: 21927, red: 20141),
        (blue: 57971, green: 48699, red: 26251),
        (blue: 58382, green: 49243, red: 37782),
      ],
    );
  });
}
