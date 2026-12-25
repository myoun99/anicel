import 'package:anicel/src/services/simple_choke.dart';
import 'package:flutter_test/flutter_test.dart';

/// fx Simple Choker's lane as the numbers the engine's ops take
/// (levels-shadow-and-choker-join-the-fx-list); what the engine makes of
/// them is a_matte_is_choked_where_after_effects_chokes_it_test's and
/// choke_tests.rs's.
void main() {
  // Whole levels as After Effects has them, each cut down to its own.
  test('a matte is cut an eighth of the way up from what it is choked of, '
      'the closer the farther it is choked', () {
    for (final (matte, low, high) in [
      (0.1, 0, 255),
      (0.5, 31, 255),
      (1.0, 127, 255),
      (5.0, 203, 242),
      (20.0, 218, 227),
      (100.0, 222, 223),
      (-0.1, 0, 255),
      (-0.5, 0, 224),
      (-1.0, 0, 128),
      (-5.0, 12, 51),
      (-20.0, 27, 36),
      (-100.0, 31, 32),
    ]) {
      final choke = SimpleChoke.of(matte);
      expect((choke.low, choke.high), (low, high), reason: 'at $matte');
    }
  });

  // Up to 5, whole weights: 71 beside 255 at 1; 205, 103 and 22 at 5 —
  // variances 142/397 and 1630/915, twice each. Past it a softness's, twice.
  test('its Gaussian is as wide as After Effects\' own blurs, whichever way '
      'it is choked', () {
    for (final (matte, sigma) in [
      (0.0, 0.0),
      (0.01, 0.0),
      (1.0, 0.84579),
      (5.0, 1.88755),
      (20.0, 5.98806),
      (100.0, 26.81777),
    ]) {
      for (final way in [matte, -matte]) {
        expect(
          SimpleChoke.of(way).reach / 3,
          closeTo(sigma, 1e-4),
          reason: 'at $way',
        );
      }
    }
  });
}
