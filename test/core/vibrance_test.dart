import 'dart:math' as math;

import 'package:anicel/src/core/oklab.dart';
import 'package:anicel/src/core/vibrance.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour made stronger where it is weak (`vibrance.dart`), told by where
/// it lies in OKLab before and after.
void main() {
  List<int> through(List<int> colour, {double by = 0, double saturation = 0}) {
    final (:red, :green, :blue) = Vibrance(
      vibrance: by,
      saturation: saturation,
    ).through(colour[0], colour[1], colour[2]);
    return [red, green, blue];
  }

  /// The colour [strong] of OKLab's one from a grey 0.6 light, its hue at
  /// [degrees].
  List<int> lying(double strong, double degrees) => oklabColour((
    light: (0.6 * oklabOne).round(),
    red: (strong * math.cos(degrees * math.pi / 180) * oklabOne).round(),
    yellow: (strong * math.sin(degrees * math.pi / 180) * oklabOne).round(),
  ));

  /// How many times as strong the one there comes out, its hue and how light
  /// it is held to what they were.
  double times(
    double strong,
    double degrees, {
    double by = 0,
    double saturation = 0,
  }) {
    final was = oklabOf(lying(strong, degrees));
    final is_ = oklabOf(
      through(lying(strong, degrees), by: by, saturation: saturation),
    );
    expect(is_.light, closeTo(was.light, 40));
    expect(
      (is_.red * was.yellow - is_.yellow * was.red) /
          oklabChroma(was) /
          oklabOne,
      closeTo(0, 2e-4),
      reason: 'its hue',
    );
    return oklabChroma(is_) / oklabChroma(was);
  }

  test('a saturation makes each as many times as strong', () {
    for (final degrees in [55.0, 145.0, 235.0, 325.0]) {
      expect(times(0.04, degrees, saturation: 1), closeTo(2, 0.01));
      expect(times(0.08, degrees, saturation: -0.25), closeTo(0.75, 0.01));
    }
    expect(through([0, 0, 65535], saturation: -1), [
      // 0.45201 light, whose cube 0.09235 is all a grey's light: 85.68.
      for (var channel = 0; channel < 3; channel += 1) closeTo(85.68 * 257, 30),
    ]);
  });

  // 0.04 and 0.08 are a tenth and a fifth of 0.4.
  test('a vibrance the more the weaker one is, and none at 0.4', () {
    for (final degrees in [145.0, 235.0, 325.0]) {
      expect(times(0.04, degrees, by: 1), closeTo(1.9, 0.01));
      expect(times(0.08, degrees, by: 0.5), closeTo(1.4, 0.01));
      expect(times(0.08, degrees, by: -1), closeTo(0.2, 0.01));
    }
    // Blue, 0.3132 strong: 0.217 of the way left.
    final blue = oklabOf(through([0, 0, 65535], by: -1));
    expect(oklabChroma(blue) / oklabOne, closeTo(0.3132 * 0.783, 1e-3));
  });

  // The cosine of 30 degrees is the root of 3/4, its fourth power 9/16.
  test('a skin\'s hue goes half as far, and one near it nearly so', () {
    expect(times(0.04, 55, by: 1), closeTo(1.45, 0.01));
    expect(times(0.04, 55, by: -1), closeTo(0.55, 0.01));
    for (final degrees in [25.0, 85.0]) {
      expect(
        times(0.04, degrees, by: 1),
        closeTo(1 + 0.9 * (1 - 9 / 32), 0.01),
      );
    }
  });

  test('the two are laid one on the other', () {
    expect(
      times(0.04, 235, by: 0.5, saturation: 0.5),
      closeTo(1.45 * 1.5, 0.01),
    );
  });

  test('a grey is one still, and it is no change where neither is any', () {
    for (final by in [1.0, -1.0]) {
      for (var grey = 0; grey < 65536; grey += 257) {
        expect(
          through([grey, grey, grey], by: by, saturation: by),
          everyElement(closeTo(grey, 10)),
        );
      }
    }
    // The strongest a screen has, to a byte.
    expect(through([65535, 0, 0], by: 1), [
      closeTo(65535, 257),
      closeTo(0, 257),
      closeTo(0, 257),
    ]);
    for (final colour in [
      [1, 0, 65535],
      [12345, 54321, 33333],
    ]) {
      // A third of a byte, as OKLab has it back.
      expect(through(colour), [
        for (final channel in colour) closeTo(channel, 86),
      ]);
    }
    expect(Vibrance(vibrance: 0, saturation: 0).changesNothing, isTrue);
    expect(Vibrance(vibrance: .01, saturation: 0).changesNothing, isFalse);
    expect(Vibrance(vibrance: 0, saturation: -.01).changesNothing, isFalse);
    final words = Vibrance(vibrance: -1, saturation: .5).words;
    expect(words.sublist(0, 3), [-65536, 32768, 0]);
    expect(words, hasLength(2 + 2 * 257));
  });
}
