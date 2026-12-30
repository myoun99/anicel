import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';

import '../helpers/dabs_laid_along.dart';

void main() {
  BrushDab dab(
    double x,
    double y, {
    double size = 8,
    int sequence = 0,
    double pressure = 1,
    double tiltAltitude = 1,
    double speed = 0,
  }) {
    return BrushDab(
      center: CanvasPoint(x: x, y: y),
      color: 0xFF000000,
      size: size,
      opacity: 1,
      flow: 1,
      hardness: 1,
      tipShape: BrushTipShape.round,
      pressure: pressure,
      tiltAltitude: tiltAltitude,
      speed: speed,
      sequence: sequence,
    );
  }

  /// What a move from [previous] to [next] lays.
  List<BrushDab> after(
    BrushDab previous,
    BrushDab next, {
    double spacingRatio = 0.25,
  }) => dabsLaidAlong(
    [previous, next],
    spacingRatio: spacingRatio,
  ).skip(1).toList();

  test('fast movement inserts intermediate dabs using brush-size spacing', () {
    final first = dab(0, 0);

    final sampled = after(
      first,
      dab(10, 0),
    );

    expect(sampled.length, greaterThan(1));
    expect(sampled.last.center.x, 10);
    expect(sampled.last.center.y, 0);
  });

  test(
    'a movement just beyond the spacing lays one dab, a whole step on',
    () {
      final sampled = after(dab(0, 0, size: 8), dab(2.1, 0, size: 8));

      expect(sampled.single.center.x, closeTo(2, 1e-9));
      expect(sampled.single.center.y, 0);
      expect(sampled.single.sequence, 1);
    },
  );

  test('tiny movement below spacing does not generate duplicate dabs', () {
    final first = dab(0, 0, sequence: 0);

    final sampled = after(
      first,
      dab(0.5, 0, size: 8),
    );

    expect(sampled, isEmpty);
  });

  test('generated dabs keep increasing sequence numbers', () {
    final sampled = after(
      dab(0, 0, sequence: 7),
      dab(10, 0),
    );

    final sequences = sampled.map((item) => item.sequence).toList();
    expect(sequences, everyElement(greaterThanOrEqualTo(0)));
    expect(_isStrictlyIncreasing(sequences), isTrue);
  });

  test('smaller spacing creates more sampled dabs than larger spacing', () {
    final previous = dab(0, 0, size: 20, sequence: 0);

    final dense = after(
      previous,
      dab(100, 0, size: 20),
    );
    final sparse = after(
      previous,
      dab(100, 0, size: 20),
      spacingRatio: 1.0,
    );

    expect(dense.length, greaterThan(sparse.length));
  });

  test('interpolates pressure linearly across inserted dabs', () {
    final sampled = after(
      dab(0, 0, size: 8, pressure: 0.0),
      dab(8, 0, size: 8, pressure: 1.0),
    );

    expect(sampled.length, greaterThan(1));
    // Pressure rises monotonically from just above the previous sample to
    // exactly the next sample's pressure at the endpoint.
    final pressures = sampled.map((dab) => dab.pressure).toList();
    expect(pressures.last, closeTo(1.0, 1e-9));
    expect(pressures.first, greaterThan(0.0));
    for (var i = 1; i < pressures.length; i += 1) {
      expect(pressures[i], greaterThan(pressures[i - 1]));
    }
  });

  test('🚨interpolates the LEAN too — this is the live interpolator', () {
    // The tilt round made 傾き drive the curves but only taught the OTHER
    // interpolator (`brushInputSamplesToBrushDabs`) to ramp it — and nothing
    // in `lib/` calls that one. So every dab between two pointer readings
    // wore the endpoint's lean and a tilt brush stepped instead of ramping,
    // with a green pin watching the wrong door the whole time.
    final sampled = after(
      dab(0, 0, size: 8, tiltAltitude: 1.0),
      dab(8, 0, size: 8, tiltAltitude: 0.0),
    );

    expect(sampled.length, greaterThan(1));
    final altitudes = sampled.map((dab) => dab.tiltAltitude!).toList();
    expect(altitudes.last, closeTo(0.0, 1e-9));
    expect(altitudes.first, lessThan(1.0));
    expect(altitudes.first, greaterThan(0.0));
    for (var i = 1; i < altitudes.length; i += 1) {
      expect(altitudes[i], lessThan(altitudes[i - 1]));
    }
  });

  test('the lean\'s way and the twist ramp the shorter way round — each '
      'turns a tip (F-176-Q4 · Q9)', () {
    final sampled = after(
      dab(0, 0, tiltAltitude: 0.5)
          .copyWith(tiltAzimuthDegrees: 350, twistDegrees: 340),
      dab(8, 0, tiltAltitude: 0.5)
          .copyWith(tiltAzimuthDegrees: 30, twistDegrees: 20),
    );
    // Four dabs: a quarter of the way each, forty degrees forward in all.
    expect(sampled, hasLength(4));
    const azimuths = [0, 10, 20, 30];
    const twists = [350, 0, 10, 20];
    for (var i = 0; i < 4; i += 1) {
      expect(sampled[i].tiltAzimuthDegrees, closeTo(azimuths[i], 1e-9));
      expect(sampled[i].twistDegrees, closeTo(twists[i], 1e-9));
    }
  });

  test('a twist only one end reported is the later end\'s', () {
    final sampled = after(
      dab(0, 0),
      dab(8, 0).copyWith(twistDegrees: 90),
    );
    expect(sampled.map((dab) => dab.twistDegrees), everyElement(90));
  });

  test('⛔does NOT interpolate speed — it is the segment\'s, not the point\'s', () {
    // Every dab here was laid during the ONE move being subdivided, so they
    // all travelled at its speed. Unlike pressure and lean, blending toward
    // the previous reading would mix in a DIFFERENT move's measurement.
    final sampled = after(
      dab(0, 0, size: 8, speed: 0.0),
      dab(8, 0, size: 8, speed: 0.6),
    );

    expect(sampled.length, greaterThan(1));
    expect(sampled.map((dab) => dab.speed).toSet(), {0.6});
  });

  test('a single seed dab keeps the raw pressure', () {
    final seeded = dabsLaidAlong([dab(0, 0, pressure: 0.42)]).single;
    expect(seeded.pressure, 0.42);
  });

  test('never emits negative sequence numbers', () {
    expect(
      dabsLaidAlong([dab(0, 0), dab(10, 0)]).map((item) => item.sequence),
      everyElement(greaterThanOrEqualTo(0)),
    );
  });
}

bool _isStrictlyIncreasing(Iterable<int> values) {
  int? previous;
  for (final value in values) {
    if (previous != null && value <= previous) {
      return false;
    }
    previous = value;
  }
  return true;
}
