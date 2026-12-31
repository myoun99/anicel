import 'dart:math' as math;

import '../models/canvas_point.dart';
import 'stroke_corners.dart';

/// The curve a finger's landing is laid along, where the device's samples
/// say nothing of the way: a circular arc's cubic Bézier from [press] to
/// [past], the first point past the landing, arriving the way the hand went
/// next — from [past] to [next] — and leaving the press at that way's mirror
/// across the chord. Null where there is no such arc: a hand that did not
/// move, or [past] a turn of [widest] or more — a corner ([StrokeCorners]),
/// unless its caller knows better —, which the line comes into rather than
/// round.
///
/// 🔬F-611 (iPhone, build 1105): UIKit made no sample of a finger for the
/// first 21–29 ms after its press, and the first segment was the chord of
/// that hole. On a circle of 100 px drawn four times a second it strays up to
/// 6.6 px off; this arc 0.1–1.0 px, by the scratch sums on the card
/// (2026-12-03). ⛔Not the post-correction's Catmull–Rom, uniform or
/// centripetal: its tangent at [past] leans toward the long chord and bends
/// the segment barely more than the straight line did (5.7 px).
///
/// A circular arc's controls stand chord / (3 · cos²(φ/2)) off its ends
/// along its tangents, φ the turn between the chord and either tangent;
/// cos²(φ/2) is (1 + cos φ) / 2, so no device trigonometry is called.
List<CanvasPoint>? openingArc({
  required CanvasPoint press,
  required CanvasPoint past,
  required CanvasPoint next,
  double widest = StrokeCorners.sharpest,
}) {
  final chordX = past.x - press.x;
  final chordY = past.y - press.y;
  final chord = math.sqrt(chordX * chordX + chordY * chordY);
  final wayX = next.x - past.x;
  final wayY = next.y - past.y;
  final way = math.sqrt(wayX * wayX + wayY * wayY);
  if (chord == 0 ||
      way == 0 ||
      turnBetween(press, past, next) >= widest) {
    return null;
  }
  final alongX = chordX / chord;
  final alongY = chordY / chord;
  final reach = 2 * chord / (3 * (1 + (alongX * wayX + alongY * wayY) / way));
  final arrivingX = wayX / way * reach;
  final arrivingY = wayY / way * reach;
  final onChord = arrivingX * alongX + arrivingY * alongY;
  return [
    press,
    CanvasPoint(
      x: press.x + 2 * onChord * alongX - arrivingX,
      y: press.y + 2 * onChord * alongY - arrivingY,
    ),
    CanvasPoint(x: past.x - arrivingX, y: past.y - arrivingY),
    past,
  ];
}

/// How far [press] lies inside the turn a hand goes on in — the circle
/// through the first, the middle and the last of [on] —, below nought outside
/// it. Null where they lie straight and turn no way.
double? insideTheTurn(CanvasPoint press, List<CanvasPoint> on) {
  final from = on.first;
  final midX = on[on.length ~/ 2].x - from.x;
  final midY = on[on.length ~/ 2].y - from.y;
  final toX = on.last.x - from.x;
  final toY = on.last.y - from.y;
  final turn = 2 * (midX * toY - midY * toX);
  if (turn == 0) {
    return null;
  }
  final mid = midX * midX + midY * midY;
  final to = toX * toX + toY * toY;
  final centre = CanvasPoint(
    x: from.x + (toY * mid - midY * to) / turn,
    y: from.y + (midX * to - toX * mid) / turn,
  );
  return centre.distanceTo(from) - centre.distanceTo(press);
}
