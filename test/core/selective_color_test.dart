import 'package:anicel/src/core/selective_color.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour's inks moved by its groups (`selective_color.dart`), held to what
/// a group is asked and what lies between two.
void main() {
  const none = (cyan: 0.0, magenta: 0.0, yellow: 0.0, black: 0.0);
  const one = 65535;

  SelectiveColor only(Map<ColourGroup, InkMove> by, {bool whole = true}) =>
      SelectiveColor([
        for (final group in ColourGroup.values) by[group] ?? none,
      ], ofTheWhole: whole);

  test('it changes nothing where no ink moves, or its black undoes it', () {
    expect(only(const {}).changesNothing, isTrue);
    expect(
      only(const {
        ColourGroup.blues: (cyan: 0.5, magenta: 0.5, yellow: 0.5, black: -0.5),
      }).changesNothing,
      isTrue,
    );
    for (final group in ColourGroup.values) {
      expect(
        only({
          group: (cyan: 0, magenta: 0, yellow: 0.01, black: 0),
        }).changesNothing,
        isFalse,
        reason: group.name,
      );
    }
  });

  test('each of the six goes by its own group, and one between two by as much '
      'of either', () {
    const less = (cyan: 0.0, magenta: 0.0, yellow: 0.0, black: 0.5);
    const six = {
      ColourGroup.reds: [one, 0, 0],
      ColourGroup.yellows: [one, one, 0],
      ColourGroup.greens: [0, one, 0],
      ColourGroup.cyans: [0, one, one],
      ColourGroup.blues: [0, 0, one],
      ColourGroup.magentas: [one, 0, one],
    };
    for (final MapEntry(key: own, value: [r, g, b]) in six.entries) {
      for (final group in ColourGroup.values) {
        final (:red, :green, :blue) = only({group: less}).through(r, g, b);
        for (final (was, now) in [(r, red), (g, green), (b, blue)]) {
          expect(
            now,
            closeTo(group == own ? was / 2 : was, 40),
            reason: '${own.name} by ${group.name}',
          );
        }
      }
    }
    // An orange of (255, 128, 0) lies 0.11193 to the red and 0.14834 to the
    // yellow in OKLab: 0.61182 of the red's place and 0.35930 of the
    // yellow's together. What is left is as light as 0.73189, 0.46378 white.
    for (final (group, share) in const [
      (ColourGroup.reds, 0.61182),
      (ColourGroup.yellows, 0.35930),
      (ColourGroup.greens, 0.0),
      (ColourGroup.whites, 0.02888 * 0.46378),
      (ColourGroup.neutrals, 0.02888 * 0.53622),
      (ColourGroup.blacks, 0.0),
    ]) {
      final goes = one - only({group: less}).through(one, 32896, 0).red;
      expect(goes / one, closeTo(share / 2, 0.0006), reason: group.name);
    }
    // A purple is stronger than what lies on the line between its two: they
    // are all of it, and no more.
    final purple = [
      for (final group in ColourGroup.values)
        (one - only({group: less}).through(40960, 0, one).blue) / one * 2,
    ];
    expect(purple[4] + purple[5], closeTo(1, 0.0006));
    expect(purple[4], inInclusiveRange(0.3, 0.7));
    expect(purple.skip(6), everyElement(closeTo(0, 0.0006)));
  });

  test('a grey goes by how light it looks', () {
    const more = (cyan: -1.0, magenta: -1.0, yellow: -1.0, black: 0.0);
    int lighter(ColourGroup group, int grey) =>
        only({group: more}).through(grey, grey, grey).red - grey;
    expect(lighter(ColourGroup.blacks, 0), one);
    expect(lighter(ColourGroup.neutrals, 0), 0);
    // 12000 of 65535 looks 0.30396 as light as white: 0.39208 black.
    expect(lighter(ColourGroup.blacks, 12000) / one, closeTo(0.39208, 0.001));
    expect(lighter(ColourGroup.neutrals, 12000) / one, closeTo(0.60792, 0.001));
    expect(lighter(ColourGroup.whites, 12000), 0);
    expect(lighter(ColourGroup.reds, 12000), closeTo(0, 40));
  });
}
