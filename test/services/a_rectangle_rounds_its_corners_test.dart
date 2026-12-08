import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/corner_roundness.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/canvas/selection_drag.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shape tool's rounded rectangle (🗣️I-190-Q1, 유저 2026-12-04:
/// 「클립 스튜디오처럼 — 지정 방식(비율 | 길이) + 값」): the radius as each way
/// tells it, the outline its corners make — walked by the ellipse's law,
/// no chord sagging half a pixel — and the drag that draws it.
void main() {
  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  List<(double, double)> placesOf(Iterable<CanvasPoint> points) => [
    for (final point in points) (point.x, point.y),
  ];

  group('the radius each way tells', () {
    test('by ratio, a per cent of twice the roundest the outline can take '
        '— 50 that roundest itself', () {
      const half = CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 50);
      expect(half.radiusFor(30), 30);
      const tenth = CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 10);
      expect(tenth.radiusFor(30), closeTo(6, 1e-9));
    });

    test('by length, the radius itself, whatever the size', () {
      const twenty = CornerRoundness(length: 20);
      expect(twenty.radiusFor(30), 20);
      expect(twenty.radiusFor(15), 20, reason: 'the outline stops it');
    });

    test('each way keeps its own value, and turning between them reads '
        'neither as the other', () {
      final both = CornerRoundness.sharp
          .withValue(20)
          .copyWith(by: CornerRoundnessBy.ratio)
          .withValue(30);
      expect(both.ratio, 30);
      expect(both.length, 20);
      expect(both.value, 30);
      expect(both.copyWith(by: CornerRoundnessBy.length).value, 20);
    });

    test('a value past its way\'s reach stops at it', () {
      final most = CornerRoundness.sharp.copyWith(ratio: 80, length: 9000);
      expect(most.ratio, CornerRoundness.mostRatio);
      expect(most.length, CornerRoundness.mostLength);
      final least = CornerRoundness.sharp.copyWith(ratio: -1, length: -1);
      expect(least.ratio, 0);
      expect(least.length, 0);
    });

    test('is written and read back whole, and a part it cannot read keeps '
        'its default', () {
      const set = CornerRoundness(
        by: CornerRoundnessBy.ratio,
        ratio: 25,
        length: 14,
      );
      expect(CornerRoundness.fromJson(set.toJson()), set);
      expect(set, isNot(CornerRoundness.sharp));
      expect(set.hashCode, isNot(CornerRoundness.sharp.hashCode));
      expect(
        CornerRoundness.fromJson({'by': 'oval', 'ratio': 'x', 'length': 7}),
        const CornerRoundness(length: 7),
      );
      expect(CornerRoundness.fromJson(null), CornerRoundness.sharp);
    });
  });

  group('the outline', () {
    test('no radius is the rectangle itself', () {
      expect(
        placesOf(rounded(0).points),
        placesOf(
          CanvasSelectionShape.rect(
            left: 100,
            top: 100,
            right: 300,
            bottom: 160,
          ).points,
        ),
      );
    });

    test('its corners are cut by quarter circles: the box\'s corner is out, '
        'every side\'s middle and the inside are in', () {
      final shape = rounded(20);
      expect(shape.containsPoint(p(101, 101)), isFalse);
      expect(shape.containsPoint(p(299, 159)), isFalse);
      expect(shape.containsPoint(p(200, 101)), isTrue);
      expect(shape.containsPoint(p(101, 130)), isTrue);
      expect(shape.containsPoint(p(200, 130)), isTrue);
      for (final point in shape.points) {
        expect(point.x, inInclusiveRange(100 - 1e-9, 300 + 1e-9));
        expect(point.y, inInclusiveRange(100 - 1e-9, 160 + 1e-9));
      }
    });

    test('each corner is walked by the ellipse\'s law: every point on its '
        'circle, and no chord sagging half a pixel', () {
      const r = 20.0;
      final centres = [p(280, 120), p(280, 140), p(120, 140), p(120, 120)];
      final points = rounded(r).points;
      final onArcs = <List<CanvasPoint>>[[], [], [], []];
      for (final point in points) {
        final corner = centres.indexWhere(
          (c) =>
              ((point.x - c.x).abs() < r + 1e-9) &&
              ((point.y - c.y).abs() < r + 1e-9) &&
              (point.x - 200).sign == (c.x - 200).sign &&
              (point.y - 130).sign == (c.y - 130).sign,
        );
        expect(corner, isNot(-1), reason: '$point lies by no corner');
        final c = centres[corner];
        expect(
          math.sqrt(math.pow(point.x - c.x, 2) + math.pow(point.y - c.y, 2)),
          closeTo(r, 1e-9),
          reason: '$point is on its corner\'s circle',
        );
        onArcs[corner].add(point);
      }
      for (var corner = 0; corner < 4; corner += 1) {
        final arc = onArcs[corner];
        expect(arc.length, greaterThanOrEqualTo(4), reason: 'a quarter walked');
        final c = centres[corner];
        for (var i = 0; i + 1 < arc.length; i += 1) {
          final midX = (arc[i].x + arc[i + 1].x) / 2;
          final midY = (arc[i].y + arc[i + 1].y) / 2;
          final sag =
              r - math.sqrt(math.pow(midX - c.x, 2) + math.pow(midY - c.y, 2));
          expect(sag, lessThan(0.5), reason: 'corner $corner, chord $i');
        }
      }
    });

    test('by ratio, 50 is half the shorter side — a half circle there — '
        'whichever way the box was dragged', () {
      const half = CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 50);
      final places = placesOf(
        CanvasSelectionShape.roundedRect(_box, roundness: half).points,
      );
      expectNear(places, placesOf(rounded(30).points));
      final backwards = placesOf(
        CanvasSelectionShape.roundedRect(
          Rect.fromLTRB(_box.right, _box.bottom, _box.left, _box.top),
          roundness: half,
        ).points,
      );
      int byPlace((double, double) a, (double, double) b) =>
          a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2);
      List<(double, double)> sorted(List<(double, double)> all) => [
        for (final (x, y) in all)
          ((x * 1e6).roundToDouble() / 1e6, (y * 1e6).roundToDouble() / 1e6),
      ]..sort(byPlace);
      expect(sorted(backwards), sorted(places));
    });

    test('a radius past half the shorter side stops there, where two '
        'corners meet in one point', () {
      final most = rounded(1000);
      expect(placesOf(most.points), placesOf(rounded(30).points));
      final points = most.points;
      for (var i = 0; i < points.length; i += 1) {
        final next = points[(i + 1) % points.length];
        expect(
          (points[i].x - next.x).abs() + (points[i].y - next.y).abs(),
          greaterThan(1e-6),
          reason: 'no point twice, $i',
        );
      }
      expect(most.containsPoint(p(200, 101)), isTrue, reason: 'a long side');
      expect(most.containsPoint(p(103, 103)), isFalse);
    });

    test('the ellipse is walked by the same arc, each point once — none '
        'twice where the walk comes round to its start', () {
      final points = CanvasSelectionShape.ellipse(
        left: 100,
        top: 100,
        right: 300,
        bottom: 160,
      ).points;
      for (var i = 0; i < points.length; i += 1) {
        final next = points[(i + 1) % points.length];
        expect(
          (points[i].x - next.x).abs() + (points[i].y - next.y).abs(),
          greaterThan(1e-6),
          reason: 'no point twice, $i',
        );
      }
    });
  });

  group('the drag', () {
    MarqueeDrag pressedAt(CanvasShapeKind kind) => MarqueeDrag(
      pointer: 1,
      shapeKind: kind,
      before: null,
      at: p(100, 100),
      guides: CutGuides(),
      zoom: 1,
    );

    const twenty = ShapeDrawnAs(roundness: CornerRoundness(length: 20));

    test('a rectangle drawn round is the rounded outline of its box: its '
        'outline and its path', () {
      final drag = pressedAt(CanvasShapeKind.rect)
        ..update(p(300, 160), drawnAs: twenty);
      final expected = placesOf(rounded(20).points);
      expect(placesOf(drag.shape()!.points), expected);
      expect(placesOf(drag.path()!.points), expected);
      expect(drag.path()!.closed, isTrue);
    });

    test('told by ratio, the radius follows the box', () {
      final drag = pressedAt(CanvasShapeKind.rect)
        ..update(
          p(300, 160),
          drawnAs: const ShapeDrawnAs(
            roundness: CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 25),
          ),
        );
      expectNear(
        placesOf(drag.shape()!.points),
        placesOf(rounded(15).points),
      );
    });

    test('it is asked at every move: the last move\'s rule draws', () {
      final drag = pressedAt(CanvasShapeKind.rect)
        ..update(p(300, 160), drawnAs: twenty)
        ..update(p(300, 160));
      expect(drag.shape()!.points, hasLength(4), reason: 'sharp again');
    });

    test('an ellipse has no corners to round', () {
      final round = pressedAt(CanvasShapeKind.ellipse)
        ..update(p(300, 160), drawnAs: twenty);
      final plain = pressedAt(CanvasShapeKind.ellipse)..update(p(300, 160));
      expect(placesOf(round.shape()!.points), placesOf(plain.shape()!.points));
    });
  });
}

/// The box every outline here stands in.
const Rect _box = Rect.fromLTRB(100, 100, 300, 160);

/// [_box], its corners rounded by [radius].
CanvasSelectionShape rounded(double radius) =>
    CanvasSelectionShape.roundedRect(
      _box,
      roundness: CornerRoundness(length: radius),
    );

/// [actual] and [expected] point by point, a billionth of a pixel apart at
/// most — a radius told by ratio is a product, and may miss the one told
/// in pixels by its last bit.
void expectNear(
  List<(double, double)> actual,
  List<(double, double)> expected,
) {
  expect(actual, hasLength(expected.length));
  for (var i = 0; i < actual.length; i += 1) {
    expect(actual[i].$1, closeTo(expected[i].$1, 1e-9), reason: 'x of $i');
    expect(actual[i].$2, closeTo(expected[i].$2, 1e-9), reason: 'y of $i');
  }
}
