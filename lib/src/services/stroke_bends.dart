import 'dart:math' as math;

import '../core/turn_trig.dart';
import '../models/canvas_point.dart';
import 'bezier_laying.dart';
import 'input/pen_readings.dart';
import 'stroke_corners.dart';

/// The line between two of a pen's points, bent the way the hand turns —
/// where they stand so far apart that a straight piece shows as one, and
/// nowhere else.
///
/// 🗣️유저 2026-12-25 (F-749): 「그렇게 하자」, of a curve in the pieces between
/// points far apart alone, behind a switch, and of no way that has the line
/// come later than the pen. A quick stroke's points stand tens of pixels
/// apart, and straight pieces between them are a polygon.
///
/// ⛔NO POINT IS WAITED FOR: a piece is bent as its last point comes, by the
/// turns the line has made till there, and it ends on that point. A curve
/// through a point and the next — what a spline is — is known only once the
/// next has come, and the line would trail by as much.
///
/// So the bend is a guess, and the careful one: of the last two turns, a
/// pixel of the way, the lesser — and none where they turn apart, which is a
/// wobble or the middle of an S. A turn is one of the hand's once it goes on,
/// and one alone is left as it was drawn: 🔬bent at the first, a line swung
/// 3 px out past a turn of 40° between points 30 px apart.
class StrokeBends {
  /// The line begins at [start], on a canvas seen at [zoom] — read once, as
  /// the lock's travel is (`kRayLockTravel`).
  StrokeBends({required PenPoint start, required double zoom})
    : _last = start,
      _farApart = zoom > 0 ? farApart / zoom : farApart;

  /// The least two points stand apart for the piece between them to be bent,
  /// in pixels of the SCREEN: what makes a turn between nearer points no turn
  /// is the hand's tremble, and that is as large on the glass at any zoom.
  ///
  /// 🔬2026-12-25, nine strokes of a pen on the user's PC, a point every 5 px
  /// in the middle, and the same with every third point: from 6 to 8 a slow
  /// line is what it was (its wobble 0.080) and a quick one as round as from
  /// any (0.149 to 0.076). From 3 to 5 the slow line wobbled more, 0.083 to
  /// 0.091. ⚠️Nine strokes, one pen. (GIMP bends from 6 on and Drawpile from
  /// 8, read as what they do.)
  static const double farApart = 7;

  /// [farApart] in the canvas's pixels.
  final double _farApart;

  PenPoint _last;

  /// The piece that ends at [_last]: the way from its first point, how long
  /// it is, how the line turned into it — a pixel of the way, signed, nought
  /// where it went straight or round a corner — and the way it arrives where
  /// it was bent, none where it is straight. None before the line has moved,
  /// and none after a short piece: points a pixel or two apart, told in whole
  /// pixels, say no way to go on in.
  ({_Way chord, double length, double turns, _Way? arrives})? _piece;

  /// The line goes on to [point]: the points it is laid through, the last
  /// [point] itself — it alone, where the piece is short or there is no turn
  /// to bend it by.
  List<PenPoint> to(PenPoint point) {
    final from = _last;
    _last = point;
    final length = from.position.distanceTo(point.position);
    if (length < _farApart) {
      _piece = null;
      return [point];
    }
    final chord = _Way.between(from.position, point.position);
    final before = _piece;
    final corner =
        before != null &&
        StrokeCorners.turnsSharply(
          CanvasPoint(
            x: from.position.x - before.chord.x,
            y: from.position.y - before.chord.y,
          ),
          from.position,
          CanvasPoint(
            x: from.position.x + chord.x,
            y: from.position.y + chord.y,
          ),
        );
    final turns = before == null || corner
        ? 0.0
        : before.chord.turnTo(chord) / ((before.length + length) / 2);
    final turned = before?.turns ?? 0;
    final bend = turns * turned <= 0
        ? 0.0
        : turns.sign * math.min(turns.abs(), turned.abs());
    // On from where a bent piece left off; the first bent leaves as it
    // arrives, an arc over its chord.
    final leaves = corner ? null : before?.arrives;
    final arrives = bend == 0 ? null : chord.turned(bend * length / 2);
    _piece = (chord: chord, length: length, turns: turns, arrives: arrives);
    return leaves == null && arrives == null
        ? [point]
        : _laid(
            from,
            point,
            leaves: leaves ?? chord.turned(-bend * length / 2),
            arrives: arrives ?? chord,
          );
  }

  /// The piece between [from] and [to], short of the first, that [leaves]
  /// the one and [arrives] at the other: what the pen read goes along it by
  /// its share of the way.
  static List<PenPoint> _laid(
    PenPoint from,
    PenPoint to, {
    required _Way leaves,
    required _Way arrives,
  }) {
    final length = from.position.distanceTo(to.position);
    final chord = _Way.between(from.position, to.position);
    final laid = laidBezier([
      from.position,
      _off(from.position, leaves, chord, length),
      _off(to.position, arrives, chord, -length),
      to.position,
    ]);
    return [
      for (final (index, position) in laid.indexed.take(laid.length - 1))
        (
          position: position,
          readings: readingsBetween(
            from.readings,
            to.readings,
            (index + 1) / laid.length,
          ),
        ),
      to,
    ];
  }

  /// The control of a circular arc's Bézier over a chord [length] long, off
  /// its end [at] along [way] — backwards for a length below nought: chord /
  /// (3 · cos²(φ/2)), φ the turn between the two (`openingArc` has why).
  static CanvasPoint _off(
    CanvasPoint at,
    _Way way,
    _Way chord,
    double length,
  ) {
    final reach = 2 * length / (3 * (1 + way.x * chord.x + way.y * chord.y));
    return CanvasPoint(x: at.x + way.x * reach, y: at.y + way.y * reach);
  }
}

/// A way a line goes, one long.
extension type const _Way._(({double x, double y}) _way) {
  _Way.between(CanvasPoint from, CanvasPoint to) : _way = from.wayTo(to);

  double get x => _way.x;
  double get y => _way.y;

  /// How far it turns to go [other], in degrees, signed.
  double turnTo(_Way other) =>
      math.atan2(x * other.y - y * other.x, x * other.x + y * other.y) *
      180 /
      math.pi;

  /// This way turned by [degrees].
  _Way turned(double degrees) => _Way._(PlaneTurn(degrees).apply(x, y));
}
