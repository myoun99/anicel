import 'dart:math' as math;
import 'dart:ui' as ui;

import '../core/point_bounds.dart';
import '../models/canvas_point.dart';
import '../models/pasteboard_bounds.dart';

/// A selection region in canvas coordinates (P9): a closed polygon — the
/// rectangle marquee is its 4-corner special case, the lasso is the
/// freehand path as drawn.
class CanvasSelectionShape {
  CanvasSelectionShape(List<CanvasPoint> points)
    : points = List<CanvasPoint>.unmodifiable(points),
      assert(points.length >= 3, 'a selection polygon needs 3+ points');

  factory CanvasSelectionShape.rect({
    required double left,
    required double top,
    required double right,
    required double bottom,
  }) {
    final minX = math.min(left, right);
    final maxX = math.max(left, right);
    final minY = math.min(top, bottom);
    final maxY = math.max(top, bottom);
    return CanvasSelectionShape([
      CanvasPoint(x: minX, y: minY),
      CanvasPoint(x: maxX, y: minY),
      CanvasPoint(x: maxX, y: maxY),
      CanvasPoint(x: minX, y: maxY),
    ]);
  }

  /// 🚨THE WHOLE PICTURE — what a transform takes from a cel when nothing is
  /// selected (R26 #13: 「선택하지 않은 상황이어도 그림 전체를 이동」): the
  /// cel's tight INK bounds [content] (PS-style — the box frames the
  /// picture), the full canvas rect when there are none.
  ///
  /// ★ONE SHAPE PER CEL, AND EVERY CEL ASKS IT OF ITSELF. 🗣️유저 2026-09-24
  /// (H41): 「선택도구 사용했으면 어떤프레임이든 선택도구 안쪽만, 아니면 각자
  /// 그림 전체적용」 — the cel you stand on frames its own ink, and so does
  /// every other cel a range confirm lands on. Written once so the two
  /// cannot disagree about what 「the whole picture」 is.
  ///
  /// "The whole picture" means the whole PICTURE, pasteboard included. This
  /// used to clamp to the canvas rect, which was defended as "the same
  /// coverage the canvas-rect box had" — but the pasteboard is a first-class
  /// part of the drawing here, so a transform with nothing selected left the
  /// off-canvas ink standing still while the rest of the picture moved out
  /// from under it. The clamp stays, widened to the pasteboard: it is what
  /// keeps the box inside the finite wall every stage downstream (lift,
  /// resample, preview, commit) treats as the edge of the world.
  factory CanvasSelectionShape.wholePicture(
    PasteboardWall wall,
    ({int left, int top, int rightExclusive, int bottomExclusive})? content,
  ) {
    final width = wall.canvas.width.toDouble();
    final height = wall.canvas.height.toDouble();
    var left = 0.0;
    var top = 0.0;
    var right = width;
    var bottom = height;
    if (content != null) {
      final wallLeft = wall.left.toDouble();
      final wallTop = wall.top.toDouble();
      final wallRight = wall.rightExclusive.toDouble();
      final wallBottom = wall.bottomExclusive.toDouble();
      left = content.left.toDouble().clamp(wallLeft, wallRight);
      top = content.top.toDouble().clamp(wallTop, wallBottom);
      right = content.rightExclusive.toDouble().clamp(wallLeft, wallRight);
      bottom = content.bottomExclusive.toDouble().clamp(wallTop, wallBottom);
      if (right <= left || bottom <= top) {
        left = 0;
        top = 0;
        right = width;
        bottom = height;
      }
    }
    return CanvasSelectionShape([
      CanvasPoint(x: left, y: top),
      CanvasPoint(x: right, y: top),
      CanvasPoint(x: right, y: bottom),
      CanvasPoint(x: left, y: bottom),
    ]);
  }

  /// The ellipse inscribed in the drag's box, as a polygon.
  ///
  /// A polygon because that is the only thing the region model knows how to
  /// be — membership is an even-odd ray cast and the mask is a scanline
  /// fill, and both of those are already exact for a polygon of any size.
  /// So the question is not "curve or polygon" but how many sides, and the
  /// answer comes from the RADIUS: [_ellipseSegments] picks the smallest
  /// count whose chord sags less than half a canvas pixel. A small ellipse
  /// gets a dozen sides and a huge one gets hundreds, and neither pays for
  /// the other.
  ///
  /// Segments are canvas-space, not screen-space, deliberately: the mask is
  /// rasterized in canvas space, so a zoomed-in view shows more of the same
  /// polygon rather than a smoother one. Anything else would make the
  /// committed pixels depend on the zoom they were committed at.
  factory CanvasSelectionShape.ellipse({
    required double left,
    required double top,
    required double right,
    required double bottom,
  }) {
    final centerX = (left + right) / 2;
    final centerY = (top + bottom) / 2;
    final radiusX = (right - left).abs() / 2;
    final radiusY = (bottom - top).abs() / 2;
    final segments = _ellipseSegments(math.max(radiusX, radiusY));
    return CanvasSelectionShape([
      ..._onArc(
        centerX: centerX,
        centerY: centerY,
        radiusX: radiusX,
        radiusY: radiusY,
        perTurn: segments,
        from: 0,
        to: segments - 1,
      ),
    ]);
  }

