import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/input/pen_readings.dart';
import 'package:anicel/src/services/stroke_curve.dart';

/// Clip Studio's own line through a pen's points (F-749-Q2): the middles of
/// its pieces joined by curves bent toward the points between them.
void main() {
  PenPoint at(double x, double y, {double pressure = 0.5}) => (
    position: CanvasPoint(x: x, y: y),
    readings: (pressure: pressure, speed: 0, lean: null, twist: null),
  );

  List<(double, double)> placesOf(List<PenPoint> way) => [
    for (final point in way) (point.position.x, point.position.y),
  ];

  test('two points are a straight line, whose half stays till the lift', () {
    final curve = StrokeCurve(start: at(0, 0));
    final step = curve.to(at(40, 0));
    expect(placesOf(step.stays), [(20, 0)]);
    expect(step.ahead, at(40, 0));
    expect(curve.finish(), [at(40, 0)]);
  });

  test('a third bends it from middle to middle, toward the second', () {
    final curve = StrokeCurve(start: at(0, 0))..to(at(40, 0));
    final step = curve.to(at(40, 40));
    // From (20, 0) to (40, 20) by (40, 0): at half its way, a quarter of
    // each and half the point.
    final way = placesOf(step.stays);
    expect(way.last, (40, 20));
    expect(way[way.length ~/ 2 - 1], (35, 5));
    for (final (x, y) in way) {
      // The parabola: with u = (40 - x) / 20 and v = y / 20, √u + √v = 1.
      final u = (40 - x) / 20;
      final v = y / 20;
      expect((u - v) * (u - v) - 2 * (u + v) + 1, closeTo(0, 1e-9));
    }
    expect(step.ahead, at(40, 40));
  });

  test('no step of it is longer than two pixels', () {
    final curve = StrokeCurve(start: at(0, 0))..to(at(200, 0));
    var from = CanvasPoint(x: 100, y: 0);
    for (final point in curve.to(at(200, 300)).stays) {
      expect(from.distanceTo(point.position), lessThanOrEqualTo(2));
      from = point.position;
    }
  });

  test('what the pen reads goes along it as the way does', () {
    final curve = StrokeCurve(start: at(0, 0, pressure: 0));
    expect(curve.to(at(40, 0, pressure: 0.8)).stays.single.readings.pressure,
        closeTo(0.4, 1e-12));
    final way = curve.to(at(40, 40, pressure: 0)).stays;
    expect(way.last.readings.pressure, closeTo(0.4, 1e-12));
    expect(
      way[way.length ~/ 2 - 1].readings.pressure,
      closeTo(0.6, 1e-12),
      reason: 'a quarter of 0.4 twice and half of 0.8',
    );
  });

  test('a pen that rests turns nothing, and reads on', () {
    final curve = StrokeCurve(start: at(0, 0))..to(at(40, 0));
    final resting = curve.to(at(40, 0, pressure: 1));
    expect(resting.stays, isEmpty);
    expect(resting.ahead, at(40, 0, pressure: 1));
    final along = StrokeCurve(start: at(0, 0))..to(at(40, 0));
    expect(
      placesOf(curve.to(at(40, 40)).stays),
      placesOf(along.to(at(40, 40)).stays),
    );
  });

  test('at a corner that is kept it goes to it, and begins anew there', () {
    final curve = StrokeCurve(start: at(0, 0))
      ..to(at(40, 0))
      ..to(at(80, 0));
    expect(curve.turns(), [at(80, 0)]);
    expect(curve.finish(), isEmpty, reason: 'it stands on the corner');
    final on = curve.to(at(80, 40));
    expect(placesOf(on.stays), [(80, 20)]);
    expect(on.ahead, at(80, 40));
    expect(curve.points, [at(0, 0), at(40, 0), at(80, 0), at(80, 40)]);
  });

  test('a pen that never moved lays nothing more at the lift', () {
    final curve = StrokeCurve(start: at(5, 5))..to(at(5, 5, pressure: 1));
    expect(curve.finish(), isEmpty);
  });
}
