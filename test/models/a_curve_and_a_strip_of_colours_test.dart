import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/color_strip.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/tone_curve.dart';

/// What is drawn by hand for an effect: a curve through its points, and a
/// strip of colours.
void main() {
  ToneCurve curve(List<(double, double)> points) =>
      ToneCurve([for (final (x, y) in points) BrushCurvePoint(x, y)]);

  group('a curve', () {
    test('is what comes in, till it is drawn', () {
      final reads = ToneCurve.straight.reads;
      for (final value in const [0.0, 0.1, 0.37, 0.5, 0.99, 1.0]) {
        expect(reads(value), closeTo(value, 1e-12));
      }
      expect(curve(const [(0, 0), (1, 1)]), ToneCurve.straight);
    });

    // By hand from the 1984 paper's sums, over (0, 0), (0.4, 0.2), (1, 1):
    // steep 1/6, 12/17 and 11/6 at the three.
    test('goes through its points, between them as Fritsch and Butland have '
        'it', () {
      final reads = curve(const [(0, 0), (0.4, 0.2), (1, 1)]).reads;
      expect([reads(0), reads(1)], [0, 1]);
      expect(reads(0.4), closeTo(0.2, 1e-12));
      expect(reads(0.2), closeTo(0.0730392, 1e-7));
      expect(reads(0.7), closeTo(0.5154412, 1e-7));
    });

    test('is never darker or lighter than both the points it is between', () {
      final random = math.Random(7);
      for (var trial = 0; trial < 200; trial += 1) {
        final inner = {
          for (var at = 0; at < 1 + trial % 6; at += 1)
            0.02 + 0.96 * random.nextDouble(),
        }.toList()..sort();
        final points = [
          for (final x in [0.0, ...inner, 1.0]) (x, random.nextDouble()),
        ];
        final reads = curve(points).reads;
        for (var at = 1; at < points.length; at += 1) {
          final (from, to) = (points[at - 1], points[at]);
          var last = from.$2;
          for (var step = 0; step <= 40; step += 1) {
            final here = reads(from.$1 + (to.$1 - from.$1) * step / 40);
            final on = to.$2 >= from.$2 ? here - last : last - here;
            expect(on, greaterThan(-1e-9), reason: '$points at $at, $step');
            last = here;
          }
          expect(last, closeTo(to.$2, 1e-9));
        }
      }
    });

    test('goes to one of as many points point by point, and to one of more '
        'as both come out', () {
      final bent = curve(const [(0, 0), (0.4, 0.2), (1, 1)]);
      expect(
        bent.towards(curve(const [(0, 1), (0.6, 0.8), (1, 0)]), 0.25).points,
        [
          for (final (x, y) in const [(0.0, 0.25), (0.45, 0.35), (1.0, 0.75)])
            isA<BrushCurvePoint>()
                .having((point) => point.x, 'x', closeTo(x, 1e-12))
                .having((point) => point.y, 'y', closeTo(y, 1e-12)),
        ],
      );
      final half = bent.towards(ToneCurve.straight, 0.5);
      expect(half.points, hasLength(3));
      expect(half.reads(0.4), closeTo(0.3, 1e-12));
      expect([half.reads(0), half.reads(1)], [0, 1]);
    });

    test('is about another whose points lie where its own do', () {
      final bent = curve(const [(0, 0), (0.1 + 0.2, 0.2), (1, 1)]);
      expect(bent.isAbout(curve(const [(0, 0), (0.3, 0.2), (1, 1)])), isTrue);
      for (final other in const [
        [(0.0, 0.0), (0.31, 0.2), (1.0, 1.0)],
        [(0.0, 0.0), (0.3, 0.21), (1.0, 1.0)],
        [(0.0, 0.0), (1.0, 1.0)],
      ]) {
        expect(bent.isAbout(curve(other)), isFalse, reason: '$other');
      }
    });
  });

  group('a strip of colours', () {
    const greys = ColorStrip([(at: 0, color: 0xFF000000), (at: 1, color: 0xFFFFFFFF)]);

    test('from black to white has each grey where it lies', () {
      for (var grey = 0; grey < 256; grey += 1) {
        expect(greys.colorAt(grey / 255), 0xFF000000 | grey * 0x010101);
      }
    });

    test('goes on past its ends as they are, and turns at once where two '
        'stops are at one place', () {
      const strip = ColorStrip([
        (at: 0.2, color: 0xFF0000FF),
        (at: 0.6, color: 0xFF00FF00),
        (at: 0.6, color: 0xFFFF0000),
        (at: 0.8, color: 0xFF000000),
      ]);
      expect(
        [for (final at in const [0.0, 0.2, 0.3, 0.6, 0.7, 0.9]) strip.colorAt(at)],
        [0xFF0000FF, 0xFF0000FF, 0xFF0040BF, 0xFFFF0000, 0xFF800000, 0xFF000000],
      );
      expect(strip.colorAt(0.5999), 0xFF00FF00);
    });

    test('goes there by each of its colours\' own', () {
      const from = ColorStrip([
        (at: 0, color: 0xFF102030),
        (at: 1, color: 0xFF000000),
      ]);
      const to = ColorStrip([
        (at: 0, color: 0xFF306090),
        (at: 1, color: 0xFFFFFFFF),
      ]);
      expect(from.towards(to, 0.5).stops.first.color, 0xFF204060);
    });

    test('is about another whose stops lie where its own do, of the very '
        'colours', () {
      const strip = ColorStrip([
        (at: 0.1 + 0.2, color: 0xFF102030),
        (at: 1, color: 0xFF000000),
      ]);
      ColorStrip other({double at = 0.3, int color = 0xFF102030}) => ColorStrip(
        [(at: at, color: color), (at: 1, color: 0xFF000000)],
      );
      expect(strip.isAbout(other()), isTrue);
      expect(strip.isAbout(other(at: 0.31)), isFalse);
      expect(strip.isAbout(other(color: 0xFF102031)), isFalse);
    });

    test('goes to one of as many stops stop by stop, and to one of more '
        'colour by colour', () {
      expect(
        greys.towards(
          const ColorStrip([
            (at: 0.4, color: 0xFFFF0000),
            (at: 1, color: 0xFFFFFFFF),
          ]),
          0.5,
        ),
        const ColorStrip([
          (at: 0.2, color: 0xFF800000),
          (at: 1, color: 0xFFFFFFFF),
        ]),
      );
      const edged = ColorStrip([
        (at: 0, color: 0xFF000000),
        (at: 0.5, color: 0xFF000000),
        (at: 0.5, color: 0xFFFFFFFF),
        (at: 1, color: 0xFFFFFFFF),
      ]);
      final half = greys.towards(edged, 0.5);
      expect(half.stops, hasLength(4), reason: 'the hard edge is one still');
      for (final at in const [0.0, 0.25, 0.499, 0.5, 0.75, 1.0]) {
        final (one, other) = (greys.colorAt(at) & 255, edged.colorAt(at) & 255);
        expect(half.colorAt(at) & 255, closeTo((one + other) / 2, 1.01));
      }
      expect(greys.towards(edged, 0).colorAt(0.3), greys.colorAt(0.3));
      expect(greys.towards(edged, 1).colorAt(0.3), edged.colorAt(0.3));
    });
  });

  test('both are kept in a file, key by key', () {
    final bent = curve(const [(0, 0.1), (0.4, 0.2), (1, 1)]);
    const strip = ColorStrip([
      (at: 0, color: 0xFF102030),
      (at: 0.25, color: 0xFFFFEE00),
    ]);
    for (final (kind, lane, value) in [
      (EffectKind.curves, 'redCurve', bent),
      (EffectKind.gradientMap, 'mapGradient', strip),
    ]) {
      final effect = LayerEffect.defaults(id: const EffectId('fx'), kind: kind)
          .withDrawn(lane, PropertyTrack(keys: {3: PropertyKey(value)}));
      final read = LayerEffect.fromJson(
        jsonDecode(jsonEncode(effect.toJson())) as Map<String, dynamic>,
      );
      expect(read, effect);
      expect(read.handDrawn[lane]!.keyAt(3)!.value, value);
    }
  });
}
