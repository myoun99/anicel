import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/bezier_laying.dart';
import 'package:anicel/src/services/stroke_opening_arc.dart';
import 'package:flutter_test/flutter_test.dart';

/// F-611: the arc an iOS finger's landing is laid along, from the press to the
/// first sample past it.
void main() {
  const radius = 100.0;

  List<CanvasPoint>? arcFrom(
    CanvasPoint press,
    CanvasPoint firstMove,
    CanvasPoint next,
  ) =>
      openingArc(press: press, past: firstMove, next: next);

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

  test('a press lies inside the turn the hand goes on in by how far it is '
      'short of its circle, whichever way round, and outside by how far past', () {
    for (final way in [1.0, -1.0]) {
      CanvasPoint at(double turn, {double off = 0}) => CanvasPoint(
        x: 40 + (radius - off) * math.cos(way * turn),
        y: 70 + (radius - off) * math.sin(way * turn),
      );
      final on = [for (var i = 0; i < 9; i += 1) at(0.8 + i * 0.1)];
      expect(insideTheTurn(at(0.1), on), closeTo(0, 1e-9));
      expect(insideTheTurn(at(0.1, off: 12), on), closeTo(12, 1e-9));
      expect(insideTheTurn(at(0.1, off: -7), on), closeTo(-7, 1e-9));
    }
  });

  test('a hand that goes on straight turns no way, and none has a side', () {
    final on = [for (var i = 0.0; i < 5; i += 1) CanvasPoint(x: 9 + i, y: 4)];
    expect(insideTheTurn(CanvasPoint(x: 0, y: 0), on), isNull);
    expect(insideTheTurn(CanvasPoint(x: 0, y: 0), on.take(1).toList()), isNull);
  });
}
