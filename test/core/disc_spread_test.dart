import 'dart:math' as math;

import 'package:anicel/src/core/disc_spread.dart';
import 'package:anicel/src/core/round_law.dart';
import 'package:flutter_test/flutter_test.dart';

/// The discs a picture grows and shrinks by, as numbers alone: what the
/// engine makes of one is disc_tests.rs's, and of them all
/// a_matte_is_choked_by_as_many_pixels_test's.
void main() {
  // √2 − 1 of a pixel lies between the four beside one and the four at its
  // corners, and √2 − 1.5 is under none: 27146 and 38390 of 65536.
  test('a near one is every pixel within it, each with what lies between it '
      'and the next', () {
    List<(int, int, int)> told(double radius) => [
      for (final (:across, :down, :part) in discsOf(radius).single)
        (across, down, part),
    ];
    expect(told(1), [
      (0, 0, 0),
      (0, -1, 0), (-1, 0, 0), (1, 0, 0), (0, 1, 27146), //
      (-1, -1, 0), (1, -1, 0), (-1, 1, 0), (1, 1, 38390),
    ]);
    // Half a pixel's own; .4142 of the four's; what is left of the nine's.
    expect(told(0.5), [
      (0, 0, 32768),
      (0, -1, 0), (-1, 0, 0), (1, 0, 0), (0, 1, 27146), //
      (-1, -1, 0), (1, -1, 0), (-1, 1, 0), (1, 1, 5622),
    ]);
    expect(told(0.25), [
      (0, 0, 49152),
      (0, -1, 0), (-1, 0, 0), (1, 0, 0), (0, 1, 16384), //
    ]);
    expect(discsOf(0), isEmpty);
    expect(discsOf(-3), isEmpty);
  });

  test('a far one is a near one, and few pixels as far again from each other '
      'as what is laid already fills', () {
    int reach(List<DiscPlace> disc) =>
        disc.map((place) => place.across).reduce(math.max);
    List<(int, int)> told(double radius) => [
      for (final disc in discsOf(radius)) (reach(disc), disc.length),
    ];
    expect(told(4), [(4, 69)]);
    expect(told(5), [(2, 25), (3, 9)]);
    expect(told(8), [(3, 45), (5, 21)]);
    expect(told(100), [(2, 25), (3, 9), (10, 21), (40, 21), (45, 21)]);
  });

  final radii = [
    for (var tenths = 1; tenths < 140; tenths += 1) tenths / 10,
    17.0, 33.3, 61.9, 100.0, //
  ];

  test('all of them go as many whole pixels as they are told, at the least', () {
    for (final radius in radii) {
      expect(
        RoundLaw.spread(-radius)
            .map((law) => law.surely)
            .reduce((all, by) => all + by),
        radius.floor(),
        reason: '$radius',
      );
    }
  });

  test('each has a part for all of it, and no more pixels than the engine '
      'takes', () {
    for (final radius in radii) {
      for (final disc in discsOf(radius)) {
        expect(disc.length, lessThanOrEqualTo(128), reason: '$radius');
        expect(disc.fold(0, (sum, place) => sum + place.part), discParts);
        expect(disc.map((place) => place.part), everyElement(isNonNegative));
        expect((disc.first.across, disc.first.down), (0, 0));
      }
    }
  });

  /// How much a dot grown by [radius] fills of each pixel within [half]
  /// across and down.
  List<List<double>> dotGrownBy(double radius, int half) {
    final side = 2 * half + 1;
    var of = [for (var y = 0; y < side; y += 1) List.filled(side, 0.0)];
    of[half][half] = 1;
    for (final disc in discsOf(radius)) {
      final was = of;
      of = [
        for (var y = 0; y < side; y += 1)
          [
            for (var x = 0; x < side; x += 1)
              () {
                var most = 0.0;
                var made = 0.0;
                for (final (:across, :down, :part) in disc) {
                  final (u, v) = (x + across, y + down);
                  if (u >= 0 && v >= 0 && u < side && v < side) {
                    most = math.max(most, was[v][u]);
                  }
                  made += most * part / discParts;
                }
                return made;
              }(),
          ],
      ];
    }
    return of;
  }

  test('🚨a dot grown is round, and has no hole', () {
    for (final radius in [
      for (var tenths = 5; tenths < 140; tenths += 5) tenths / 10,
      21.7, 40.0, //
    ]) {
      final half = radius.ceil() + 2;
      final dot = dotGrownBy(radius, half);
      // A side of twelve is a thirtieth short of what is round about it.
      final (within, past) = (radius * 0.9 - 0.75, radius * 1.01 + 1.05);
      for (var y = -half; y <= half; y += 1) {
        for (var x = -half; x <= half; x += 1) {
          final far = math.sqrt(x * x + y * y);
          final filled = dot[y + half][x + half];
          if (far <= within) {
            expect(filled, closeTo(1, 1e-9), reason: '($x, $y) by $radius');
          }
          if (far >= past) {
            expect(filled, 0, reason: '($x, $y) by $radius');
          }
        }
      }
    }
  });

  // What an edge that faces a way goes by is the farthest of a disc's pixels
  // that way, a mean over its radii; discs one after another go as far as
  // each of them.
  test('🚨an edge goes as far as it is told, whichever way it faces', () {
    double goes(List<DiscPlace> disc, double degrees) {
      final (across, down) = (
        math.cos(degrees * math.pi / 180),
        math.sin(degrees * math.pi / 180),
      );
      var most = 0.0;
      var mean = 0.0;
      for (final place in disc) {
        most = math.max(most, place.across * across + place.down * down);
        mean += most * place.part / discParts;
      }
      return mean;
    }

    for (final radius in radii) {
      double by(num degrees) => discsOf(
        radius,
      ).fold(0, (sum, disc) => sum + goes(disc, degrees.toDouble()));
      for (final straight in [0, 90, 180, 270]) {
        expect(by(straight), closeTo(radius, 1e-4), reason: '$radius');
      }
      for (var degrees = 1; degrees < 90; degrees += 1) {
        expect(
          by(degrees),
          closeTo(radius, math.max(0.3, radius / 20)),
          reason: '$radius at $degrees',
        );
      }
    }
  });
}
