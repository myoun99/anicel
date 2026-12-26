import 'package:anicel/src/core/color_steps.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour cut to steps (`color_steps.dart`), each number here worked out
/// by hand — those of the engine's own test (`steps_tests.rs`), and the
/// words the app makes.
void main() {
  List<int> through(ColorSteps steps, List<int> colour) {
    final (:red, :green, :blue) = steps.through(
      colour[0],
      colour[1],
      colour[2],
    );
    return [red, green, blue];
  }

  const white = [65535, 65535, 65535];
  const black = [0, 0, 0];

  test('a threshold is white from just past its level on — white itself at '
      'the whole of it, and black never', () {
    expect(ColorSteps.threshold(0.5).words, [0, 32768]);
    expect(ColorSteps.threshold(0).words, [0, 1]);
    expect(ColorSteps.threshold(1).words, [0, 65535]);
    // Red is as bright as 13933 of 65535, green as 46871, blue as 4732.
    for (final (colour, bright) in [
      ([65535, 0, 0], 13933),
      ([0, 65535, 0], 46871),
      ([0, 0, 65535], 4732),
    ]) {
      ColorSteps at(int level) => ColorSteps.threshold(level / 65535);
      expect(through(at(bright - 1), colour), white, reason: '$colour');
      expect(through(at(bright), colour), black, reason: '$colour');
    }
  });

  test('a posterize puts each channel on the step its share falls in, one '
      'where two meet as After Effects does', () {
    expect(ColorSteps.posterize(7).words, [1, 7]);
    expect([
      for (final levels in [1, 300]) ColorSteps.posterize(levels).words[1],
    ], [2, 255]);
    final three = ColorSteps.posterize(3);
    expect(through(three, [21844, 21845, 43690]), [0, 32768, 32768]);
    expect(through(three, [43700, 65535, 0]), [65535, 65535, 0]);
    expect(
      through(ColorSteps.posterize(2), [32766, 32767, 20000]),
      [0, 65535, 0],
    );
  });
}
