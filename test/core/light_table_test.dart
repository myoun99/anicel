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
    // A 2.4th power's first places are a few steps of light apart.
    for (var value = 0; value <= 65535; value += 1) {
      final back = LightTable.power.valueOf(LightTable.power.lightOf(value));
      if ((back - value).abs() > (value < 1024 ? 5 : 1)) {
        fail('$value came back $back');
      }
    }
  });

  test('each curve is what it is named for, one at one', () {
    // Half a value is 0.21404 of the light by sRGB's, 0.18946 by the power.
    expect(LightTable.srgb.lightOf(32768) / wholeLight, closeTo(.21404, 2e-4));
    expect(LightTable.power.lightOf(32768) / wholeLight, closeTo(.18946, 2e-4));
    for (final table in [LightTable.srgb, LightTable.power]) {
      expect((table.lightOf(0), table.lightOf(65535)), (0, wholeLight));
      expect(table.valueOf(wholeLight + 1), 65535);
      expect(table.words, hasLength(257));
    }
    // Straight near black.
    expect(srgbLight(0.04), 0.04 / 12.92);
  });

  test('a part of a light is as much of it as the share says', () {
    expect(lightPart(wholeLight, 1 << 16), wholeLight);
    expect(lightPart(12345678, 1 << 16), 12345678);
    expect(lightPart(1000000, 1 << 15), 500000);
    expect(lightPart(wholeLight, 7 << 16), 7 * wholeLight);
    expect(lightPart(4095, 1 << 15), 2048);
  });
}
