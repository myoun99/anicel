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
    expect((shadow.right, shadow.down), (3, 3));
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
      [(0, -10), (10, 0), (0, 10), (-10, 0)],
    );
    expect([falls(-90, 10), falls(450, 10)], [(-10, 0), (10, 0)]);
  });

  // 🔬After Effects 2027, 2026-12-23.
  test('it falls whole pixels, what is past the last left out, as After '
      'Effects\' does', () {
    expect([falls(90, 10.25), falls(90, 10.5)], [(10, 0), (10, 0)]);
    expect(
      [falls(135, 5), falls(135, 10), falls(135, 20)],
      [(3, 3), (7, 7), (14, 14)],
    );
    expect(falls(30, 20), (9, -17));

  });

  test('its Gaussian is After Effects\' of each Softness', () {
    for (final (softness, sigma) in [
      (5.0, 1.44),
      (10.0, 2.38),
      (25.0, 5.27),
      (50.0, 9.97),
    ]) {
      expect(
        of({'shadowSoftness': softness}).reach / 3,
        closeTo(sigma, 0.04),
        reason: 'at $softness',
      );
    }
  });
}
