import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/bezier_laying.dart';
import 'package:anicel/src/services/stroke_opening_arc.dart';
import 'package:flutter_test/flutter_test.dart';

/// F-611: the arc an iOS finger's first segment is filled with, where UIKit
/// made no sample between the press and the first move.
void main() {
  const radius = 100.0;

  /// The first gap's curve, from a press with no way of its own.
  List<CanvasPoint>? arcFrom(
    CanvasPoint press,
    CanvasPoint firstMove,
    CanvasPoint next,
  ) =>
      gapCurve(from: press, to: firstMove, next: next, leaving: null)?.arc;

  /// Where a finger going round a circle of [radius] four times a second is
  /// [ms] after it was pressed at the circle's top.
  CanvasPoint onTheCircle(double ms) {
    final turned = 2 * math.pi * 4 * ms / 1000;
    return CanvasPoint(
      x: radius * math.sin(turned),
      y: radius * math.cos(turned),
    );
  }

  double offTheCircle(CanvasPoint point) =>
      (math.sqrt(point.x * point.x + point.y * point.y) - radius).abs();

  test('the hole of a fast circle is filled within a pixel of it, where its '
      'chord strays more than six', () {
    // 🔬The iPhone's first photo: the first move 29 ms after the press, the
    // next one a 240 Hz sample later.
    final press = onTheCircle(0);
    final firstMove = onTheCircle(29);
    final arc = arcFrom(press, firstMove, onTheCircle(29 + 1000 / 240))!;

    final laid = laidBezier(arc);
    expect(laid.map(offTheCircle), everyElement(lessThan(1.0)));
    expect(
      offTheCircle(CanvasPoint.lerp(press, firstMove, 0.5)),
      greaterThan(6),
      reason: 'the straight line it replaces',
    );
  });

  test('it arrives the way the hand went next, and leaves the press at that '
      'way\'s mirror across the chord', () {
    // A chord that runs along neither axis — 40° — and a way on turned 30°
    // from it.
    const chordAt = 40 * math.pi / 180;
    CanvasPoint along(CanvasPoint from, double turn, double length) =>
        CanvasPoint(
          x: from.x + length * math.cos(turn),
          y: from.y + length * math.sin(turn),
        );
    final press = CanvasPoint(x: 10, y: 20);
    final firstMove = along(press, chordAt, 60);
    final next = along(firstMove, chordAt + math.pi / 6, 10);
    final arc = arcFrom(press, firstMove, next)!;

    final arriving = math.atan2(arc[3].y - arc[2].y, arc[3].x - arc[2].x);
    final leaving = math.atan2(arc[1].y - arc[0].y, arc[1].x - arc[0].x);
    expect(arriving, closeTo(chordAt + math.pi / 6, 1e-12));
    expect(leaving, closeTo(chordAt - math.pi / 6, 1e-12));
    // A circular arc's: chord / (3 · cos²(φ/2)) long at either end.
    final reach = 60 / (3 * math.pow(math.cos(math.pi / 12), 2));
    expect(arc[0].distanceTo(arc[1]), closeTo(reach, 1e-9));
    expect(arc[2].distanceTo(arc[3]), closeTo(reach, 1e-9));
  });

  test('a hand that goes on straight is filled with the straight line', () {
    final press = CanvasPoint(x: 4, y: 8);
    final firstMove = CanvasPoint(x: 64, y: 38);
    final arc = arcFrom(press, firstMove, CanvasPoint(x: 74, y: 43))!;

    for (final point in laidBezier(arc)) {
      expect(point.distanceToSegment(press, firstMove), lessThan(1e-9));
    }
  });

  test('a first move that is a corner is no arc — the hand came into it — '
      'and a turn short of one is', () {
    final press = CanvasPoint(x: 0, y: 0);
    final firstMove = CanvasPoint(x: 60, y: 0);
    CanvasPoint turnedBy(double degrees) {
      final turn = degrees * math.pi / 180;
      return CanvasPoint(
        x: 60 + 10 * math.cos(turn),
        y: 10 * math.sin(turn),
      );
    }

    expect(
      arcFrom(press, firstMove, turnedBy(71)),
      isNull,
    );
    expect(
      arcFrom(press, firstMove, turnedBy(150)),
      isNull,
    );
    expect(
      arcFrom(press, firstMove, turnedBy(69)),
      isNotNull,
    );
  });

  test('a first move or a next one that did not move says no way to go', () {
    final press = CanvasPoint(x: 10, y: 10);
    final moved = CanvasPoint(x: 40, y: 10);
    expect(
      arcFrom(press, press, moved),
      isNull,
    );
    expect(
      arcFrom(press, moved, moved),
      isNull,
    );
  });

  // 🗣️F-611 again (유저 2026-12-13, build 1109): past the hole, UIKit drew
  // a finger's opening in straight runs between points it measured.
  group('a run the device drew straight', () {
    /// Where a finger going round a circle of [radius] at [turnPerMs]
    /// radians a millisecond is [ms] after its press.
    CanvasPoint round(double ms, {double turnPerMs = 0.02}) => CanvasPoint(
      x: radius * math.cos(1.9 - turnPerMs * ms),
      y: radius * math.sin(1.9 - turnPerMs * ms),
    );
    const sample = 1000 / 240;

    /// The run UIKit draws from [from] to [to] at a sample's pace, four
    /// samples long, [rounded] to whole thirds of a pixel or not.
    List<CanvasPoint> runOf(
      CanvasPoint from,
      CanvasPoint to, {
      bool rounded = false,
    }) => [
      for (var step = 1; step < 4; step += 1)
        CanvasPoint(
          x: _third(from.x + (to.x - from.x) * step / 4, rounded),
          y: _third(from.y + (to.y - from.y) * step / 4, rounded),
        ),
    ];

    test('is told from a hand\'s samples, rounded to the device\'s pixels '
        'or not', () {
      final from = round(0);
      final to = round(4 * sample);
      expect(runsStraight(from, runOf(from, to), to, quantum: 0.5), isTrue);
      expect(
        runsStraight(from, runOf(from, to, rounded: true), to, quantum: 0.5),
        isTrue,
      );
      // The hand's own samples round the same circle bend off the chord by
      // more than the rounding past two of them.
      final hand = [for (var at = 1; at < 4; at += 1) round(at * sample)];
      expect(runsStraight(from, hand, to, quantum: 0.5), isFalse);
      // Past the point the run went to, the next run turns.
      final turned = round(8 * sample);
      expect(
        runsStraight(from, [...runOf(from, to), to], runOf(to, turned)[0],
            quantum: 0.5),
        isFalse,
      );
    });

    test('and a hole is not one: a first move far past the press, then a '
        'sample\'s step on', () {
      final press = CanvasPoint(x: 0, y: 0);
      expect(
        runsStraight(
          press,
          [CanvasPoint(x: 63, y: 0)],
          CanvasPoint(x: 73, y: 0.5),
          quantum: 0.5,
        ),
        isFalse,
      );
    });

    test('is laid along the circle through the ends of the runs, arriving '
        'across the corner the next one turns at', () {
      final first = round(0);
      final corner = round(4 * sample);
      final run = runOf(first, corner);
      final next = runOf(corner, round(8 * sample))[0];
      final curve = gapCurve(
        from: first,
        to: corner,
        next: next,
        leaving: null,
        before: run.last,
      )!;

      expect(laidBezier(curve.arc).map(offTheCircle), everyElement(
        lessThan(0.01),
      ));
      expect(
        run.map(offTheCircle).reduce(math.max),
        greaterThan(1.3),
        reason: 'the run it is laid in place of',
      );
      // The way it arrives is the circle's own there — the next leaves from.
      final tangent = (x: corner.y / radius, y: -corner.x / radius);
      expect(curve.arriving.x * tangent.x + curve.arriving.y * tangent.y,
          closeTo(1, 1e-9));
    });
  });
}

double _third(double value, bool rounded) =>
    rounded ? (value * 3).roundToDouble() / 3 : value;
