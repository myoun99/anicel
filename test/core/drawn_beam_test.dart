import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/drawn_beam.dart';
import 'package:anicel/src/core/pixel_law.dart' show WidePixel;

/// The words of a beam and of an ellipse's outline: what they show is
/// what_a_generator_lays_draws_by_its_formula_test.dart's.
void main() {
  const colours = (inside: 0xFFFFBEFA, outside: 0xFF1020F0);
  const from = (x: 10.0, y: 20.0, half: 15.0);
  const end = (x: 110.0, y: 20.0, half: 5.0);

  DrawnBeam shot({
    double length = 0.4,
    double time = 0.5,
    bool away = false,
    double soft = 0,
    BeamEnd from = from,
    BeamEnd end = end,
  }) => DrawnBeam.shot(
    from,
    end,
    length: length,
    time: time,
    away: away,
    colours: colours,
    soft: soft,
  );
  List<int> words(DrawnBeam beam) =>
      beam.words(blend: 32, paper: const [0, 0, 200, 100]);
  const line = 18 + 65;

  /// Where its one line begins and how long it is, across, in pixels.
  (double, double) goes(DrawnBeam beam) {
    final all = words(beam);
    return (all[line] / 1024, all[line + 4] / 1024);
  }

  test('it is named by where it begins, the way it goes, how thick it is and '
      'how wide its edge', () {
    final all = words(shot(soft: 0.25));
    expect(all, hasLength(18 + 65 + 5 * 64));
    // Three tenths of the way to seven, twelve of half its thickness to
    // eight: a tenth less a pixel, and as much and the root of 0.99 it leans.
    // An edge is the root of a twelfth and of a pixel squared wide there, a
    // quarter of twelve three sigmas, and at its end of (2 / 3)².
    expect(all.take(16), [
      32, 0xFABEFF, 0xF02010, 1, //
      0, 0, 200, 100, 10 * 1024, 20 * 1024, //
      12 * 1024, -104857, -105385,
      4263, -32947, 4263,
    ]);
    expect(all.skip(line).take(5), [30 * 1024, 0, 1 << 30, 0, 40 * 1024]);
    expect(all.skip(line + 5), everyElement(0));
  });

  test('it leaves its start at once and is gone past its end', () {
    expect(goes(shot(time: 1 / 7)), (0, 20));
    expect(goes(shot(time: 0.9)), (86, 14));
    expect(goes(shot(time: 0.5, length: 1)), (0, 100));
    for (final time in [0.0, 1.0]) {
      final gone = shot(time: time);
      expect(words(gone)[10], 0);
      for (final x in [10, 60, 110]) {
        expect(gone.shownAt(x, 20).alpha, 0, reason: '$time');
      }
    }
  });

  test('one that goes away from the eye is farther on the picture than half '
      'the way, and one that comes nearer; one no thicker at either end is '
      'where it lies', () {
    // Three times as far off at its end: 0.3 of the way is 9 of 16, 0.7 is
    // 21 of 24.
    expect(goes(shot(away: true)), (56.25, 31.25));
    // And the other way 0.3 is 1 of 8 and 0.7 is 7 of 16.
    expect(
      goes(shot(away: true, from: (x: 10, y: 20, half: 5), end: (x: 110, y: 20, half: 15))),
      (12.5, 31.25),
    );
    expect(
      goes(shot(away: true, end: (x: 110, y: 20, half: 15))),
      (30, 40),
    );
    // To nothing is to half a pixel.
    expect(
      goes(shot(away: true, end: (x: 110, y: 20, half: 0))),
      goes(shot(away: true, end: (x: 110, y: 20, half: 0.5))),
    );
  });

  test('one of no way is a disc, and one whose thicker end holds the other '
      'that end', () {
    final dot = shot(end: from);
    expect(words(dot).skip(line).take(5), [0, 0, 1 << 30, 0, 0]);
    expect(dot.shownAt(9, 33).alpha, 65535);
    expect(dot.shownAt(9, 36).alpha, 0);
    final all = words(
      shot(
        length: 1,
        from: (x: 10, y: 20, half: 1),
        end: (x: 18, y: 20, half: 9),
      ),
    );
    expect(all.sublist(line, line + 5), [8 * 1024, 0, 1 << 30, 0, 0]);
    expect(all.sublist(10, 13), [9 * 1024, 0, 0]);
    // As steep as may be it is still a line: 9.7 more in ten.
    final steep = words(
      shot(
        length: 1,
        from: (x: 10, y: 20, half: 1),
        end: (x: 20, y: 20, half: 10.7),
      ),
    );
    expect(steep[line + 4], 10 * 1024);
    expect(steep[12] / (1 << 20), closeTo(3.990, 0.002));
  });

  test('its edge is a pixel at no softness, and all of it at the most', () {
    int alpha(int down, double soft) => shot(
      from: (x: 0, y: 0, half: 10),
      end: (x: 100, y: 0, half: 10),
      length: 1,
      soft: soft,
    ).shownAt(50, down).alpha;
    expect([for (final y in const [9, 10]) alpha(y, 0)], [65535, 0]);
    // Ten pixels three sigmas: half a pixel in is Φ(0.15), and five and a
    // half Φ(1.65), of what three sigmas hold.
    expect(alpha(9, 1) / 65535, closeTo(0.5597, 0.002));
    expect(alpha(4, 1) / 65535, closeTo(0.9519, 0.002));
    expect(alpha(14, 1) / 65535, closeTo(1 - 0.9145, 0.002));
    expect([alpha(21, 1), alpha(-22, 1)], [0, 0]);
  });

  test('it is as soft as it is thick there, whichever end it goes from', () {
    const thin = (x: 0.0, y: 0.0, half: 2.0);
    const thick = (x: 200.0, y: 0.0, half: 60.0);
    const nearer = (x: 200.0, y: 0.0, half: 2.0);
    const farther = (x: 0.0, y: 0.0, half: 60.0);
    final (there, back) = (
      shot(from: thin, end: thick, length: 1, soft: 1),
      shot(from: farther, end: nearer, length: 1, soft: 1),
    );
    var soft = 0;
    for (final x in const [10, 60, 110, 160, 190]) {
      for (var y = 0; y < 100; y += 9) {
        final (here, over) = (there.shownAt(x, y), back.shownAt(199 - x, y));
        expect(here.alpha, closeTo(over.alpha, 60), reason: '($x, $y)');
        soft += here.alpha > 3000 && here.alpha < 62000 ? 1 : 0;
      }
    }
    expect(soft, greaterThan(15));
  });

  test('one under a pixel thick is as much of a pixel, and of either colour',
      () {
    WidePixel at(double half) => shot(
      from: (x: 0, y: 0.5, half: half),
      end: (x: 100, y: 0.5, half: half),
      length: 1,
    ).shownAt(50, 0);
    expect(at(0.1).alpha, closeTo(0.2 * 65535, 70));
    // A pixel over the middle of a line two thick: a quarter of a pixel out
    // on the mean, of the one it goes.
    final green = at(1).green / 257;
    expect(green, closeTo(0xBE + (0x20 - 0xBE) * 0.25, 0.6));
    expect(at(0.25).green / 257, closeTo((0xBE + 0x20) / 2, 0.6));
  });

  test('an ellipse is a quarter of its outline, the rest its mirror', () {
    final all = words(
      DrawnBeam.round(
        (50, 40),
        across: 30,
        down: 20,
        half: 2,
        colours: colours,
        soft: 0,
      ),
    );
    expect(all.sublist(8, 15), [
      50 * 1024, 40 * 1024, 2 * 1024, 0, 0, 1182, 0, //
    ]);
    expect(all[3], 256 + 64);
    // From its right end, a millionth of it out, to where it is lowest.
    expect([all[line], all[line + 1]], [30721, 0]);
    final last = all.sublist(line + 5 * 63);
    expect(last[0] / 1024, closeTo(30 * 0.024541, 0.001));
    expect(last[1] / 1024, closeTo(20 * 0.999699, 0.002));
    expect(last[4] / 1024, closeTo(30 * 0.024541, 0.001));
  });
}
