import '../models/canvas_point.dart';
import 'bezier_laying.dart';
import 'input/pen_readings.dart';

/// The line through a pen's points as Clip Studio draws it: straight from the
/// first to the middle of the way to the second, then from the middle of each
/// piece to the middle of the next — bent toward the point between them, a
/// quadratic Bézier with that point its control — and straight again from the
/// last middle to where the pen went up.
///
/// 🗣️유저 2026-12-31 (F-749-Q2): 「빠른 획을 곡선으로 잇기 처음부터 켜두자.
/// 근데 클튜랑 동일하게 되는게 목표긴해. 사람들 클튜기준이니까」, and of its own
/// formula: 「빠른곡선은 클튜와 같은 식으로 바꾸고 1.0.2에 기본켬으로 넣도록」.
/// 🔬검증/메인PC 2026-12-31 (card a-joined-stroke-is-clip-studios-own), Clip
/// Studio's own lines through points sent to it, off by 0.002 to 0.10 px on
/// average: at every distance between points and round every corner — no
/// threshold, and no corner kept.
///
/// ⛔NO POINT IS WAITED FOR (유저 2026-12-25: no way that has the line come
/// later than the pen). The way through a point is known once the next has
/// come, so the line is told in two: what [StrokeCurveStep.stays], and the
/// last half of a piece, [StrokeCurveStep.ahead] — straight to the pen, shown
/// and taken back at the next point (`BrushStrokeDabs.ahead`).
///
/// A CORNER A BRUSH KEEPS IS KEPT (角をとがらせる, F-418-Q11): the line goes
/// to the corner and begins anew there ([turns]), and the 後補正 finds the
/// corners it keeps on [points], the line before it was bent. 🔬Clip Studio's
/// (검증/메인PC 2027-01-01, a V of a right angle): with it on, straight to the
/// corner whether the points lay 10 or 40 px apart; off, the corner cut by a
/// fifth of that, as bent here.
///
/// ↩️For six days a piece was bent as its own last point came, by the turns
/// before it, and only between points far apart (F-749): 0.6 to 4.0 px off
/// Clip Studio's line on average.
class StrokeCurve {
  /// The line begins at [start].
  StrokeCurve({required PenPoint start})
    : _stands = start,
      _last = start,
      points = [start];

  /// The points the line has gone by, as they came.
  final List<PenPoint> points;

  /// Where what stays of the line ends: the middle of the last piece, or the
  /// first point.
  PenPoint _stands;

  /// The pen's last point.
  PenPoint _last;

  /// Whether the line has moved.
  bool _moved = false;

  /// The line goes on to [point].
  StrokeCurveStep to(PenPoint point) {
    final from = _last;
    _last = point;
    points.add(point);
    // The pen rests: nothing turns there.
    if (from.position == point.position) {
      return (stays: const [], ahead: point);
    }
    final begins = _stands;
    final middle = _between(from, point, 0.5);
    _stands = middle;
    if (!_moved) {
      _moved = true;
      return (stays: [middle], ahead: point);
    }
    return (stays: _bent(begins, from, middle), ahead: point);
  }

  /// The pen goes up: the rest of the line, to its last point — none where it
  /// stands there.
  List<PenPoint> finish() => _moved ? [_last] : const [];

  /// The line turns a corner that is kept where it has got to: the rest of it,
  /// to there — and it goes on from there as from its first point.
  List<PenPoint> turns() {
    final rest = finish();
    _stands = _last;
    _moved = false;
    return rest;
  }

  /// The way from [from] to [to], bent toward [by]: what the pen reads goes
  /// along it as the way does.
  static List<PenPoint> _bent(PenPoint from, PenPoint by, PenPoint to) {
    final laid = laidBezier([from.position, by.position, to.position]);
    return [
      for (final (index, position) in laid.indexed)
        (
          position: position,
          readings: _readingsAlong(
            from.readings,
            by.readings,
            to.readings,
            (index + 1) / laid.length,
          ),
        ),
    ];
  }

  static PenReadings _readingsAlong(
    PenReadings from,
    PenReadings by,
    PenReadings to,
    double share,
  ) => readingsBetween(
    readingsBetween(from, by, share),
    readingsBetween(by, to, share),
    share,
  );

  static PenPoint _between(PenPoint from, PenPoint to, double share) => (
    position: CanvasPoint.lerp(from.position, to.position, share),
    readings: readingsBetween(from.readings, to.readings, share),
  );
}

/// The line gone on by a point ([StrokeCurve.to]): the points it is laid
/// through and stays, and where it is shown to meanwhile.
typedef StrokeCurveStep = ({List<PenPoint> stays, PenPoint ahead});
