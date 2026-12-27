import 'package:anicel/src/core/argb_channels.dart';
import 'package:anicel/src/core/color_change.dart';
import 'package:flutter_test/flutter_test.dart';

/// The colour changes, held against what is worked out beside them: the
/// colours in doubles off Ottosson's own figures, how much is chosen by
/// hand.
void main() {
  // 0.58728 light, 0.16667 strong, its hue at 33.37 degrees; and 0.55220,
  // 0.20213 and 264.29.
  const brick = 0xFFCC4D33;
  const blue = 0xFF3366E6;
  const brown = 0xFF783C28;
  const grey = 0xFF808080;
  const white = 0xFFFFFFFF;
  const black = 0xFF000000;

  ColorChange by(
    ColorChoice choice, {
    int chosen = brick,
    double tolerance = 1,
    double softness = 0,
    double hue = 0,
    double lightness = 0,
    double saturation = 0,
    bool inverted = false,
    bool shown = false,
  }) => ColorChange.by(
    chosen: chosen,
    choice: choice,
    tolerance: tolerance,
    softness: softness,
    hueDegrees: hue,
    lightness: lightness,
    saturation: saturation,
    inverted: inverted,
    showsTheChoice: shown,
  );

  ColorChange to({
    int from = brick,
    int made = blue,
    double hue = 1,
    double light = 1,
    double strong = 1,
    double softness = 0,
    bool setsLight = false,
    bool setsStrength = false,
    bool transforms = false,
    bool shown = false,
  }) => ColorChange.to(
    from: from,
    to: made,
    hueTolerance: hue,
    lightnessTolerance: light,
    saturationTolerance: strong,
    softness: softness,
    light: setsLight,
    saturated: setsStrength,
    transforms: transforms,
    showsTheChoice: shown,
  );

  List<double> through(ColorChange change, int colour) {
    final made = change.through(
      argbRed(colour) * 257,
      argbGreen(colour) * 257,
      argbBlue(colour) * 257,
    );
    return [made.red / 257, made.green / 257, made.blue / 257];
  }

  /// To half a byte: as near as the strongest a screen has is met.
  void makes(
    ColorChange change,
    int from,
    List<double> bytes, {
    String? said,
    double off = 0.5,
  }) {
    final made = through(change, from);
    for (var channel = 0; channel < 3; channel += 1) {
      expect(
        made[channel],
        closeTo(bytes[channel], off),
        reason: '${said ?? from.toRadixString(16)}: $made, not $bytes',
      );
    }
  }

  /// How much of [colour] is chosen, of 255.
  double chosen(ColorChange change, int colour) {
    final [red, green, blue] = through(change, colour);
    expect((red, red), (green, blue), reason: 'a choice is a grey');
    return red;
  }

  test('turned, a colour is as light and as strong as it was — or the '
      'strongest a screen has', () {
    makes(by(ColorChoice.rgb, hue: 90), brick, [108.02, 137.44, 0]);
    makes(by(ColorChoice.rgb, hue: 180), brick, [0, 139.69, 161.05]);
    makes(by(ColorChoice.rgb, hue: -60), brick, [180.07, 79.52, 165.51]);
    makes(by(ColorChoice.rgb, hue: 90), brown, [63.82, 88.59, 30.05]);
    makes(by(ColorChoice.rgb, hue: 90), grey, [128, 128, 128]);
  });

  test('lighter and darker it goes straight to white and to black', () {
    makes(
      by(ColorChoice.rgb, lightness: 0.3),
      brick,
      [224.76, 133.58, 113.35],
    );
    makes(by(ColorChoice.rgb, lightness: -0.5), brick, [77.64, 24.25, 13.31]);
    makes(by(ColorChoice.rgb, lightness: 1), brick, [255, 255, 255], off: 0);
    makes(by(ColorChoice.rgb, lightness: -1), brick, [0, 0, 0], off: 0);
  });

  test('its strength taken away it is a grey as light, and given it twice as '
      'strong at the most', () {
    makes(by(ColorChoice.rgb, saturation: -1), brick, [124.28, 124.28, 124.28]);
    makes(by(ColorChoice.rgb, saturation: -0.5), brick, [167.99, 105.79, 91.79]);
    makes(by(ColorChoice.rgb, saturation: 1), brick, [222.86, 48.15, 0]);
    makes(by(ColorChoice.rgb, saturation: 1), blue, [35.06, 93.11, 255]);
    makes(by(ColorChoice.rgb, saturation: 1), grey, [128, 128, 128]);
  });

  // Of the way through the colours' cube, √3 of 255: 0.15 of it is 66.25
  // bytes, and √(3 · 38²) 65.8, √(3 · 39²) 67.5.
  test('by red, green and blue a colour is chosen by how far through their '
      'cube it lies', () {
    int off(int by) => brick - by * 0x10000 + by * 0x101;
    final change = by(ColorChoice.rgb, tolerance: 0.15, shown: true);
    expect([for (final at in [0, 38, 39]) chosen(change, off(at))], [
      255, 255, 0, //
    ]);
    // Black is 223.95 off: 157.7 past the reach of a fade 220.8 wide, 0.714
    // of the way, and 1 − (3 · 0.714² − 2 · 0.714³) is 0.198.
    final fades = by(
      ColorChoice.rgb,
      tolerance: 0.15,
      softness: 0.5,
      shown: true,
    );
    expect(chosen(fades, black), closeTo(50.6, 0.3));
    expect(
      chosen(
        by(
          ColorChoice.rgb,
          tolerance: 0.15,
          softness: 0.5,
          inverted: true,
          shown: true,
        ),
        black,
      ),
      closeTo(255 - 50.6, 0.3),
    );
  });

  // Red's hue lies 4.1 degrees from it, yellow's 76.4, green's 109.1 and
  // cyan's 161.4 (CSS Color 4: 29.23, 109.77, 142.50, 194.77).
  test('by hue, by how far round it lies: a share of half the way, a grey as '
      'far from every one', () {
    List<double> within(double tolerance) => [
      for (final colour in const [
        0xFFFF0000,
        0xFF400000,
        0xFFFFFF00,
        0xFF00FF00,
        0xFF00FFFF,
        grey,
        white,
      ])
        chosen(by(ColorChoice.hue, tolerance: tolerance, shown: true), colour),
    ];
    expect(within(0.02), everyElement(0));
    expect(within(0.026), [255, 255, 0, 0, 0, 0, 0]);
    expect(within(0.33), [255, 255, 0, 0, 0, 0, 0]);
    expect(within(0.34), [255, 255, 0, 0, 0, 255, 255]);
    expect(within(0.43), [255, 255, 255, 0, 0, 255, 255]);
    expect(within(0.61), [255, 255, 255, 255, 0, 255, 255]);
    expect(within(1), everyElement(255));
  });

  // 0.16667 of 0.4 is 0.4167.
  test('by hue, fading over its softness past the tolerance, and no farther '
      'than half the way round', () {
    ColorChange within(double tolerance, double softness) => by(
      ColorChoice.hue,
      tolerance: tolerance,
      softness: softness,
      shown: true,
    );
    // 93.38 degrees round, 1.4553 across: 0.6262 of the way from what 54
    // degrees are across, 0.9080, to what 126 are, 1.7820.
    expect(chosen(within(0.3, 0.4), 0xFF99CC33), closeTo(80.24, 0.6));
    // 161.56, 1.9741 across: 0.7357 of the way from 144's 1.9021 to 2.
    expect(chosen(within(0.8, 0.5), 0xFF33CCCC), closeTo(43.95, 0.6));
  });

  test('by hue and strength, whatever the lightness', () {
    for (final colour in const [black, grey, white]) {
      expect(
        [
          for (final tolerance in const [0.415, 0.418])
            chosen(
              by(ColorChoice.chroma, tolerance: tolerance, shown: true),
              colour,
            ),
        ],
        [0, 255],
      );
    }
  });

  test('of no tolerance the colour named itself is chosen, and no other', () {
    for (final choice in ColorChoice.values) {
      final none = by(choice, tolerance: 0, shown: true);
      expect(chosen(none, brick), 255, reason: '$choice');
      expect(chosen(none, 0xFFCC4D38), 0, reason: '$choice');
    }
    final none = to(hue: 0, light: 0, strong: 0, shown: true);
    expect([chosen(none, brick), chosen(none, 0xFFCC4D38)], [255, 0]);
  });

  test('made another: its hue, and its lightness and strength where those '
      'are set', () {
    makes(to(), brick, [72.71, 117.86, 222.16]);
    makes(to(), brown, [54.11, 77.53, 128.46]);
    makes(to(), grey, [128, 128, 128]);
    makes(to(setsStrength: true), brown, [18.08, 61.53, 187.46]);
    makes(to(setsLight: true), brown, [87.54, 113.09, 166.94]);
    for (final colour in const [brick, brown, grey, white]) {
      makes(
        to(setsLight: true, setsStrength: true),
        colour,
        [51, 102, 230],
      );
    }
    makes(to(made: grey), brick, [124.28, 124.28, 124.28], said: 'to a grey');
  });

  test('moved as far as the one is from the other', () {
    final all = to(setsLight: true, setsStrength: true, transforms: true);
    makes(all, brick, [51, 102, 230]);
    makes(all, brown, [0, 71.81, 125.25]);
    makes(to(transforms: true), brick, [72.71, 117.86, 222.16]);
    makes(to(transforms: true), brown, [60.25, 75.78, 128.47]);
    makes(
      to(from: grey, transforms: true),
      brown,
      [120, 60, 40],
      said: 'from a grey there is no turn',
    );
  });

  // A grey lies half of 1 across from a hue, 0.16667 from the strength of
  // brick, and white 0.41272 from its lightness: of tolerances of a whole
  // (1, 0.4, 1) shares of 0.5, 0.4167 and 0.41272, √(their squares) 0.7711.
  test('by hue, strength and lightness together, across the three', () {
    expect(chosen(to(shown: true), white), 255);
    // 0.7711 lies 0.5422 into a fade over the last half: 1 − (3 · 0.2940 −
    // 2 · 0.1594) is 0.4368.
    expect(
      chosen(to(softness: 0.5, shown: true), white),
      closeTo(0.4368 * 255, 0.6),
    );
    expect(chosen(to(hue: 0.33, shown: true), white), 0, reason: 'its hue');
    expect(chosen(to(light: 0.41, shown: true), white), 0);
    expect(chosen(to(strong: 0.415, shown: true), white), 0);
  });

  test('all but one colour left goes to the grey as light', () {
    ColorChange leave(double amount) => ColorChange.leave(
      kept: brick,
      choice: ColorChoice.rgb,
      tolerance: 0.15,
      softness: 0,
      amount: amount,
    );
    makes(leave(1), brick, [204, 77, 51], off: 0);
    makes(leave(1), blue, [114.03, 114.03, 114.03]);
    makes(leave(0.5), blue, [84.02, 112.53, 173.41]);
    expect(leave(0).changesNothing, isTrue);
    expect(leave(0.01).changesNothing, isFalse);
  });

  test('a whole turn, or none, changes nothing', () {
    expect(by(ColorChoice.rgb).changesNothing, isTrue);
    expect(by(ColorChoice.rgb, hue: -720).changesNothing, isTrue);
    expect(by(ColorChoice.rgb, hue: 1).changesNothing, isFalse);
    expect(by(ColorChoice.rgb, shown: true).changesNothing, isFalse);
    expect(by(ColorChoice.rgb, lightness: 0.01).changesNothing, isFalse);
    expect(by(ColorChoice.rgb, saturation: 0.01).changesNothing, isFalse);
    expect(to().changesNothing, isFalse);
  });
}
