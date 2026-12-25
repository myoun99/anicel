import 'package:anicel/src/core/photo_filter.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour through a coloured glass (`photo_filter.dart`): what each of
/// After Effects' own lets through is held to what it drew
/// (`the_colour_effects_draw_what_after_effects_drew_test.dart`), the
/// engine's to these steps
/// (`the_engine_changes_a_colour_as_the_eyedropper_reads_it_test.dart`).
void main() {
  List<int> through(PhotoFilter glass, List<int> colour) {
    final (:red, :green, :blue) = glass.through(
      colour[0],
      colour[1],
      colour[2],
    );
    return [red, green, blue];
  }

  PhotoFilter glass(
    List<double> lets, {
    double density = 1,
    bool keeps = false,
  }) => PhotoFilter(lets, density: density, keepsBrightness: keeps);

  test('one that lets all through, or has no density, is none', () {
    const identity = [65536, 0, 0, 0, 65536, 0, 0, 0, 65536];
    expect(glass([1, 1, 1]).words.sublist(0, 9), identity);
    expect(glass([.2, .5, .9], density: 0).words.sublist(0, 9), identity);
    expect(
      glass([.2, .5, .9], keeps: true).words.sublist(9, 11),
      [1, 0],
      reason: 'that it keeps the brightness, then its light',
    );
    expect(glass([1, 1, 1]).words, hasLength(267));
  });

  test('one that lets half the light through leaves the half of every light',
      () {
    // Half the light is 2^(−1/2.4) of the value, 0.74915.
    final made = through(glass([.5, .5, .5]), [65535, 40000, 20000]);
    for (final (value, was) in [(made[0], 65535), (made[1], 40000)]) {
      expect(value, closeTo(was * .74915, 12));
    }
    expect(made[2], closeTo(20000 * .74915, 30));
    expect(
      through(glass([0, 0, 0], keeps: true), [65535, 0, 0]),
      [19661, 19661, 19661],
      reason: 'black, as bright as red was',
    );
  });

  test('white through one of a colour is that colour', () {
    for (final (argb, colour) in [
      (0xFF3366E6, [51, 102, 230]),
      (0xFFEC8A00, [236, 138, 0]),
    ]) {
      final made = through(
        PhotoFilter.of(argb, density: 1, keepsBrightness: false),
        [65535, 65535, 65535],
      );
      for (final (at, channel) in made.indexed) {
        expect(channel, closeTo(colour[at] * 257, 40), reason: '$argb $at');
      }
    }
    // One AE keeps as a colour — #AC7A33 — is that one by sRGB's light, not
    // the power's: (x + 0.055) / 1.055 of each.
    final sepia = through(
      glass(PhotoGlass.sepia.through),
      [65535, 65535, 65535],
    );
    expect(
      [for (final channel in sepia) (channel / 257).round()],
      [176, 129, 62],
    );
  });

  test('there are twenty, in the order of the menu', () {
    expect(PhotoGlass.values, hasLength(20));
    expect(PhotoGlass.values.map((glass) => glass.name).toSet(), hasLength(20));
    expect(
      {for (final glass in PhotoGlass.values) glass.through.join(' ')},
      hasLength(20),
    );
  });
}
