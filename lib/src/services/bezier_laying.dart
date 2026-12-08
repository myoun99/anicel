import 'dart:math' as math;

import '../core/neighbour_pairs.dart';
import '../models/canvas_point.dart';

/// The longest step a curve is laid in, in canvas pixels.
const double _stepSpan = 2;

/// The Bézier on [controls] laid in equal steps of its parameter, each no
/// longer than [_stepSpan] — the point at the end of each step, the last on
/// [controls]' last exactly. A Bézier moves no faster than its degree times
/// its longest leg, so that many steps of that speed are short enough.
///
/// ⛔Not counted from the chord between its ends: a curve that bulges past
/// its chord was laid in steps longer than that.
///
/// ONE way a stroke lays a curve it worked out rather than read: the
/// post-correction's smoothed line (`postCorrected`, F-418) and the arc an
/// iOS finger's first segment is filled with (F-611).
List<CanvasPoint> laidBezier(List<CanvasPoint> controls) {
  var longestLeg = 0.0;
  for (final (from, to) in neighbourPairs(controls)) {
    longestLeg = math.max(longestLeg, from.distanceTo(to));
  }
  final fastest = (controls.length - 1) * longestLeg;
  final steps = (fastest / _stepSpan).ceil().clamp(1, 1 << 16);
  return [
    for (var step = 1; step <= steps; step += 1)
      _bezierAt(controls, step / steps),
  ];
}

/// The Bézier on [controls] at [t], in its Bernstein form — which lands on
/// the last control exactly at 1, as the line's own end is.
CanvasPoint _bezierAt(List<CanvasPoint> controls, double t) {
  final degree = controls.length - 1;
  var x = 0.0;
  var y = 0.0;
  var ways = 1;
  for (var k = 0; k <= degree; k += 1) {
    final weight =
        (ways * math.pow(1 - t, degree - k) * math.pow(t, k)).toDouble();
    x += weight * controls[k].x;
    y += weight * controls[k].y;
    ways = ways * (degree - k) ~/ (k + 1);
  }
  return CanvasPoint(x: x, y: y);
}
