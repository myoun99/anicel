import 'package:anicel/src/core/black_and_white.dart';
import 'package:flutter_test/flutter_test.dart';

/// A grey by what colour it is (`black_and_white.dart`), each number here
/// worked out by hand — those of the engine's own test (`greys_tests.rs`).
void main() {
  const each = [0.5, 0.25, -0.5, 1.5, 3.0, -0.25];

  List<int> through(List<int> colour, {List<double> shares = each, int? tint}) {
    final (:red, :green, :blue) = BlackAndWhite(
      shares,
      tint: tint,
    ).through(colour[0], colour[1], colour[2]);
    return [red, green, blue];
  }

  test('a grey is the lowest channel, and so much of the two colours it is '
      'of', () {
    for (final (colour, grey) in [
      ([60000, 40000, 20000], 20000 + 5000 + 10000),
      ([40000, 60000, 20000], 20000 + 5000 - 10000),
      ([20000, 60000, 40000], 20000 + 30000 - 10000),
      ([60000, 20000, 40000], 20000 - 5000 + 10000),
      ([21000, 20000, 22000], 20000 - 250 + 3000),
      ([20000, 21000, 22000], 20000 + 1500 + 3000),
      ([30000, 30000, 30000], 30000),
      ([0, 0, 30000], 65535),
    ]) {
      expect(through(colour), [grey, grey, grey], reason: '$colour');
    }
    expect(
      through([60000, 20000, 20000], shares: const [-2, 0, 0, 0, 0, 0]),
      [0, 0, 0],
    );
  });

  test('a tint is its hue as bright as the grey', () {
    // Red is as bright as 0.3 of white, 19661 of 65536.
    List<int> red(int grey) =>
        through([grey, grey, grey], tint: 0xFFFF0000);
    expect(red(19661), [65535, 0, 0]);
    expect(red(0), [0, 0, 0]);
    expect(red(65535), [65535, 65535, 65535]);
    // 20339 brighter, its red is 20339 past white: all three 25535 of
    // 45874 as far from 40000.
    expect(red(40000), [65535, 29056, 29056]);
  });

  test('its words are the six and the tint', () {
    expect(BlackAndWhite(each).words, [
      32768,
      16384,
      -32768,
      98304,
      196608,
      -16384,
      0,
    ]);
    expect(
      BlackAndWhite(each, tint: 0xFFE1D3B3).words.last,
      1 << 24 | 0xB3D3E1,
    );
  });
}
