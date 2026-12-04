import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/corner_roundness.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/canvas/selection_drag.dart';
import 'package:flutter_test/flutter_test.dart';

/// The regular polygon (🗣️I-190-Q3, 유저 2026-12-04: 「정다각형 타일 +
/// 꼭짓점 수(3 이상)」): its corners in the box it is dragged out as, its
/// corners rounded by the rectangle's law, and the drag that draws it.
void main() {
  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  double apart(CanvasPoint a, CanvasPoint b) =>
      math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

  List<(double, double)> placesOf(Iterable<CanvasPoint> points) => [
    for (final point in points) (point.x, point.y),
  ];

  CanvasSelectionShape polygon(
    Rect box,
    int corners, [
    CornerRoundness roundness = CornerRoundness.sharp,
  ]) => CanvasSelectionShape.regularPolygon(
    box,
    corners: corners,
    roundness: roundness,
  );

  group('its corners', () {
    test('as many as it is told, the first straight up, every one on the '
        'ellipse its box holds', () {
      for (final corners in [3, 5, 8]) {
        final points = polygon(_wide, corners).points;
        expect(points, hasLength(corners));
        expect(points.first.x, closeTo(200, 1e-9));
        expect(points.first.y, closeTo(100, 1e-9));
        for (final point in points) {
          final across = (point.x - 200) / 100;
          final down = (point.y - 160) / 60;
          expect(
            across * across + down * down,
            closeTo(1, 1e-9),
            reason: '$corners corners: $point on the ellipse',
          );
        }
      }
    });

    test('in a square box its sides are all one length, and it goes round '
        'the way the rectangle does', () {
      for (final corners in [3, 6, 11]) {
        final points = polygon(_square, corners).points;
        final first = apart(points.last, points.first);
        for (var i = 0; i + 1 < points.length; i += 1) {
          expect(apart(points[i], points[i + 1]), closeTo(first, 1e-9));
        }
      }
      final second = polygon(_square, 4).points[1];
      expect(second.x, closeTo(300, 1e-9), reason: 'clockwise, as on screen');
      expect(second.y, closeTo(200, 1e-9));
    });

    test('its count is held from 3 to 100', () {
      expect(RegularPolygonCorners.held(1), RegularPolygonCorners.fewest);
      expect(RegularPolygonCorners.fewest, 3);
      expect(RegularPolygonCorners.held(7), 7);
      expect(RegularPolygonCorners.held(1000), RegularPolygonCorners.most);
    });
  });

  group('rounded by the rectangle\'s law', () {
    test('no radius is the polygon itself', () {
      expect(
        placesOf(polygon(_square, 6, _noRatio).points),
        placesOf(polygon(_square, 6).points),
      );
    });

    test('by ratio, 50 is the circle its sides touch: every point that far '
        'from the middle, each once, no chord sagging half a pixel', () {
      const half = CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 50);
      for (final corners in [3, 5, 6]) {
        final points = polygon(_square, corners, half).points;
        final touching = 100 * math.cos(math.pi / corners);
        final middle = p(200, 200);
        for (var i = 0; i < points.length; i += 1) {
          expect(
            apart(points[i], middle),
            closeTo(touching, 1e-6),
            reason: '$corners corners: point $i on the circle',
          );
          final next = points[(i + 1) % points.length];
          expect(
            apart(points[i], next),
            greaterThan(1e-6),
            reason: '$corners corners: no point twice, $i',
          );
          final halfway = p(
            (points[i].x + next.x) / 2,
            (points[i].y + next.y) / 2,
          );
          expect(
            touching - apart(halfway, middle),
            lessThan(0.5),
            reason: '$corners corners: chord $i',
          );
        }
      }
    });

    test('by ratio, 25 is half that radius: the corner is cut, the sides\' '
        'middles stay', () {
      const quarter = CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 25);
      final shape = polygon(_square, 4, quarter);
      final sharp = polygon(_square, 4).points;
      final middle = p(200, 200);
      final corner = apart(sharp.first, middle);
      final touching = 100 * math.cos(math.pi / 4);
      final farthest = shape.points.map((point) => apart(point, middle)).reduce(
        math.max,
      );
      expect(farthest, lessThan(corner - 1), reason: 'every corner is cut');
      expect(farthest, greaterThan(touching + 1), reason: 'not a circle yet');
      expect(shape.containsPoint(p(248, 152)), isTrue, reason: 'by a side');
      expect(shape.containsPoint(p(200, 102)), isFalse, reason: 'a corner');
    });

    test('by length, the radius stops at the roundest the outline can take',
        () {
      const half = CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 50);
      const most = CornerRoundness(length: CornerRoundness.mostLength);
      expect(
        placesOf(polygon(_square, 5, most).points),
        placesOf(polygon(_square, 5, half).points),
      );
    });

    // The law is any outline's, not a regular one's alone: corners of
    // different angles reach along their sides by different lengths, and a
    // side is shared by the two at its ends.
    test('a triangle rounded as far as it goes is the circle in it, '
        'whichever way round it is walked', () {
      // A right triangle, its legs 100: the circle in it is r = 100 /
      // (2 + √2) across, about (r, 100 − r).
      const r = 100 / (2 + math.sqrt2);
      final corners = [p(0, 0), p(0, 100), p(100, 100)];
      const most = CornerRoundness(length: CornerRoundness.mostLength);
      final centre = p(r, 100 - r);
      double angleOf(CanvasPoint point) =>
          math.atan2(point.y - centre.y, point.x - centre.x);
      for (final walked in [corners, corners.reversed.toList()]) {
        final points = CanvasSelectionShape.roundedPolygon(walked, most).points;
        expect(points, hasLength(greaterThan(12)));
        var turned = 0.0;
        for (var i = 0; i < points.length; i += 1) {
          expect(
            points[i].distanceTo(centre),
            closeTo(r, 1e-9),
            reason: '${points[i]}, walked from ${walked.first}',
          );
          var step = angleOf(points[(i + 1) % points.length]) -
              angleOf(points[i]);
          step -= step > math.pi ? 2 * math.pi : 0;
          step += step <= -math.pi ? 2 * math.pi : 0;
          turned += step;
        }
        expect(
          turned.abs(),
          closeTo(2 * math.pi, 1e-9),
          reason: 'once round, walked from ${walked.first} — no corner\'s arc '
              'the long way',
        );
      }
    });
  });

  group('the drag', () {
    MarqueeDrag pressedAt(CanvasPoint at) => MarqueeDrag(
      pointer: 1,
      shapeKind: CanvasShapeKind.regularPolygon,
      before: null,
      at: at,
      guides: CutGuides(),
      zoom: 1,
    );

    test('a regular polygon dragged out is the one its box holds, with its '
        'tile\'s count: its outline and its path', () {
      final drag = pressedAt(p(100, 100))
        ..update(p(300, 220), drawnAs: const ShapeDrawnAs(corners: 6));
      final expected = placesOf(polygon(_wide, 6).points);
      expect(placesOf(drag.shape()!.points), expected);
      expect(placesOf(drag.path()!.points), expected);
      expect(drag.path()!.closed, isTrue);
      expect(
        drag.openTrail,
        isEmpty,
        reason: 'drawn from its two corners, as a box is — the hand\'s path '
            'is no trail of it',
      );
    });

    test('dragged up and left, it stands in the same box', () {
      final drag = pressedAt(p(300, 220))
        ..update(p(100, 100), drawnAs: const ShapeDrawnAs(corners: 7));
      expect(
        placesOf(drag.shape()!.points),
        placesOf(polygon(_wide, 7).points),
      );
    });

    test('rounded as its tile tells', () {
      const twenty = CornerRoundness(length: 20);
      final drag = pressedAt(p(100, 100))
        ..update(
          p(300, 220),
          drawnAs: const ShapeDrawnAs(corners: 6, roundness: twenty),
        );
      expect(
        placesOf(drag.shape()!.points),
        placesOf(polygon(_wide, 6, twenty).points),
      );
    });

    test('it is asked at every move: the last move\'s count draws', () {
      final drag = pressedAt(p(100, 100))
        ..update(p(300, 220), drawnAs: const ShapeDrawnAs(corners: 8))
        ..update(p(300, 220), drawnAs: const ShapeDrawnAs(corners: 3));
      expect(drag.shape()!.points, hasLength(3));
    });
  });
}

/// No radius, told by ratio.
const CornerRoundness _noRatio = CornerRoundness(by: CornerRoundnessBy.ratio);

/// A box wider than it is tall: the ellipse it holds is 200 by 120.
const Rect _wide = Rect.fromLTRB(100, 100, 300, 220);

/// A square box: the circle it holds has a radius of 100, about (200, 200).
const Rect _square = Rect.fromLTRB(100, 100, 300, 300);
