import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/input/pen_readings.dart';
import 'package:anicel/src/services/stroke_bends.dart';
import 'package:flutter_test/flutter_test.dart';

/// F-749 (유저 2026-12-25): a line bent between points far apart, as its
/// last point comes and never later.
void main() {
  PenPoint at(double x, double y, {double pressure = 1}) => (
    position: CanvasPoint(x: x, y: y),
    readings: (pressure: pressure, speed: 0, lean: null, twist: null),
  );

  /// A circle of [radius] walked in steps of [degrees].
  List<PenPoint> circle(double radius, double degrees, int count) => [
    for (var i = 0; i < count; i += 1)
      at(
        radius * math.cos(i * degrees * math.pi / 180),
        radius * math.sin(i * degrees * math.pi / 180),
      ),
  ];

  StrokeBends line(PenPoint start, {double zoom = 1}) =>
      StrokeBends(start: start, zoom: zoom);

  /// What [points] are laid through, the start first, a list a piece.
  List<List<PenPoint>> laid(List<PenPoint> points, {double zoom = 1}) {
    final bends = line(points.first, zoom: zoom);
    return [for (final point in points.skip(1)) bends.to(point)];
  }

  double offTheCircle(double radius, Iterable<PenPoint> points) => points
      .map(
        (point) =>
            (math.sqrt(
                      point.position.x * point.position.x +
                          point.position.y * point.position.y,
                    ) -
                    radius)
                .abs(),
      )
      .reduce(math.max);

  test('each piece ends on its own point, and is there as the point comes', () {
    final points = circle(100, 17, 12);
    for (final (index, piece) in laid(points).indexed) {
      expect(piece.last, points[index + 1]);
    }
  });

  test('a circle of points far apart is a circle from its third piece on', () {
    final pieces = laid(circle(100, 17, 12));
    // The chord strays by 100 · (1 − cos 8.5°).
    final chord = 100 * (1 - math.cos(8.5 * math.pi / 180));
    expect(chord, greaterThan(1), reason: '⛔premise');
    expect(pieces.first, hasLength(1), reason: 'no turn is known yet');
    expect(pieces[1], hasLength(1), reason: 'one turn is no way of the hand');
    expect(pieces[2].length, greaterThan(4));
    for (final piece in pieces.skip(2)) {
      expect(offTheCircle(100, piece), lessThan(0.05));
    }
  });

  test('and one of as few points as are no corners', () {
    for (final piece in laid(circle(100, 60, 9)).skip(2)) {
      expect(offTheCircle(100, piece), lessThan(0.2));
    }
  });

  test('and so is one of points now near and now far', () {
    var degrees = 0.0;
    final points = [
      for (var i = 0; i < 12; i += 1)
        at(
          100 * math.cos((degrees += i.isEven ? 10 : 25) * math.pi / 180),
          100 * math.sin(degrees * math.pi / 180),
        ),
    ];
    for (final piece in laid(points).skip(2)) {
      expect(offTheCircle(100, piece), lessThan(0.2));
    }
  });

  test('turned the other way it is the same circle', () {
    final mirrored = [
      for (final point in circle(100, 17, 12))
        at(point.position.x, -point.position.y),
    ];
    for (final piece in laid(mirrored).skip(2)) {
      expect(offTheCircle(100, piece), lessThan(0.05));
    }
  });

  test('points nearer than that are gone through straight', () {
    // 100 px round, 3° apart: 5.2 px.
    expect(100 * 3 * math.pi / 180, lessThan(StrokeBends.farApart));
    for (final piece in laid(circle(100, 3, 40))) {
      expect(piece, hasLength(1));
    }
  });

  test('how far apart they stand is told on the screen', () {
    // The same 5.2 px of the canvas, seen at twice its size: 10.4 there.
    expect(laid(circle(100, 3, 40), zoom: 2).last.length, greaterThan(1));
    // And the 29.7 px of the quick circle, at a fifth: 5.9.
    expect(laid(circle(100, 17, 12)).last.length, greaterThan(1));
    expect(laid(circle(100, 17, 12), zoom: 0.2).last, hasLength(1));
  });

  test('a short piece says no way to go on in', () {
    // Two far pieces that turn alike, one of a pixel aside, and one far.
    final bends = line(at(0, 0));
    bends.to(at(20, 0));
    bends.to(at(39, 6));
    expect(bends.to(at(39, 7)), hasLength(1));
    expect(bends.to(at(58, 12)), hasLength(1), reason: 'straight again');
  });

  test('nor does what was bent before it', () {
    final round = circle(100, 17, 7);
    final bends = line(round.first);
    var last = const <PenPoint>[];
    for (final point in round.skip(1).take(4)) {
      last = bends.to(point);
    }
    expect(last.length, greaterThan(1), reason: '⛔premise');
    final (:position, :readings) = round[4];
    bends.to((
      position: CanvasPoint(x: position.x - 1, y: position.y),
      readings: readings,
    ));
    expect(bends.to(round[5]), hasLength(1));
    expect(bends.to(round[6]), hasLength(1), reason: 'one turn again');
  });

  test('a wobble is bent by nothing: its turns go apart', () {
    final pieces = laid([
      for (var i = 0; i < 12; i += 1) at(20.0 * i, i.isEven ? 0 : 1),
    ]);
    for (final piece in pieces) {
      expect(piece, hasLength(1));
    }
  });

  test('a corner is come into and left straight', () {
    final bends = line(at(0, 0));
    expect(bends.to(at(30, 0)), hasLength(1));
    expect(bends.to(at(30, 30)), hasLength(1), reason: 'the corner');
    expect(bends.to(at(30, 60)), hasLength(1), reason: 'and past it');
  });

  test('corners one after another are a square, not a ring', () {
    final corners = [at(0, 0), at(30, 0), at(30, 30), at(0, 30)];
    final round = [for (var i = 0; i < 9; i += 1) corners[i % 4]];
    for (final piece in laid(round)) {
      expect(piece, hasLength(1));
    }
  });

  test('a bent line that comes to a corner leaves it straight', () {
    final round = circle(100, 17, 6);
    final from = round.last.position;
    final pieces = laid([...round, at(from.x + 30, from.y)]);
    expect(pieces[4].length, greaterThan(1), reason: '⛔premise');
    expect(pieces.last, hasLength(1));
  });

  test('a turn alone is left as it was drawn, on its piece and the next', () {
    final bends = line(at(0, 0));
    bends.to(at(20, 0));
    bends.to(at(40, 0));
    const turned = 20 * math.pi / 180;
    for (final goes in [20, 40]) {
      final on = at(
        40 + goes * math.cos(turned),
        goes * math.sin(turned),
      );
      expect(bends.to(on), hasLength(1), reason: '$goes px past the turn');
    }
  });

  test('of two turns the lesser bends the piece, whichever is first', () {
    /// How far the third piece strays off its chord, after turns of [first]
    /// and [second] degrees between pieces 20 px long.
    double bulge(double first, double second) {
      var (x, y, way) = (20.0, 0.0, 0.0);
      final bends = line(at(0, 0))..to(at(x, y));
      var piece = const <PenPoint>[];
      var from = at(x, y);
      for (final turn in [first, second]) {
        way += turn * math.pi / 180;
        from = at(x, y);
        x += 20 * math.cos(way);
        y += 20 * math.sin(way);
        piece = bends.to(at(x, y));
      }
      return piece
          .map(
            (point) => point.position.distanceToSegment(
              from.position,
              piece.last.position,
            ),
          )
          .reduce(math.max);
    }

    // An arc of 6° over 20 px stands 20 / 2 · tan 1.5° off its chord.
    final lesser = 10 * math.tan(1.5 * math.pi / 180);
    expect(bulge(6, 6), closeTo(lesser, 0.01));
    expect(bulge(6, 18), closeTo(lesser, 0.01));
    expect(bulge(18, 6), closeTo(lesser, 0.01));
    expect(bulge(6, -6), 0);
  });

  test('a bent line runs straight again with no kink where it does', () {
    // Round, and then on along the x axis for good.
    final round = circle(100, 17, 6);
    final bends = line(round.first);
    for (final point in round.skip(1)) {
      bends.to(point);
    }
    final from = round.last.position;
    PenPoint on(double x) => at(from.x + x, from.y);
    // The turn onto the axis is of the hand's turning yet.
    bends.to(on(-30));
    final first = bends.to(on(-60));
    expect(first.length, greaterThan(1), reason: 'it goes on as it arrived');
    final before = first[first.length - 2].position;
    expect(
      (before.y - first.last.position.y).abs(),
      lessThan(0.05),
      reason: 'and is on its way by its end',
    );
    expect(bends.to(on(-90)), hasLength(1), reason: 'straight from there');
  });

  test('what the pen read goes along the piece, its share of the way', () {
    final points = [
      for (final (index, point) in circle(100, 17, 6).indexed)
        (
          position: point.position,
          readings: point.readings.withPressure(index / 10),
        ),
    ];
    final piece = laid(points).last;
    for (final (index, point) in piece.indexed) {
      expect(
        point.readings.pressure,
        closeTo(0.4 + 0.1 * (index + 1) / piece.length, 1e-12),
      );
    }
  });

  test('a point where the pen is already is read and gone nowhere for', () {
    final bends = line(at(0, 0));
    final still = at(0, 0, pressure: 0.5);
    expect(bends.to(still), [still]);
  });
}
