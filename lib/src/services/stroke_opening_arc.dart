import 'dart:math' as math;

import '../models/canvas_point.dart';
import 'stroke_corners.dart';

/// A way to go, a unit long.
typedef StrokeWay = ({double x, double y});

/// The curve a gap the device measured no point in is laid along, and the
/// way it arrives at its end.
typedef GapCurve = ({List<CanvasPoint> arc, StrokeWay arriving});

/// The curve a gap is filled with, from [from] to [to], where the device
/// measured no point between them: a cubic Bézier arriving at [to] the way
/// the hand went on — toward [next] —, leaving [from] the way [leaving]
/// points, each control as far off its end as a circular arc's with that
/// turn off the chord. With no [leaving] — the press, which has no way of
/// its own — it leaves at the arriving way's mirror across the chord: a
/// circular arc. Past a run the device drew straight ([runsStraight]) it
/// arrives the way from the run's last point — [before] — to [next]: across
/// the corner of two runs at a steady pace, the way a curve through their
/// ends goes there, and across a hand's own sample where the run was its
/// line. Null where there is no such curve: a gap or a way on
/// that did not move, an end that is a corner ([StrokeCorners]), which the
/// hand came into rather than round, or a way out that turns back more than
/// a third of a turn off the chord.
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
GapCurve? gapCurve({
  required CanvasPoint from,
  required CanvasPoint to,
  required CanvasPoint next,
  required StrokeWay? leaving,
  CanvasPoint? before,
}) {
  final on = _wayFrom(to, next);
  final chord = _wayFrom(from, to);
  if (on == null ||
      chord == null ||
      StrokeCorners.turnsSharply(from, to, next)) {
    return null;
  }
  final arriving = (before == null ? null : _wayFrom(before, next)) ?? on;
  final onChord = chord.x * arriving.x + chord.y * arriving.y;
  final out =
      leaving ??
      (
        x: 2 * onChord * chord.x - arriving.x,
        y: 2 * onChord * chord.y - arriving.y,
      );
  final length = from.distanceTo(to);
  double reach(StrokeWay way) {
    final along = chord.x * way.x + chord.y * way.y;
    return along < -0.5 ? double.nan : 2 * length / (3 * (1 + along));
  }

  final away = reach(out);
  final into = reach(arriving);
  if (away.isNaN || into.isNaN) {
    return null;
  }
  return (
    arc: [
      from,
      CanvasPoint(x: from.x + out.x * away, y: from.y + out.y * away),
      CanvasPoint(x: to.x - arriving.x * into, y: to.y - arriving.y * into),
      to,
    ],
    arriving: arriving,
  );
}

/// Whether [between] lie on the chord from [from] to [to] at a steady pace:
/// a run the device drew in a straight line toward a point it measured,
/// rather than samples of a hand. Each stands within [_straightness] of the
/// chord's length off it, and no step of the run, from [from] to [to], is
/// [_evenness] times as long as another.
///
/// 🗣️F-611 again (유저 2026-12-13, build 1109: 「어느 획이든 몇번 긋던
/// 시작구간이 직선이야」 — the stabilizer off, no matter): 🔬that build's
/// circle came in with no hole (`1st=4ms/6pt`, a sample every 4.2 ms, its
/// quickest step late in the stroke) and still opened as two straight
/// edges of 27 and 33 pt, flat within a pixel, then round: samples at a
/// steady pace along straight lines between points measured some 16–20 ms
/// apart — the hole 1105 showed (`1st=29ms/63pt`), drawn in. The points
/// are UIKit's own (`coalescedTouches`, native/pen apple.rs); nothing of
/// the app's draws them straight. A run is a gap the first one's law fills
/// ([gapCurve]). A hand's line taken for one is laid along a curve through
/// its own ends with its own ways, as straight or as round as it went.
bool runsStraight(
  CanvasPoint from,
  List<CanvasPoint> between,
  CanvasPoint to,
) {
  final chord = from.distanceTo(to);
  final within = _straightness * chord;
  var shortest = double.infinity;
  var longest = 0.0;
  var last = from;
  for (final point in [...between, to]) {
    if (point.distanceToSegment(from, to) > within) {
      return false;
    }
    final step = last.distanceTo(point);
    shortest = math.min(shortest, step);
    longest = math.max(longest, step);
    last = point;
  }
  return chord > 0 && longest <= _evenness * shortest;
}

/// How far off a run's chord its points may stand, of the chord: short of
/// the 4% a finger going round a circle of 90 pt at 7 pt a sample bends
/// four samples' chord, past a rounding of the device's to its pixels —
/// a third of a point — but on the slowest runs, whose chords stray from
/// the hand's line less than that (🔬scratch sums 12-13, on the card).
const double _straightness = 0.03;

/// How much longer one step of a run may be than another: past a rounding
/// of steps a few pixels long, short of the hole after a press — five to
/// nine steps long (F-611, build 1105).
const double _evenness = 3;

StrokeWay? _wayFrom(CanvasPoint from, CanvasPoint to) =>
    _unit(to.x - from.x, to.y - from.y);

StrokeWay? _unit(double x, double y) {
  final length = math.sqrt(x * x + y * y);
  return length == 0 ? null : (x: x / length, y: y / length);
}
