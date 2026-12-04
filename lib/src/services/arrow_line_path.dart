import 'dart:math' as math;

import '../models/canvas_point.dart';
import '../models/line_arrowheads.dart';

/// How wide a head is either side of its line, per unit of its length:
/// its sides 30° from the line at its point.
const double _halfWidthPerLength = 0.5773502691896257;

/// The path the shape tool's line is drawn along: [points] — the traced
/// open path, a line's two ends — with a triangle at each end [heads]
/// names, its point where the line ended (🗣️I-190-Q7 「직선에 화살촉(시작 ·
/// 끝 · 양쪽)」).
///
/// ONE path, walked once: up to a head's base, round its outline and back
/// to the base. So the brush lays it as one stroke and goes over no part of
/// it twice — a brush that builds up would lay a part gone over twice
/// darker — and the 「일반」 line covers it as the area it is
/// (`plainLineRegion`): the two types draw the same head by this one code.
/// The line stops at a head's base, so none of it shows inside the head.
///
/// A head is [LineArrowheads.size] long, at most as long as the segment it
/// stands on — half of it where the one segment has a head at each end.
/// A segment that goes nowhere has no way to point, and no head.
List<CanvasPoint> arrowLinePath(
  List<CanvasPoint> points,
  LineArrowheads heads,
) {
  if (points.length < 2 || heads.ends == ArrowEnds.none) {
    return points;
  }
  final last = points.length - 1;
  final halved = last == 1 && heads.atStart && heads.atEnd;
  final atStart = heads.atStart
      ? _head(points.first, points[1], heads.size, halved: halved)
      : null;
  final atEnd = heads.atEnd
      ? _head(points[last], points[last - 1], heads.size, halved: halved)
      : null;
  return [
    ...?atStart,
    if (atStart == null) points.first,
    ...points.sublist(1, last),
    ...?atEnd,
    if (atEnd == null) points[last],
  ];
}

/// The outline of the head whose point is [tip], on the segment from
/// [toward]: its base, one side, the point, the other side and the base
/// again — or null when the segment has no length to point along.
List<CanvasPoint>? _head(
  CanvasPoint tip,
  CanvasPoint toward,
  double size, {
  required bool halved,
}) {
  final dx = tip.x - toward.x;
  final dy = tip.y - toward.y;
  final length = math.sqrt(dx * dx + dy * dy);
  if (!(length > 0)) {
    return null;
  }
  final long = math.min(size, halved ? length / 2 : length);
  final along = (x: dx / length, y: dy / length);
  final base = CanvasPoint(
    x: tip.x - along.x * long,
    y: tip.y - along.y * long,
  );
  final half = long * _halfWidthPerLength;
  return [
    base,
    CanvasPoint(x: base.x - along.y * half, y: base.y + along.x * half),
    tip,
    CanvasPoint(x: base.x + along.y * half, y: base.y - along.x * half),
    base,
  ];
}
