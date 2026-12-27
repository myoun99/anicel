import 'dart:math' as math;

import 'package:anicel/src/core/oklab.dart';
import 'package:flutter_test/flutter_test.dart';

/// OKLab in the engine's integers, held against its author's own figures.
void main() {
  List<int> wide(int red, int green, int blue) => [
    red * 257, green * 257, blue * 257, //
  ];
  double of(int part) => part / oklabOne;

  // Ottosson's and CSS Color 4's, to five places.
  test('the primaries, white and a grey lie where the published figures '
      'have them', () {
    for (final ((red, green, blue), light, a, b) in const [
      ((255, 0, 0), 0.62796, 0.22486, 0.12585),
      ((0, 255, 0), 0.86644, -0.23389, 0.17950),
      ((0, 0, 255), 0.45201, -0.03246, -0.31153),
      ((204, 77, 51), 0.58728, 0.13919, 0.09168),
      ((128, 128, 128), 0.59987, 0.0, 0.0),
      ((255, 255, 255), 1.0, 0.0, 0.0),
      ((0, 0, 0), 0.0, 0.0, 0.0),
    ]) {
      final at = oklabOf(wide(red, green, blue));
      final said = '($red, $green, $blue)';
      expect(of(at.light), closeTo(light, 3e-5), reason: said);
      expect(of(at.red), closeTo(a, 3e-5), reason: said);
      expect(of(at.yellow), closeTo(b, 3e-5), reason: said);
    }
  });

  test('every colour comes back as it was, to a third of a byte', () {
    for (var red = 0; red < 256; red += 15) {
      for (var green = 0; green < 256; green += 15) {
        for (var blue = 0; blue < 256; blue += 15) {
          final was = wide(red, green, blue);
          final is_ = oklabColour(oklabOf(was));
          for (var channel = 0; channel < 3; channel += 1) {
            expect(is_[channel], closeTo(was[channel], 85), reason: '$was');
          }
        }
      }
    }
  });

  // Half a turn from red there is a hue no screen has as strong: the
  // strongest it has is (0, 153.88, 171.78), worked in doubles — met to a
  // 1024th of the way, a byte where a screen is darkest.
  test('what a screen has not comes to the strongest it has of that hue, as '
      'light', () {
    final red = oklabOf(wide(255, 0, 0));
    final made = oklabColour((
      light: red.light,
      red: -red.red,
      yellow: -red.yellow,
    ));
    for (final (channel, byte) in const [0, 153.88, 171.78].indexed) {
      expect(made[channel] / 257, closeTo(byte, 1), reason: '$made');
    }
    final at = oklabOf(made);
    expect(of(at.light), closeTo(of(red.light), 2e-3));
    expect(
      math.atan2(at.yellow, at.red),
      closeTo(math.atan2(-red.yellow, -red.red), 5e-3),
    );
  });

  test('past white there is white, and past black black', () {
    expect(
      oklabColour((light: oklabOne, red: 0, yellow: 0)),
      [65535, 65535, 65535],
    );
    expect(oklabColour((light: 0, red: 0, yellow: 0)), [0, 0, 0]);
    expect(
      oklabColour((light: oklabOne, red: 40000, yellow: -9000)),
      [65535, 65535, 65535],
      reason: 'no colour is as light as white but white',
    );
  });
}
