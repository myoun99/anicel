import 'dart:math' as math;

import '../core/alike_maths.dart';
import '../models/canvas_point.dart';
import '../models/canvas_shape_kind.dart';
import '../models/shape_tool_options.dart';

/// Where a shape dragged from [from] ends while its RATIO is kept, the hand
/// being at [to] — the shape tool's 「비율 고정」 (유저 답 I-69-Q5,
/// 2026-10-08: 정사각형 · 정원 · 45° 직선):
///
/// - a rectangle, an ellipse or a regular polygon ends at the corner of the
///   SQUARE whose side is the longer of the two the hand has gone: it comes
///   up to the hand along that side and runs past it along the other, so
///   the shape never stops short of where the hand is;
/// - a line ends on the nearest way whose angle from the level is a
///   multiple of [lineStep] degrees, at the point of that way nearest the
///   hand — 45, the eight ways, where nothing sets another.
///
/// A shape that IS the hand's path — the lasso, the polygon — has no ratio
/// to keep, and ends where the hand is.
///
/// 🗣️H118 (유저 2026-11-30): the step is the tool's to set — Q1 「숫자 칸:
/// 1°~90° 를 직접 적는다」, the answer whose words were 「가로(0°)에서 그
/// 각도의 배수마다 … 40° 를 적으면 0 · 40 · 80 · 120 … 세로(90°)로는 스냅하지
/// 않는다」: a step that does not divide a half turn leaves some level or
/// upright way out, as it was answered.
CanvasPoint ratioKeptEnd({
  required CanvasPoint from,
  required CanvasPoint to,
  required CanvasShapeKind shape,
  int lineStep = ShapeToolOptions.defaultSnapAngle,
}) {
  final dx = to.x - from.x;
  final dy = to.y - from.y;
  switch (shape) {
    case CanvasShapeKind.rect:
    case CanvasShapeKind.ellipse:
    case CanvasShapeKind.regularPolygon:
      final side = math.max(dx.abs(), dy.abs());
      return CanvasPoint(
        x: from.x + (dx < 0 ? -side : side),
        y: from.y + (dy < 0 ? -side : side),
      );
    case CanvasShapeKind.line:
      final degrees = math.atan2(dy, dx) * 180 / math.pi;
      final way = _wayAt(lineStep * (degrees / lineStep).round());
      final along = dx * way.x + dy * way.y;
      return CanvasPoint(x: from.x + along * way.x, y: from.y + along * way.y);
    case CanvasShapeKind.lasso:
    case CanvasShapeKind.polygon:
      return to;
  }
}

/// The way [degrees] round from +x through +y: one of the eight as an
/// exact step, not as the sine and cosine of its angle — a level line has
/// no rise at all, and a diagonal's run and rise are one number —, any
/// other as its cosine and sine.
({double x, double y}) _wayAt(int degrees) {
  final round = degrees % 360;
  if (round % 45 == 0) {
    return _eightWays[round ~/ 45];
  }
  final radians = round * math.pi / 180;
  return (x: alikeCos(radians), y: alikeSin(radians));
}

/// The eight ways 45° apart, from +x round through +y.
const List<({double x, double y})> _eightWays = [
  (x: 1, y: 0),
  (x: math.sqrt1_2, y: math.sqrt1_2),
  (x: 0, y: 1),
  (x: -math.sqrt1_2, y: math.sqrt1_2),
  (x: -1, y: 0),
  (x: -math.sqrt1_2, y: -math.sqrt1_2),
  (x: 0, y: -1),
  (x: math.sqrt1_2, y: -math.sqrt1_2),
];