  /// The rectangle of the drag's box with its corners rounded by [radius]
  /// (I-190-Q1, `CornerRoundness.radiusFor`) — each corner a quarter of the
  /// circle of that radius, walked by the ellipse's law and its code
  /// ([_onArc], sides by [_ellipseSegments]: no chord sags half a pixel).
  /// The radius stops at half the shorter side, where two corners meet (「작은
  /// 사각형에선 반지름이 짧은 변의 절반에서 멈춥니다」); none is the rectangle.
  factory CanvasSelectionShape.roundedRect({
    required double left,
    required double top,
    required double right,
    required double bottom,
    required double radius,
  }) {
    final minX = math.min(left, right);
    final maxX = math.max(left, right);
    final minY = math.min(top, bottom);
    final maxY = math.max(top, bottom);
    final r = math.min(radius, math.min(maxX - minX, maxY - minY) / 2);
    if (!(r > 0)) {
      return CanvasSelectionShape.rect(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
      );
    }
    final quarter = (_ellipseSegments(r) / 4).ceil();
    // Clockwise on the screen from the top edge, as the rectangle goes.
    final corners = [
      (x: maxX - r, y: minY + r, from: -quarter),
      (x: maxX - r, y: maxY - r, from: 0),
      (x: minX + r, y: maxY - r, from: quarter),
      (x: minX + r, y: minY + r, from: 2 * quarter),
    ];
    final points = <CanvasPoint>[];
    for (final corner in corners) {
      for (final point in _onArc(
        centerX: corner.x,
        centerY: corner.y,
        radiusX: r,
        radiusY: r,
        perTurn: 4 * quarter,
        from: corner.from,
        to: corner.from + quarter,
      )) {
        // Where a side has no length left, two corners meet in one point.
        if (points.isEmpty || !_samePlace(points.last, point)) {
          points.add(point);
        }
      }
    }
    if (_samePlace(points.last, points.first)) {
      points.removeLast();
    }
    return CanvasSelectionShape(points);
  }

  /// The points of the ellipse about ([centerX], [centerY]) at the angles
  /// `2π · i / perTurn`, i from [from] to [to] — the one way an outline here
  /// walks a curve.
  static Iterable<CanvasPoint> _onArc({
    required double centerX,
    required double centerY,
    required double radiusX,
    required double radiusY,
    required int perTurn,
    required int from,
    required int to,
  }) sync* {
    for (var i = from; i <= to; i += 1) {
      final angle = 2 * math.pi * i / perTurn;
      yield CanvasPoint(
        x: centerX + radiusX * math.cos(angle),
        y: centerY + radiusY * math.sin(angle),
      );
    }
  }

  /// Whether [a] and [b] are one point, but for the last bits of their sums.
  static bool _samePlace(CanvasPoint a, CanvasPoint b) =>
      (a.x - b.x).abs() < 1e-9 && (a.y - b.y).abs() < 1e-9;

  /// Sides enough that the chord sags less than [_ellipseSagPx] from the
  /// true arc: for radius r and n sides the sag is `r · (1 − cos(π/n))`,
  /// solved for n. Clamped at both ends — the floor keeps a tiny ellipse
  /// from degenerating into a triangle, and the ceiling keeps a huge one
  /// from turning a selection into a point cloud.
  static int _ellipseSegments(double radius) {
    if (radius <= _ellipseSagPx) {
      return _ellipseMinSegments;
    }
    final exact = math.pi / math.acos(1 - _ellipseSagPx / radius);
    return exact.ceil().clamp(_ellipseMinSegments, _ellipseMaxSegments);
  }

  static const double _ellipseSagPx = 0.5;
  static const int _ellipseMinSegments = 12;
  static const int _ellipseMaxSegments = 512;

  final List<CanvasPoint> points;

