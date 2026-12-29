import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/channel_arithmetic.dart';

/// fx Arithmetic's sums (`channel_arithmetic.dart`), each worked out by hand
/// from what its word means.
void main() {
  double byte(
    ChannelSum sum,
    double number,
    int value, {
    bool clips = true,
  }) => ChannelArithmetic(sum, number, clips: clips).of(value / 255) * 255;

  test('each sum of 197 and 60, and of 41 and 200', () {
    // 197 is 11000101, 60 is 00111100, 41 is 00101001, 200 is 11001000.
    const comes = {
      ChannelSum.and: (4.0, 8.0),
      ChannelSum.or: (253.0, 233.0),
      ChannelSum.xor: (249.0, 225.0),
      ChannelSum.add: (255.0, 241.0),
      ChannelSum.subtract: (137.0, 0.0),
      ChannelSum.difference: (137.0, 159.0),
      ChannelSum.minimum: (60.0, 41.0),
      ChannelSum.maximum: (197.0, 200.0),
      ChannelSum.blockAbove: (0.0, 41.0),
      ChannelSum.blockBelow: (197.0, 0.0),
      ChannelSum.slice: (255.0, 0.0),
      ChannelSum.multiply: (46.3529, 32.1569),
      ChannelSum.screen: (210.6471, 208.8431),
    };
    expect(comes.keys, ChannelSum.values);
    for (final MapEntry(key: sum, value: (high, low)) in comes.entries) {
      expect(byte(sum, 60, 197), closeTo(high, 1e-4), reason: '$sum of 197');
      expect(byte(sum, 200, 41), closeTo(low, 1e-4), reason: '$sum of 41');
    }
  });

  test('a value that is the number is neither above it nor below', () {
    expect(byte(ChannelSum.blockAbove, 128, 128), closeTo(128, 1e-9));
    expect(byte(ChannelSum.blockAbove, 128, 129), 0);
    expect(byte(ChannelSum.blockBelow, 128, 128), closeTo(128, 1e-9));
    expect(byte(ChannelSum.blockBelow, 128, 127), 0);
    expect(byte(ChannelSum.slice, 128, 128), 0);
    expect(byte(ChannelSum.slice, 128, 129), 255);
  });

  test('unclipped, what is past an end comes round from the other', () {
    double round(ChannelSum sum, double number, int value) =>
        byte(sum, number, value, clips: false);
    expect(round(ChannelSum.add, 60, 197), closeTo(1, 1e-9));
    expect(round(ChannelSum.add, 1, 255), 0);
    expect(round(ChannelSum.add, 58, 197), closeTo(255, 1e-9));
    expect(round(ChannelSum.subtract, 200, 41), closeTo(97, 1e-9));
    expect(round(ChannelSum.subtract, 41, 41), 0);
    // A sum that goes past neither is what it was.
    expect(round(ChannelSum.screen, 60, 197), closeTo(210.6471, 1e-4));
  });

  test('a value between two bytes is the byte it is nearest', () {
    const ten = ChannelArithmetic(ChannelSum.add, 10, clips: true);
    double of(double value) => ten.of(value / 255) * 255;
    expect(of(100.4), closeTo(110, 1e-9));
    expect(of(100.6), closeTo(111, 1e-9));
  });

  test('a number between two bytes is one to every sum but the bits\'', () {
    expect(byte(ChannelSum.add, 10.5, 100), closeTo(110.5, 1e-9));
    expect(byte(ChannelSum.or, 10.4, 0), closeTo(10, 1e-9));
    expect(byte(ChannelSum.or, 10.6, 0), closeTo(11, 1e-9));
  });

  test('what changes none: each sum with the number that leaves a value '
      'itself, and no sum with another', () {
    bool none(ChannelSum sum, double number) =>
        ChannelArithmetic(sum, number, clips: true).changesNone;
    const leaves = {
      ChannelSum.and: 255.0,
      ChannelSum.or: 0.0,
      ChannelSum.xor: 0.0,
      ChannelSum.add: 0.0,
      ChannelSum.subtract: 0.0,
      ChannelSum.difference: 0.0,
      ChannelSum.minimum: 255.0,
      ChannelSum.maximum: 0.0,
      ChannelSum.blockAbove: 255.0,
      ChannelSum.blockBelow: 0.0,
      ChannelSum.multiply: 255.0,
      ChannelSum.screen: 0.0,
    };
    for (final sum in ChannelSum.values) {
      for (final number in [0.0, 120.0, 255.0]) {
        // Nothing is below 0 or above 255, and what is 0 is blocked to it.
        expect(
          none(sum, number),
          number == leaves[sum],
          reason: '$sum with $number',
        );
      }
    }
    // The first byte alone changes, and the last alone.
    expect(none(ChannelSum.maximum, 1), isFalse);
    expect(none(ChannelSum.minimum, 254), isFalse);
  });
}
