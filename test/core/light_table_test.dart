import 'package:anicel/src/core/light_table.dart';
import 'package:flutter_test/flutter_test.dart';

/// A channel's value as light and back (`light_table.dart`).
void main() {
  test('a value comes back out of its light', () {
    for (var value = 0; value <= 65535; value += 1) {
      final back = LightTable.srgb.valueOf(LightTable.srgb.lightOf(value));
      if (back != value) {
        fail('$value came back $back');
      }
    }
  });

  test('each curve is what it is named for, one at one', () {
    // Half a value is 0.21404 of the light by sRGB's, an eighth by a cube.
    expect(LightTable.srgb.lightOf(32768) / wholeLight, closeTo(.21404, 2e-4));
    expect(LightTable.cube.lightOf(32768) / wholeLight, closeTo(.125, 2e-4));
    for (final table in [LightTable.srgb, LightTable.cube]) {
      expect((table.lightOf(0), table.lightOf(65535)), (0, wholeLight));
      expect(table.valueOf(wholeLight + 1), 65535);
      expect(table.words, hasLength(257));
    }
    // Straight near black.
    expect(srgbLight(0.04), 0.04 / 12.92);
  });

  test('a light is shown by the value it came of, to the last bit but a few',
      () {
    for (var at = 0; at <= 1000; at += 1) {
      final value = at / 1000;
      expect(srgbValue(srgbLight(value)), closeTo(value, 1e-7));
    }
    // Half of all the light, and a light past white.
    expect(srgbValue(0.5), closeTo(0.735357, 1e-6));
    expect(srgbValue(2), closeTo(1.353256, 1e-6));
  });

  test('a part of a light is as much of it as the share says', () {
    expect(lightPart(wholeLight, 1 << 16), wholeLight);
    expect(lightPart(12345678, 1 << 16), 12345678);
    expect(lightPart(1000000, 1 << 15), 500000);
    expect(lightPart(wholeLight, 7 << 16), 7 * wholeLight);
    expect(lightPart(4095, 1 << 15), 2048);
  });
}
