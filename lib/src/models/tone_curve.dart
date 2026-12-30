import '../core/collection_equality.dart';
import 'brush_pressure_curve.dart';
import 'drawn_value.dart';
import 'property_track_cut.dart' show sameNumber;

/// A CURVE FROM WHAT IS PUT IN TO WHAT COMES OUT, 0…1 either way, through
/// the points it is drawn by — a channel's of fx Curves.
///
/// 📐Through them it is F. N. Fritsch and J. Butland's piecewise cubic ("A
/// Method for Constructing Local Monotone Piecewise Cubic Interpolants",
/// SIAM J. Sci. Stat. Comput. 5, 1984): it rises where they rise and falls
/// where they fall, so nothing between two of them comes out darker or
/// lighter than both.
///
/// 🚨THE POINTS LIE ON IT, where they pull a pen's from off it
/// ([BrushPressureCurve], F-456, as Clip Studio's 影響元 graph has them): a
/// point of a tone's curve says what that tone comes out as — in every tool
/// that has one, After Effects' Curves among them.
final class ToneCurve implements DrawnValue, PointCurve {
  ToneCurve(List<BrushCurvePoint> points)
    : points = checkedCurvePoints(points, of: 'ToneCurve');

  const ToneCurve._straight()
    : points = const [BrushCurvePoint(0, 0), BrushCurvePoint(1, 1)];

  /// What comes out as it was put in.
  static const ToneCurve straight = ToneCurve._straight();

  @override
  final List<BrushCurvePoint> points;

  @override
  bool get goesThroughItsPoints => true;

  /// A function, so that how steep the curve is at each point is worked out
  /// once for all it is asked.
  @override
  double Function(double value) get reads {
    final steep = _steepAt(points);
    return (value) {
      final to = points
          .indexWhere((point) => point.x >= value, 1)
          .clamp(1, points.length - 1);
      final (from, next) = (points[to - 1], points[to]);
      final wide = next.x - from.x;
      final on = ((value - from.x) / wide).clamp(0.0, 1.0);
      final left = 1 - on;
      // Hermite's cubic over the span.
      return (1 + 2 * on) * left * left * from.y +
          on * left * left * wide * steep[to - 1] +
          on * on * (3 - 2 * on) * next.y -
          on * on * left * wide * steep[to];
    };
  }

  /// How steep the curve is at each of [points].
  static List<double> _steepAt(List<BrushCurvePoint> points) {
    final wide = [
      for (var at = 1; at < points.length; at += 1)
        points[at].x - points[at - 1].x,
    ];
    final chord = [
      for (var at = 1; at < points.length; at += 1)
        (points[at].y - points[at - 1].y) / wide[at - 1],
    ];
    if (chord.length == 1) {
      return [chord.single, chord.single];
    }
    final last = chord.length - 1;
    return [
      _steepAtAnEnd(wide[0], wide[1], chord[0], chord[1]),
      for (var at = 1; at <= last; at += 1)
        _steepBetween(wide[at - 1], wide[at], chord[at - 1], chord[at]),
      _steepAtAnEnd(wide[last], wide[last - 1], chord[last], chord[last - 1]),
    ];
  }

  /// At a point between two chords: none where it turns, and otherwise their
  /// harmonic mean, the narrower span's the more of it.
  static double _steepBetween(
    double before,
    double after,
    double chordBefore,
    double chordAfter,
  ) {
    if (chordBefore * chordAfter <= 0) {
      return 0;
    }
    final (one, other) = (2 * after + before, after + 2 * before);
    return (one + other) / (one / chordBefore + other / chordAfter);
  }

  /// At an end: as the parabola through it and the next two has it, held to
  /// what keeps the span between its two points.
  static double _steepAtAnEnd(
    double wide,
    double next,
    double chord,
    double chordNext,
  ) {
    final steep = ((2 * wide + next) * chord - wide * chordNext) /
        (wide + next);
    if (steep * chord <= 0) {
      return 0;
    }
    return chord * chordNext <= 0 && steep.abs() > 3 * chord.abs()
        ? 3 * chord
        : steep;
  }

  /// Point by point — and between two of unlike counts by what each comes
  /// out as over every point of the two.
  @override
  ToneCurve towards(covariant ToneCurve next, double t) {
    double walked(double from, double to) => from + (to - from) * t;
    if (points.length == next.points.length) {
      return ToneCurve([
        for (final (at, point) in points.indexed)
          BrushCurvePoint(
            walked(point.x, next.points[at].x),
            walked(point.y, next.points[at].y),
          ),
      ]);
    }
    final (here, there) = (reads, next.reads);
    Iterable<double> of(ToneCurve curve) =>
        curve.points.map((point) => point.x);
    return ToneCurve([
      for (final x in placesOfBoth(of(this), of(next)))
        BrushCurvePoint(x, walked(here(x), there(x)).clamp(0.0, 1.0)),
    ]);
  }

  @override
  bool isAbout(covariant ToneCurve other) => listsMatch(
    points,
    other.points,
    (one, other) => sameNumber(one.x, other.x) && sameNumber(one.y, other.y),
  );

  @override
  List<double> toJson() => [
    for (final point in points) ...[point.x, point.y],
  ];

  factory ToneCurve.fromJson(Object? json) =>
      ToneCurve(curvePointsOf(json! as List<dynamic>));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ToneCurve && listEquals(other.points, points);

  @override
  int get hashCode => Object.hashAll(points);

  @override
  String toString() => 'ToneCurve($points)';
}
