import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/drop_shadow.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/an_effect_sampled.dart';

/// fx Drop Shadow's lanes as the numbers the engine's ops take
/// (levels-shadow-and-choker-join-the-fx-list); what the engine makes of
/// them is a_picture_lies_over_its_shadow_test's and shadow_tests.rs's.
void main() {
  DropShadow of(Map<String, double> lanes) =>
      DropShadow.of(fx(EffectKind.dropShadow, lanes));

  /// In 1024ths of a pixel, to the right and down.
  (int, int) falls(double direction, double distance) {
    final shadow = of({
      'shadowDirection': direction,
      'shadowDistance': distance,
    });
    return (shadow.right, shadow.down);
  }

  test('as it is added: black at half, 5 pixels down to the right, as hard '
      'as it falls', () {
    final shadow = of(const {});
    expect(shadow.colour, 0);
    expect(shadow.share, 32768);
    // 3.5355 pixels.
    expect((shadow.right, shadow.down), (3620, 3620));
    expect(shadow.reach, 0);
    expect(shadow.isAlone, isFalse);
  });

  test('its colour is the engine\'s word of it, its share of 65535', () {
    final shadow = of({
      'shadowColor': 0xFF336699 + 0.0,
      'shadowOpacity': 100,
      'shadowOnly': 1,
    });
    expect(shadow.colour, 0x996633);
    expect(shadow.share, 65535);
    expect(shadow.isAlone, isTrue);
  });

  test('it falls up at 0 and clockwise, any turns round', () {
    expect(
      [for (final way in [0.0, 90.0, 180.0, 270.0]) falls(way, 10)],
      [(0, -10240), (10240, 0), (0, 10240), (-10240, 0)],
    );
    expect([falls(-90, 10), falls(450, 10)], [(-10240, 0), (10240, 0)]);
  });

  test('it falls as far as it is told, between two pixels too', () {
    expect([falls(90, 10.25), falls(90, 0.5)], [(10496, 0), (512, 0)]);
    // 14.1421 each way; half of 20, and 17.3205.
    expect(falls(135, 20), (14482, 14482));
    expect(falls(30, 20), (10240, -17736));
  });

  test('it reaches as far as it is soft', () {
    expect(
      [for (final by in [0.0, 2.5, 35.0]) of({'shadowSoftness': by}).reach],
      [0, 2.5, 35],
    );
  });
}
