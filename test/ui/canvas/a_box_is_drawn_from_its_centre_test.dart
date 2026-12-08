import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/ui/canvas/selection_drag.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shape tool's 「중심에서」 on the drag itself (🗣️I-190-Q2, 유저
/// 2026-12-04: 「설정 스위치 + Alt(누르는 동안 반대로)」): a box drawn from
/// its centre has the press in its middle, the hand at one corner and the
/// hand's mirror at the other — what the ants show, what is drawn, and what
/// a kept ratio keeps.
void main() {
  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  MarqueeDrag pressedAt100(CanvasShapeKind kind) => MarqueeDrag(
    pointer: 1,
    shapeKind: kind,
    before: null,
    at: p(100, 100),
    guides: CutGuides(),
    zoom: 1,
  );

  List<(double, double)> placesOf(Iterable<CanvasPoint> points) => [
    for (final point in points) (point.x, point.y),
  ];

  ({double left, double top, double right, double bottom}) boundsOf(
    Iterable<CanvasPoint> points,
  ) {
    final xs = [for (final point in points) point.x];
    final ys = [for (final point in points) point.y];
    xs.sort();
    ys.sort();
    return (left: xs.first, top: ys.first, right: xs.last, bottom: ys.last);
  }

  const aboutThePress = [
    (0.0, 50.0),
    (200.0, 50.0),
    (200.0, 150.0),
    (0.0, 150.0),
  ];
  const fromTheCorner = [
    (100.0, 100.0),
    (200.0, 100.0),
    (200.0, 150.0),
    (100.0, 150.0),
  ];

  test('a box drawn from its centre is the box about the press: its outline '
      'and its path', () {
    final drag = pressedAt100(CanvasShapeKind.rect)
      ..update(p(200, 150), drawnAs: const ShapeDrawnAs(fromCenter: true));

    expect(placesOf(drag.shape()!.points), aboutThePress);
    expect(placesOf(drag.path()!.points), aboutThePress);
    expect(drag.path()!.closed, isTrue);
  });

  test('an ellipse drawn from its centre is inscribed in the box about the '
      'press', () {
    final drag = pressedAt100(CanvasShapeKind.ellipse)
      ..update(p(200, 150), drawnAs: const ShapeDrawnAs(fromCenter: true));

    final box = boundsOf(drag.shape()!.points);
    expect(box.left, closeTo(0, 1e-6));
    expect(box.right, closeTo(200, 1e-6));
    expect(box.top, closeTo(50, 1e-6));
    expect(box.bottom, closeTo(150, 1e-6));
  });

  test('with its ratio kept too, it is the square about the press', () {
    final drag = pressedAt100(CanvasShapeKind.rect)
      ..update(
        p(200, 150),
        drawnAs: const ShapeDrawnAs(keepsRatio: true, fromCenter: true),
      );

    expect(placesOf(drag.shape()!.points), [
      (0.0, 0.0),
      (200.0, 0.0),
      (200.0, 200.0),
      (0.0, 200.0),
    ]);
  });

  test('it is asked at every move: the centre comes and goes under the '
      'hand', () {
    final drag = pressedAt100(CanvasShapeKind.rect)
      ..update(p(200, 150), drawnAs: const ShapeDrawnAs(fromCenter: true))
      ..update(p(200, 150));
    expect(placesOf(drag.shape()!.points), fromTheCorner);

    drag.update(p(200, 150), drawnAs: const ShapeDrawnAs(fromCenter: true));
    expect(placesOf(drag.shape()!.points), aboutThePress);
  });

  test('a line and a lasso have no box, and so no centre to start from', () {
    final line = pressedAt100(CanvasShapeKind.line)
      ..update(p(220, 130), drawnAs: const ShapeDrawnAs(fromCenter: true));
    expect(placesOf(line.path()!.points), [(100.0, 100.0), (220.0, 130.0)]);
    expect(placesOf(line.openTrail), [(100.0, 100.0), (220.0, 130.0)]);

    final lasso = pressedAt100(CanvasShapeKind.lasso)
      ..update(p(130, 100), drawnAs: const ShapeDrawnAs(fromCenter: true))
      ..update(p(130, 140), drawnAs: const ShapeDrawnAs(fromCenter: true));
    expect(placesOf(lasso.openTrail), [
      (100.0, 100.0),
      (130.0, 100.0),
      (130.0, 140.0),
    ]);
  });

  test('a box is too small to have meant one by its own sides, from its '
      'centre as from its corner', () {
    final click = pressedAt100(CanvasShapeKind.rect)
      ..update(p(100.5, 100.5), drawnAs: const ShapeDrawnAs(fromCenter: true));
    expect(click.shape(), isNull, reason: 'a box 1px across');

    final small = pressedAt100(CanvasShapeKind.rect)
      ..update(p(101.5, 101.5), drawnAs: const ShapeDrawnAs(fromCenter: true));
    expect(small.shape(), isNotNull, reason: 'a box 3px across');

    final wide = pressedAt100(CanvasShapeKind.rect)
      ..update(p(101.5, 100), drawnAs: const ShapeDrawnAs(fromCenter: true));
    expect(
      wide.shape(),
      isNotNull,
      reason: 'a box 3px wide — measured by its sides, not by the hand',
    );
    final tall = pressedAt100(CanvasShapeKind.rect)
      ..update(p(100, 101.5), drawnAs: const ShapeDrawnAs(fromCenter: true));
    expect(tall.shape(), isNotNull, reason: 'a box 3px tall');
  });
}
