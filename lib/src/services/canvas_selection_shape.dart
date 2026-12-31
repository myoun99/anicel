import 'dart:math' as math;
import 'dart:ui' as ui;

import '../core/alike_maths.dart';
import '../models/canvas_point.dart';
import '../models/corner_roundness.dart';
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
  /// the other. A mask drawn on a row, whose edge shows how much of each
  /// pixel it covers, says a finer [sag] of its own (`maskRing`).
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
    double sag = _ellipseSagPx,
  }) {
    final centerX = (left + right) / 2;
    final centerY = (top + bottom) / 2;
    final radiusX = (right - left).abs() / 2;
    final radiusY = (bottom - top).abs() / 2;
    final segments = _ellipseSegments(math.max(radiusX, radiusY), sag: sag);
    return CanvasSelectionShape([
      ..._onArc(
        (x: centerX, y: centerY, radiusX: radiusX, radiusY: radiusY),
        perTurn: segments.toDouble(),
        steps: segments - 1,
      ),
    ]);
  }

  /// The rectangle [box], clockwise on the screen from its top left, its
  /// corners rounded as [roundness] tells (I-190-Q1, [roundedPolygon]).
  factory CanvasSelectionShape.roundedRect(
    ui.Rect box, {
    required CornerRoundness roundness,
  }) => CanvasSelectionShape.roundedPolygon([
    CanvasPoint(x: box.left, y: box.top),
    CanvasPoint(x: box.right, y: box.top),
    CanvasPoint(x: box.right, y: box.bottom),
    CanvasPoint(x: box.left, y: box.bottom),
  ], roundness);

  /// 「정다각형」 (I-190-Q3): the polygon of [corners] equal sides whose
  /// corners stand on the ellipse inscribed in [box] — the first straight
  /// up, the rest clockwise on the screen, placed by the ellipse's own walk
  /// ([_onArc]) — its corners rounded as [roundness] tells
  /// ([roundedPolygon]). In a square box its sides are all one length.
  factory CanvasSelectionShape.regularPolygon(
    ui.Rect box, {
    required int corners,
    CornerRoundness roundness = CornerRoundness.sharp,
  }) => CanvasSelectionShape.roundedPolygon([
    ..._onArc(
      (
        x: box.center.dx,
        y: box.center.dy,
        radiusX: box.width / 2,
        radiusY: box.height / 2,
      ),
      from: -math.pi / 2,
      perTurn: corners.toDouble(),
      steps: corners - 1,
    ),
  ], roundness);

  /// [corners] — an outline that turns one way all round, its corners in
  /// order — each corner cut by the arc of the circle that touches its two
  /// sides, of the radius [roundness] tells (`CornerRoundness.radiusFor`),
  /// walked by the ellipse's law and its code ([_onArc], sides by
  /// [_ellipseSegments]: no chord sags half a pixel).
  ///
  /// The radius stops at the ROUNDEST the outline takes: where the arcs of
  /// two neighbouring corners meet on the side between them — on a
  /// rectangle, half its shorter side (「작은 사각형에선 반지름이 짧은 변의
  /// 절반에서 멈춥니다」). None is the outline as it stands, and so is one
  /// with a side of no length, which has no way to turn.
  ///
  /// ↩️The rectangle's corners were walked by a quarter turn each, its own
  /// code, until the regular polygon took the same law (🗣️I-190-Q3 「모서리
  /// 둥글기(Q1)가 사각형과 같은 법으로」).
  factory CanvasSelectionShape.roundedPolygon(
    List<CanvasPoint> corners,
    CornerRoundness roundness,
  ) {
    final turns = [
      for (var i = 0; i < corners.length; i += 1) _Turn.at(corners, i),
    ];
    var roundest = double.infinity;
    for (var i = 0; i < turns.length; i += 1) {
      final next = turns[(i + 1) % turns.length];
      roundest = math.min(
        roundest,
        turns[i].sideAhead / (turns[i].reachPerRadius + next.reachPerRadius),
      );
    }
    final radius = math.min(roundness.radiusFor(roundest), roundest);
    if (!(radius > 0)) {
      return CanvasSelectionShape(corners);
    }
    final points = <CanvasPoint>[];
    for (final turn in turns) {
      for (final point in turn.arc(radius)) {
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

  /// The points of [oval] — about ([x], [y]) — at the angle [from] and at
  /// every `2π / perTurn` on from it, [steps] of them past it: the one way
  /// an outline here walks a curve. A [perTurn] below zero walks the other
  /// way round.
  static Iterable<CanvasPoint> _onArc(
    ({double x, double y, double radiusX, double radiusY}) oval, {
    double from = 0,
    required double perTurn,
    required int steps,
  }) sync* {
    for (var i = 0; i <= steps; i += 1) {
      final angle = from + 2 * math.pi * i / perTurn;
      yield CanvasPoint(
        x: oval.x + oval.radiusX * alikeCos(angle),
        y: oval.y + oval.radiusY * alikeSin(angle),
      );
    }
  }

  /// Whether [a] and [b] are one point, but for the last bits of their sums.
  static bool _samePlace(CanvasPoint a, CanvasPoint b) =>
      (a.x - b.x).abs() < 1e-9 && (a.y - b.y).abs() < 1e-9;

  /// Sides enough that the chord sags less than [sag] from the true arc:
  /// for radius r and n sides the sag is `r · (1 − cos(π/n))`, solved for
  /// n. Clamped at both ends — the floor keeps a tiny ellipse from
  /// degenerating into a triangle, and the ceiling keeps a huge one from
  /// turning a selection into a point cloud: as many more sides as a finer
  /// [sag] asks.
  static int _ellipseSegments(double radius, {double sag = _ellipseSagPx}) {
    if (radius <= sag) {
      return _ellipseMinSegments;
    }
    final exact = math.pi / math.acos(1 - sag / radius);
    return exact.ceil().clamp(
      _ellipseMinSegments,
      sag < _ellipseSagPx ? _finestSegments : _ellipseMaxSegments,
    );
  }

  static const double _ellipseSagPx = 0.5;
  static const int _ellipseMinSegments = 12;
  static const int _ellipseMaxSegments = 512;

  /// An outline a hundredth of a pixel off an ellipse 10,000 across.
  static const int _finestSegments = 2048;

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
  /// Sutherland–Hodgman ([OutlineAtAWall]). A point ON the wall is inside,
  /// and a crossing lands exactly on the wall line rather than a rounding
  /// error off it, so cutting again finds nothing to do. What the cut adds
  /// along the wall is a run ON the wall line, where no pixel centre lies,
  /// so the even-odd fill of the result is the old fill inside the wall — a
  /// lasso that crosses itself included.
  ///
  /// This shape itself when every point is already inside; null when too
  /// little is left to enclose anything.
  CanvasSelectionShape? clippedTo(ui.Rect wall) {
    final sides = _sidesOf(wall);
    if (points.every((point) => sides.every((side) => _keeps(side, point)))) {
      return this;
    }
    final cut = OutlineAtAWall(wall);
    points.forEach(cut.add);
    final back = cut.wayBack();
    return back == null ? null : CanvasSelectionShape([...cut.kept, ...back]);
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

/// AN OUTLINE CUT AT A WALL AS IT GROWS: the closed outline of the points
/// added so far, cut — [kept], and [wayBack] from the last of them.
///
/// Sutherland–Hodgman as a stream. Each side of the wall is one half-plane
/// pass, and a pass reads its outline an edge at a time; so each hands the
/// next what it keeps of an edge as the edge comes ([_through]), and a point
/// added costs what one point costs, however long the outline is. The one
/// edge that is not there for good is the last — back to where the outline
/// began — and it is walked apart.
///
/// ↩️Each pass was a list walked whole ([CanvasSelectionShape.clippedTo]),
/// so a lasso was cut from its first point again at every point it grew by
/// (card an-outline-drawn-by-hand-keeps-up-with-the-cursor, 2026-12-31).
final class OutlineAtAWall {
  OutlineAtAWall(ui.Rect wall)
    : _passes = [for (final side in _sidesOf(wall)) _WallPass(side)];

  final List<_WallPass> _passes;

  /// What the wall keeps of the points added so far, grown in place.
  final List<CanvasPoint> kept = [];

  /// The box round the first [_boxed] of [kept].
  ui.Rect? _box;
  int _boxed = 0;

  void add(CanvasPoint point) {
    _through(_passes, 0, point, kept);
    for (; _boxed < kept.length; _boxed += 1) {
      _box = _boxWith(_box, kept[_boxed]);
    }
  }

  static ui.Rect _boxWith(ui.Rect? box, CanvasPoint point) {
    final at = ui.Offset(point.x, point.y) & ui.Size.zero;
    return box?.expandToInclude(at) ?? at;
  }

  /// What the wall keeps of the way from the last point back to the first —
  /// null where too little is kept in all to enclose anything: two points,
  /// or a run along one side of the wall. [kept] is as it was: the next
  /// point added goes on from the last.
  List<CanvasPoint>? wayBack() {
    final back = _cutBack();
    final box = back.fold(_box, _boxWith);
    return box == null ||
            box.width <= 0 ||
            box.height <= 0 ||
            kept.length + back.length < 3
        ? null
        : back;
  }

  List<CanvasPoint> _cutBack() {
    final passes = [for (final pass in _passes) pass.asItStands()];
    final out = <CanvasPoint>[];
    for (var at = 0; at < passes.length; at += 1) {
      final _WallPass(:side, :first, :last) = passes[at];
      // What a pass handed nothing, no pass after it was handed either.
      if (first == null || last == null) {
        break;
      }
      if (_keeps(side, last) != _keeps(side, first)) {
        _through(passes, at + 1, _crossing(side, last, first), out);
      }
    }
    return out;
  }

  /// [point], the next of the outline pass [at] reads: what the pass keeps
  /// of the edge to it goes on to the pass after, and past the last into
  /// [out].
  static void _through(
    List<_WallPass> passes,
    int at,
    CanvasPoint point,
    List<CanvasPoint> out,
  ) {
    if (at == passes.length) {
      out.add(point);
      return;
    }
    final pass = passes[at];
    final last = pass.last;
    final inside = _keeps(pass.side, point);
    if (last != null && inside != _keeps(pass.side, last)) {
      _through(passes, at + 1, _crossing(pass.side, last, point), out);
    }
    if (inside) {
      _through(passes, at + 1, point, out);
    }
    pass
      ..first ??= point
      ..last = point;
  }
}

/// One side's pass over the outline handed it: where that began, and how
/// far it has come.
final class _WallPass {
  _WallPass(this.side, [this.first, this.last]);

  final _WallSide side;
  CanvasPoint? first;
  CanvasPoint? last;

  _WallPass asItStands() => _WallPass(side, first, last);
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

/// One corner [CanvasSelectionShape.roundedPolygon] rounds: where it
/// stands, the ways along its two sides, and how far along each the arc
/// of a circle of radius 1 that touches both reaches.
///
/// ⚠️Its half angle is told by its sine and the reach by the half-angle
/// formulas — the two ways' dot and cross and a square root, each rounded
/// exactly on every device — not by the device's tangent and arc cosine
/// (`device_maths_stays_where_it_is_ledgered_test`).
final class _Turn {
  _Turn._({
    required this.at,
    required this.back,
    required this.ahead,
    required this.sideAhead,
    required double cosine,
    required double sine,
  }) : halfSine = math.sqrt((1 - cosine) / 2),
       reachPerRadius = sine > 0
           ? (1 + cosine) / sine
           : cosine < 0
           ? 0
           : double.infinity;

  /// The corner [i] of [corners].
  factory _Turn.at(List<CanvasPoint> corners, int i) {
    final at = corners[i];
    final before = corners[(i - 1 + corners.length) % corners.length];
    final after = corners[(i + 1) % corners.length];
    final back = at.wayTo(before);
    final ahead = at.wayTo(after);
    return _Turn._(
      at: at,
      back: back,
      ahead: ahead,
      sideAhead: at.distanceTo(after),
      cosine: (back.x * ahead.x + back.y * ahead.y).clamp(-1.0, 1.0),
      sine: (back.x * ahead.y - back.y * ahead.x).abs(),
    );
  }

  final CanvasPoint at;

  /// The ways from [at] to the corner before it and to the one after it.
  final ({double x, double y}) back;
  final ({double x, double y}) ahead;

  /// The length of the side to the corner after it.
  final double sideAhead;

  /// The sine of half the angle between its two sides.
  final double halfSine;

  /// How far from [at] along each side the arc touches it, per unit of
  /// radius.
  final double reachPerRadius;

  /// The arc of [radius] that cuts this corner, from the side behind to
  /// the side ahead.
  Iterable<CanvasPoint> arc(double radius) {
    final reach = radius * reachPerRadius;
    final toCentre = radius / halfSine;
    final across = CanvasPoint(
      x: 0,
      y: 0,
    ).wayTo(CanvasPoint(x: back.x + ahead.x, y: back.y + ahead.y));
    final centre = (
      x: at.x + across.x * toCentre,
      y: at.y + across.y * toCentre,
    );
    double angleOf(({double x, double y}) way) => math.atan2(
      at.y + way.y * reach - centre.y,
      at.x + way.x * reach - centre.x,
    );
    final from = angleOf(back);
    var sweep = angleOf(ahead) - from;
    if (sweep > math.pi) {
      sweep -= 2 * math.pi;
    } else if (sweep <= -math.pi) {
      sweep += 2 * math.pi;
    }
    final steps = math.max(
      1,
      (CanvasSelectionShape._ellipseSegments(radius) *
              sweep.abs() /
              (2 * math.pi))
          .ceil(),
    );
    return CanvasSelectionShape._onArc(
      (x: centre.x, y: centre.y, radiusX: radius, radiusY: radius),
      from: from,
      perTurn: 2 * math.pi * steps / sweep,
      steps: steps,
    );
  }
}
