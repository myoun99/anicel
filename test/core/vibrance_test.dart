import 'package:anicel/src/core/vibrance.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour made stronger where it is weak (`vibrance.dart`): how far is held
/// to what After Effects drew
/// (`the_colour_effects_draw_what_after_effects_drew_test.dart`), the
/// engine's to these steps
/// (`the_engine_changes_a_colour_as_the_eyedropper_reads_it_test.dart`).
void main() {
  List<int> through(List<int> colour, {double by = 0, double saturation = 0}) {
    final (:red, :green, :blue) = Vibrance(
      vibrance: by,
      saturation: saturation,
    ).through(colour[0], colour[1], colour[2]);
    return [red, green, blue];
  }

  test('a colour as strong as it goes is made no stronger, and a grey is one '
      'still', () {
    for (final by in [1.0, -1.0]) {
      expect(through([30000, 30000, 30000], by: by), [30000, 30000, 30000]);
      expect(through([0, 0, 0], by: by), [0, 0, 0]);
    }
    expect(through([40000, 0, 0], by: 1), [40000, 0, 0]);
    expect(through([40000, 0, 0], by: -1)[0], 40000);
    expect(through([40000, 0, 0], by: -1)[1], greaterThan(10000));
  });

  test('a skin is moved less than another colour as weak', () {
    int apart(List<int> colour, int high, int low) {
      final made = through(colour, by: 0.5);
      return made[high] - made[low];
    }

    final skin = apart([40000, 30000, 30000], 0, 2);
    final sky = apart([30000, 30000, 40000], 2, 0);
    expect(skin, greaterThan(10000));
    expect(sky - 10000, greaterThan((skin - 10000) * 3 ~/ 2));
  });

  test('a saturation is of the light, from a grey the blue is none of', () {
    expect(through([0, 0, 40000], saturation: -1), [0, 0, 0]);
    expect(through([40000, 40000, 0], saturation: -1), [40000, 40000, 40000]);
    expect(through([65535, 0, 0], saturation: 1), [65535, 0, 0]);
  });

  test('it is no change where neither is any', () {
    expect(Vibrance(vibrance: 0, saturation: 0).changesNothing, isTrue);
    expect(Vibrance(vibrance: .01, saturation: 0).changesNothing, isFalse);
    expect(Vibrance(vibrance: 0, saturation: -.01).changesNothing, isFalse);
    final words = Vibrance(vibrance: -1, saturation: .5).words;
    expect(words.sublist(0, 3), [-65536, 32768, 0]);
    expect(words, hasLength(259));
  });
}
