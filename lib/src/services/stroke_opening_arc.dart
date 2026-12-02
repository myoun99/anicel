import 'dart:math' as math;

import '../models/canvas_point.dart';
import 'stroke_corners.dart';

/// The curve a first segment is filled with where the device gave no point
/// between the press and the first move: a circular arc's cubic Bézier from
/// [press] to [firstMove], arriving the way the hand went next — from
/// [firstMove] to [next] — and leaving the press at that way's mirror across
/// the chord. Null where there is no such arc: a first move or a next one
/// that did not move, or a first move that is a corner ([StrokeCorners]),
/// which the hand came into rather than round.
///
/// 🔬F-611 (iPhone, builds 1093 · 1105): UIKit makes no sample of a finger
/// for the first 21–29 ms after its press and one every ~4.1 ms after —
/// read from the coalesced history ahead of the engine, none lost — so the
/// first segment was the chord of a hole five to seven samples wide. On a
/// circle of 100 px drawn four times a second that chord strays up to
/// 6.6 px off it; this arc 0.1–1.0 px, by the scratch sums on the card
/// (2026-12-03). ⛔Not the post-correction's Catmull–Rom, uniform or
/// centripetal: its tangent at the first move leans toward the long chord
/// and bends the segment barely more than the straight line did (5.7 px).
///
/// A circular arc's controls stand chord / (3 · cos²(φ/2)) off its ends
/// along its tangents, φ the turn between the chord and either tangent;
/// cos²(φ/2) is (1 + cos φ) / 2, so no device trigonometry is called.
List<CanvasPoint>? openingArc({
  required CanvasPoint press,
  required CanvasPoint firstMove,
  required CanvasPoint next,
}) {
  final chordX = firstMove.x - press.x;
  final chordY = firstMove.y - press.y;
  final chord = math.sqrt(chordX * chordX + chordY * chordY);
  final wayX = next.x - firstMove.x;
  final wayY = next.y - firstMove.y;
  final way = math.sqrt(wayX * wayX + wayY * wayY);
  if (chord == 0 ||
      way == 0 ||
      StrokeCorners.turnsSharply(press, firstMove, next)) {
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
    CanvasPoint(x: firstMove.x - arrivingX, y: firstMove.y - arrivingY),
    firstMove,
  ];
}