  /// Whether [point] is inside: the even-odd cast by the engine's own
  /// integer inequality (gpu-int-spec-canvas 1b S1, region.wgsl's
  /// `region_first_right`). Every point in Q.8 — 1/256 px, rounded as the
  /// engine rounds them —; an edge crosses the point's line when one end is
  /// above it and the other not, half-open, so a vertex on the line
  /// toggles once; and it counts when it crosses right of the point:
  /// sign(D)·(A.x·D + (B.x − A.x)·(Y − A.y) − X·D) > 0, D = B.y − A.y. No
  /// division and no rounding but the points': a pixel centre is in here
  /// exactly when the engine's mask holds it — the spec's ⚠️「히트 테스트도
  /// 같은 정수 부등식으로」, the one reading of a selection the CPU keeps.
  ///
  /// ↩️Till 2026-11-14 it cast in f64 (`edgeStraddles` · `edgeCrossingX`,
  /// shared with the lift mask's CPU scanline — the audit's clone scan,
  /// 2026-09-06) while the engine's mask rounded the vertices: a right
  /// edge at x = 7.501 put the centre 7.5 in for the hit test and out for
  /// what a lift moved.
  bool containsPoint(CanvasPoint point) {
    final x = _q8(point.x);
    final y = _q8(point.y);
    var inside = false;
    for (var i = 0, j = points.length - 1; i < points.length; j = i, i += 1) {
      final (ax, ay) = (_q8(points[i].x), _q8(points[i].y));
      final (bx, by) = (_q8(points[j].x), _q8(points[j].y));
      if ((ay > y) == (by > y)) {
        continue;
      }
      final rise = by - ay;
      final right = ax * rise + (bx - ax) * (y - ay) - x * rise;
      if (rise > 0 ? right > 0 : right < 0) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// [value] in Q.8, as the engine holds a point (`quantized` in
  /// rust/src/kernels/mask/region.rs — nearest, ties away from zero).
  static int _q8(double value) => (value * 256).round();

  CanvasSelectionShape translated({required double dx, required double dy}) {
    return CanvasSelectionShape([
      for (final point in points) CanvasPoint(x: point.x + dx, y: point.y + dy),
    ]);
  }

  /// This outline cut at [wall] — the pasteboard's edge, past which no
  /// selection may reach (I-23, 유저 2026-09-30: 「페이스트보드 밖도
  /// 선택가능하네? 해당부분 안으로만 가능하게 구조적으로 변경하면서 작업」).
  ///
  /// Sutherland–Hodgman: the outline is cut by each side of the wall in
  /// turn — ONE half-plane pass ([_cutBy]), asked of four sides. A point ON
  /// the wall is inside, and a crossing lands exactly on the wall line
  /// rather than a rounding error off it, so cutting again finds nothing to
  /// do. What the cut adds along the wall is a run ON the wall line, where
  /// no pixel centre lies, so the even-odd fill of the result is the old
  /// fill inside the wall — a lasso that crosses itself included.
  ///
  /// This shape itself when every point is already inside; null when too
  /// little is left to enclose anything.
  CanvasSelectionShape? clippedTo(ui.Rect wall) {
    final sides = _sidesOf(wall);
    if (points.every((point) => sides.every((side) => _keeps(side, point)))) {
      return this;
    }
    var kept = points;
    for (final side in sides) {
      kept = _cutBy(side, kept);
      if (kept.length < 3) {
        return null;
      }
    }
    final box = pointsBounds([
      for (final point in kept) ui.Offset(point.x, point.y),
    ]);
    if (box.width <= 0 || box.height <= 0) {
      return null;
    }
    return CanvasSelectionShape(kept);
  }

  /// Value equality (R28-S: the composite region compares step by step,
  /// and the ants painter's [CustomPainter.shouldRepaint] rides on it).
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! CanvasSelectionShape ||
        other.points.length != points.length) {
      return false;
    }
    for (var i = 0; i < points.length; i += 1) {
      if (other.points[i] != points[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(points);
}

/// One side of a wall, as a half-plane: a point is kept when
/// `sign · (c − bound) ≤ 0`, where `c` is its x if [bindsX] and its y
/// otherwise — the line itself included.
typedef _WallSide = ({bool bindsX, double bound, double sign});

/// [wall]'s four sides.
List<_WallSide> _sidesOf(ui.Rect wall) => [
  (bindsX: true, bound: wall.left, sign: -1.0),
  (bindsX: true, bound: wall.right, sign: 1.0),
  (bindsX: false, bound: wall.top, sign: -1.0),
  (bindsX: false, bound: wall.bottom, sign: 1.0),
];

/// [point]'s coordinate across [side]'s line.
double _across(_WallSide side, CanvasPoint point) =>
    side.bindsX ? point.x : point.y;

bool _keeps(_WallSide side, CanvasPoint point) =>
    side.sign * (_across(side, point) - side.bound) <= 0;

/// Sutherland–Hodgman's one pass: [points] cut by [side].
List<CanvasPoint> _cutBy(_WallSide side, List<CanvasPoint> points) {
  final kept = <CanvasPoint>[];
  var previous = points.last;
  for (final current in points) {
    final inside = _keeps(side, current);
    if (inside != _keeps(side, previous)) {
      kept.add(_crossing(side, previous, current));
    }
    if (inside) {
      kept.add(current);
    }
    previous = current;
  }
  return kept;
}

/// Where the edge [a]–[b] meets [side]'s line — ON it: the coordinate
/// across the line is the bound itself, never a quotient that lands a
/// rounding error to either side.
CanvasPoint _crossing(_WallSide side, CanvasPoint a, CanvasPoint b) {
  final t =
      (side.bound - _across(side, a)) / (_across(side, b) - _across(side, a));
  return side.bindsX
      ? CanvasPoint(x: side.bound, y: _between(a.y, b.y, t))
      : CanvasPoint(x: _between(a.x, b.x, t), y: side.bound);
}

/// [from] → [to] at [t], held between the two.
///
/// ⚠️Not a nicety: rounding can carry the interpolation an ulp past an end,
/// and so past a side an earlier pass already cut to — and then the cut
/// outline pokes out of the wall, and cutting it again is not a no-op.
double _between(double from, double to, double t) =>
    (from + (to - from) * t).clamp(math.min(from, to), math.max(from, to));
