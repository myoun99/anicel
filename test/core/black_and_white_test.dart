import 'package:anicel/src/core/argb_channels.dart';
import 'package:anicel/src/core/black_and_white.dart';
import 'package:anicel/src/core/oklab.dart';
import 'package:anicel/src/core/six_hues.dart';
import 'package:flutter_test/flutter_test.dart';

/// A grey by what colour it is (`black_and_white.dart`), held to what each
/// of the six is asked to be, and what lies between them to the two it lies
/// between.
void main() {
  /// Reds, yellows, greens, cyans, blues and magentas, no two alike.
  const each = [0.5, 0.25, 0.1, 0.9, 0.3, 0.7];
  const six = [
    [255, 0, 0],
    [255, 255, 0],
    [0, 255, 0],
    [0, 255, 255],
    [0, 0, 255],
    [255, 0, 255],
  ];

  /// [colour] and what comes of it, of 255.
  List<double> through(
    List<int> colour, {
    List<double> greys = each,
    int? tint,
  }) {
    final (:red, :green, :blue) = BlackAndWhite(
      greys,
      tint: tint,
    ).through(colour[0] * 257, colour[1] * 257, colour[2] * 257);
    return [red / 257, green / 257, blue / 257];
  }

  Matcher greyOf(double level, {double within = 0.1}) =>
      everyElement(closeTo(level, within));

  test('the six lie where it has them', () {
    for (final (at, colour) in six.indexed) {
      final lies = oklabOf([for (final channel in colour) channel * 257]);
      final (red, yellow) = SixHues.corners[at];
      expect(lies.red / 16, closeTo(red, 0.6), reason: '$colour');
      expect(lies.yellow / 16, closeTo(yellow, 0.6), reason: '$colour');
    }
  });

  test('each of the six comes out the grey it is asked to be, and a grey '
      'itself', () {
    for (final (at, colour) in six.indexed) {
      expect(through(colour), greyOf(255 * each[at]), reason: '$colour');
    }
    for (final grey in [0, 1, 30, 90, 200, 255]) {
      expect(through([grey, grey, grey]), greyOf(grey * 1.0));
    }
  });

  // A half's light is 0.21404 and 128's 0.21586: 0.04620 the two, which
  // 60.63 shows; a tenth's 0.01002, and 0.00216, which 7.12 shows.
  test('a darker one is as much darker as it is', () {
    expect(through([128, 0, 0]), greyOf(60.63));
    expect(through([0, 128, 0]), greyOf(7.12));
  });

  test('what lies between two is between what they are made, and nothing '
      'jumps on the way round', () {
    for (var at = 0; at < 6; at += 1) {
      final (from, to) = (six[at], six[(at + 1) % 6]);
      var last = through(from)[0];
      for (var on = 1; on <= 255; on += 1) {
        final grey = through([
          for (var c = 0; c < 3; c += 1)
            from[c] + (to[c] - from[c]) * on ~/ 255,
        ])[0];
        expect((grey - last).abs(), lessThan(4), reason: '$from $on');
        last = grey;
      }
      expect(last, closeTo(255 * each[(at + 1) % 6], 0.1));
    }
  });

  test('a grey past an end is cut there', () {
    expect(through([255, 0, 0], greys: [3, 0, 0, 0, 0, 0]), greyOf(255));
    expect(through([255, 0, 0], greys: [-2, 1, 1, 1, 1, 1]), greyOf(0));
    // A red so dark that one three times white comes out no white: three's
    // light is 12.83 of white's, and 40's 0.02122.
    expect(
      through([40, 0, 0], greys: [3, 0, 0, 0, 0, 0]),
      greyOf(142.4, within: 0.5),
    );
  });

  test('a tint is its hue, as light as the grey', () {
    const tint = 0xFFE1D3B3;
    Oklab lies(List<double> of) =>
        oklabOf([for (final channel in of) (channel * 257).round()]);
    final own = lies([
      argbRed(tint) * 1.0,
      argbGreen(tint) * 1.0,
      argbBlue(tint) * 1.0,
    ]);
    for (final grey in [30, 90, 160]) {
      final made = lies(through([grey, grey, grey], tint: tint));
      final light = lies([grey * 1.0, grey * 1.0, grey * 1.0]).light;
      expect(made.light, closeTo(light, 60));
      expect(made.red / made.light, closeTo(own.red / own.light, 1e-3));
      expect(made.yellow / made.light, closeTo(own.yellow / own.light, 1e-3));
    }
    expect(through([0, 0, 0], tint: tint), [0, 0, 0]);
    expect(through([255, 255, 255], tint: tint), greyOf(255));
    expect(through([90, 90, 90], tint: 0xFF000000), greyOf(90));
  });
}
