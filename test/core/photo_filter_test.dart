import 'dart:math' as math;

import 'package:anicel/src/core/photo_filter.dart';
import 'package:flutter_test/flutter_test.dart';

/// A colour through a coloured glass (`photo_filter.dart`), against what is
/// worked out by hand; the engine's is held to these steps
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
    List<double> holds, {
    double density = 1,
    bool keeps = false,
  }) => PhotoFilter(holds, density: density, keepsBrightness: keeps);

  List<int> shares(PhotoFilter glass) => glass.words.sublist(0, 3);

  test('one that holds nothing back, or has no density, is none', () {
    const identity = [65536, 65536, 65536];
    expect(shares(glass([0, 0, 0])), identity);
    expect(shares(glass([.2, .5, .9], density: 0)), identity);
    expect(
      glass([.2, .5, .9], keeps: true).words.sublist(3, 5),
      [1, 0],
      reason: 'that it keeps the brightness, then its light',
    );
    expect(glass([0, 0, 0]).words, hasLength(261));
  });

  test('an absorbance of one lets a tenth of the light through, two a '
      'hundredth, and half the density the root of it', () {
    expect(shares(glass([1, 2, 0])), [6554, 655, 65536]);
    expect(shares(glass([1, 2, 0], density: .5)), [20724, 6554, 65536]);
  });

  test('one that lets half the light through leaves the half of every light',
      () {
    // By sRGB's curve, in doubles; 0.30103 is the logarithm of two.
    final half = glass([.30103, .30103, .30103]);
    final made = through(half, [65535, 40000, 20000]);
    for (final (at, value) in const [48191.6, 29062.0, 14078.9].indexed) {
      expect(made[at], closeTo(value, 12));
    }
    expect(
      through(glass([9, 9, 9], keeps: true), [65535, 0, 0]),
      [19661, 19661, 19661],
      reason: 'black, as bright as red was',
    );
  });

  test('white through one of a colour is that colour, but where that has '
      'none of a light: a hundredth of it goes through', () {
    for (final (argb, colour) in [
      (0xFF3366E6, [51, 102, 230]),
      (0xFFEC8A00, [236, 138, 25.4]),
    ]) {
      final made = through(
        PhotoFilter.of(argb, density: 1, keepsBrightness: false),
        [65535, 65535, 65535],
      );
      for (final (at, channel) in made.indexed) {
        expect(channel, closeTo(colour[at] * 257, 40), reason: '$argb $at');
      }
    }

  });

  test('a glass that turns a lamp\'s light by so many mired does so whatever '
      'the lamp, and back again by as many less', () {
    // Planck's light at 611.4, 549.1 and 464.2 nm by Wien's law, of a lamp
    // of 5500 K and of one of 3400: 112 mired apart. The one through a
    // Wratten 85 is the other, but for how much of all of it there is.
    double light(double wave, double kelvin) =>
        math.exp(-1.438777e7 / (wave * kelvin));
    final [red, green, blue] = [
      for (final wave in const [611.4, 549.1, 464.2])
        light(wave, 1e6 / (1e6 / 5500 + 112)) / light(wave, 5500),
    ];
    expect(shares(glass(PhotoGlass.warming85.holds)), [
      65536,
      closeTo(green / red * 65536, 1),
      closeTo(blue / red * 65536, 1),
    ]);
    final [warm, cool] = [
      PhotoGlass.warmingLba.holds,
      PhotoGlass.coolingLbb.holds,
    ];
    for (var at = 0; at < 3; at += 1) {
      expect(warm[at] + cool[at], closeTo(warm[2], 1e-9), reason: 'a grey');
    }
  });

  test('a deep glass is two of a plain one, and water holds red back', () {
    for (final (deep, plain) in const [
      (PhotoGlass.deepRed, PhotoGlass.red),
      (PhotoGlass.deepBlue, PhotoGlass.blue),
      (PhotoGlass.deepYellow, PhotoGlass.yellow),
    ]) {
      expect(deep.holds, [for (final one in plain.holds) 2 * one]);
    }
    // e to the -1.32, -0.2825 and -0.0505.
    expect(shares(glass(PhotoGlass.underwater.holds)), [17507, 49407, 62309]);
  });

  test('there are twenty, in the order of the menu', () {
    expect(PhotoGlass.values, hasLength(20));
    expect(PhotoGlass.values.map((glass) => glass.name).toSet(), hasLength(20));
    expect(
      {for (final glass in PhotoGlass.values) glass.holds.join(' ')},
      hasLength(20),
    );
  });
}
