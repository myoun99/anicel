import 'dart:math' as math;

import '../core/turn_trig.dart';
import '../core/unit_direction.dart';
import 'canvas_point.dart';

/// A 2-D affine map, `[a c tx; b d ty]` — the shape a symmetry copy takes.
///
/// Position is the ONLY thing a guide transforms. Stamp angle, tip
/// direction and velocity all fall out of the transformed points
/// downstream, which is the reason guides act on INPUT rather than on the
/// rasterised result: a mirrored stroke is a stroke that was drawn
/// mirrored, not a picture that was flipped afterwards.
class GuideTransform {
  const GuideTransform(this.a, this.b, this.c, this.d, this.tx, this.ty);

  const GuideTransform.identity() : this(1, 0, 0, 1, 0, 0);

  /// The transform [map] is, read off three points of it — [map] being one
  /// that keeps lines straight and side by side, as a cel's placement does.
  factory GuideTransform.of(CanvasPoint Function(CanvasPoint point) map) {
    const span = 1024.0;
    final zero = map(CanvasPoint(x: 0, y: 0));
    final across = map(CanvasPoint(x: span, y: 0));
    final down = map(CanvasPoint(x: 0, y: span));
    return GuideTransform(
      (across.x - zero.x) / span,
      (across.y - zero.y) / span,
      (down.x - zero.x) / span,
      (down.y - zero.y) / span,
      zero.x,
      zero.y,
    );
  }

  final double a;
  final double b;
  final double c;
  final double d;
  final double tx;
  final double ty;

  bool get isIdentity =>
      a == 1 && b == 0 && c == 0 && d == 1 && tx == 0 && ty == 0;

  /// Nothing but a move: every direction is left as it is.
  bool get isPureTranslation => a == 1 && b == 0 && c == 0 && d == 1;

  /// Whether this copy is a REFLECTION rather than a rotation — the sign of
  /// the determinant. Asymmetric brush tips read this to know they are
  /// drawing left-handed.
  bool get flipsHandedness => a * d - b * c < 0;

  CanvasPoint apply(CanvasPoint point) => CanvasPoint(
    x: a * point.x + c * point.y + tx,
    y: b * point.x + d * point.y + ty,
  );

  /// A [GuideAxis] angle after this map.
  ///
  /// An axis points along `(cos φ, sin φ)` — the plain canvas convention,
  /// unlike a dab's tip angle, which is measured the other way round. Two
  /// methods rather than one flag: the two conventions are a standing trap
  /// and naming them apart is what keeps them straight.
  double mapAxisAngleDegrees(double angleDegrees) {
    final radians = angleDegrees * math.pi / 180;
    final dirX = math.cos(radians);
    final dirY = math.sin(radians);
    final mappedX = a * dirX + c * dirY;
    final mappedY = b * dirX + d * dirY;
    if (mappedX == 0 && mappedY == 0) return angleDegrees;
    return math.atan2(mappedY, mappedX) * 180 / math.pi;
  }

  /// A direction (not a position) under this map, renormalised. Null when
  /// the map collapses it.
  ({double dx, double dy})? mapDirection(double dx, double dy) =>
      unitDirection(a * dx + c * dy, b * dx + d * dy);

  /// A brush dab's tip angle after this map — the tip turns with its copy.
  ///
  /// `BrushDab.angleDegrees` is the VISUAL counter-clockwise rotation of the
  /// tip's major axis, and canvas coordinates run y-down, so the axis points
  /// along `(cos α, −sin α)`. Mapping that direction and reading the angle
  /// back covers rotations and reflections with one rule — the alternative
  /// is a sign case per transform kind, which is where this sort of thing
  /// usually goes wrong.
  ///
  /// The tip axis is the axis direction at −α, so this is the axis map
  /// conjugated by negation — cos is even and sin is odd, so `(cos α,
  /// −sin α)` IS the axis direction at `−α`, and the tip's `−atan2` is the
  /// negation of the axis result. The collapse branch returns `−(−α) = α`
  /// on both.
  double mapTipAngleDegrees(double angleDegrees) =>
      -mapAxisAngleDegrees(-angleDegrees);

  /// This map run backwards — null for one that lays everything flat.
  GuideTransform? get back {
    final over = a * d - b * c;
    if (over == 0) {
      return null;
    }
    return GuideTransform(
      d / over,
      -b / over,
      -c / over,
      a / over,
      (c * ty - d * tx) / over,
      (b * tx - a * ty) / over,
    );
  }

  /// How many times as large it lays a thing, whichever way the thing lies:
  /// the side of the square a square one a side comes to.
  double get grows => math.sqrt((a * d - b * c).abs());

  /// `this ∘ other` — apply [other] first.
  GuideTransform compose(GuideTransform other) => GuideTransform(
    a * other.a + c * other.b,
    b * other.a + d * other.b,
    a * other.c + c * other.d,
    b * other.c + d * other.d,
    a * other.tx + c * other.ty + tx,
    b * other.tx + d * other.ty + ty,
  );

  /// A rotation of [degrees] (clockwise-positive, matching the transform
  /// lanes) about [origin].
  factory GuideTransform.rotation(CanvasPoint origin, double degrees) {
    final turn = PlaneTurn(degrees);
    final turned = turn.apply(origin.x, origin.y);
    return GuideTransform(
      turn.cos,
      turn.sin,
      -turn.sin,
      turn.cos,
      origin.x - turned.x,
      origin.y - turned.y,
    );
  }

  /// A reflection across the line through [origin] at [degrees].
  factory GuideTransform.reflection(CanvasPoint origin, double degrees) {
    final radians = degrees * math.pi / 180;
    final cos2 = math.cos(2 * radians);
    final sin2 = math.sin(2 * radians);
    return GuideTransform(
      cos2,
      sin2,
      sin2,
      -cos2,
      origin.x - cos2 * origin.x - sin2 * origin.y,
      origin.y - sin2 * origin.x + cos2 * origin.y,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GuideTransform &&
          other.a == a &&
          other.b == b &&
          other.c == c &&
          other.d == d &&
          other.tx == tx &&
          other.ty == ty;

  @override
  int get hashCode => Object.hash(a, b, c, d, tx, ty);

  @override
  String toString() => 'GuideTransform([$a $c $tx; $b $d $ty])';
}
