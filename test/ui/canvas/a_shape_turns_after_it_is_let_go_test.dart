import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/guide_geometry.dart';
import 'package:anicel/src/ui/canvas/selection_drag.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「확정 후 각도 조정」 on the shape itself (🗣️I-190-Q5, 유저 2026-12-04:
/// 「뗀 뒤 회전 한 번(클립 스튜디오식) — 스위치로 켬」): a shape let go turns
/// about the middle of its box by as much as the hand has gone round that
/// middle since it let go.
void main() {
  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  // The box (100,100)–(200,150), let go at its corner (200,150): its middle
  // is (150,125), and the hand went there from it along (50,25).
  final box = (
    points: [p(100, 100), p(200, 100), p(200, 150), p(100, 150)],
    closed: true,
  );
  TurningShape letGo({List<GuideTransform> carries = const []}) =>
      TurningShape(box, hand: p(200, 150), carries: carries);

  // A quarter turn on from (50,25) is (-25,50).
  final aQuarterOn = p(125, 175);

  Matcher isAt(List<(double, double)> places) => predicate<DrawnShapePath>(
    (path) =>
        path.points.length == places.length &&
        [
          for (var i = 0; i < places.length; i += 1)
            (path.points[i].x - places[i].$1).abs() < 1e-9 &&
                (path.points[i].y - places[i].$2).abs() < 1e-9,
        ].every((near) => near),
    'stands at $places',
  );

  const asDrawn = [
    (100.0, 100.0),
    (200.0, 100.0),
    (200.0, 150.0),
    (100.0, 150.0),
  ];
  // The box a quarter turned about (150,125): fifty wide and a hundred tall.
  const aQuarterTurned = [
    (175.0, 75.0),
    (175.0, 175.0),
    (125.0, 175.0),
    (125.0, 75.0),
  ];

  test('let go, it stands as it was drawn, about the middle of its box', () {
    final shape = letGo();
    expect(shape.middle, p(150, 125));
    expect(shape.path(), isAt(asDrawn));
    expect(shape.path().closed, isTrue);
  });

  test('the hand gone a quarter round the middle turns it a quarter', () {
    expect(letGo().turnedTo(aQuarterOn).path(), isAt(aQuarterTurned));
  });

  test('🚨it is how far round the hand has gone, not how far off it is: the '
      'hand further out the way it let go turns it none', () {
    expect(letGo().turnedTo(p(250, 175)).path(), isAt(asDrawn));
    expect(letGo().turnedTo(p(200, 175)).path(), isNot(isAt(asDrawn)));
  });

  test('every turn is told from where the hand let go — not added to the '
      'turn before it', () {
    final twice = letGo().turnedTo(aQuarterOn).turnedTo(aQuarterOn);
    expect(twice.path(), isAt(aQuarterTurned));
    expect(twice.turnedTo(p(200, 150)).path(), isAt(asDrawn));
  });

  test('the hand on the middle has no way round it, and the shape stays as '
      'it stood', () {
    final turned = letGo().turnedTo(aQuarterOn);
    expect(turned.turnedTo(p(150, 125)).path(), isAt(aQuarterTurned));
  });

  test('let go on the middle, it has no way it went from, and wherever the '
      'hand goes it stays as it was drawn', () {
    final onTheMiddle = TurningShape(box, hand: p(150, 125), carries: const []);
    expect(onTheMiddle.turnedTo(aQuarterOn).path(), isAt(asDrawn));
  });

  test('its copies are the guide\'s copies of it turned, the original first',
      () {
    // A mirror about x = 400.
    const mirror = GuideTransform(-1, 0, 0, 1, 800, 0);
    final copies = letGo(
      carries: const [GuideTransform.identity(), mirror],
    ).turnedTo(aQuarterOn).copies();
    expect(copies, hasLength(2));
    expect(copies.first, isAt(aQuarterTurned));
    expect(
      copies.last,
      isAt([for (final (x, y) in aQuarterTurned) (800 - x, y)]),
    );
    expect(letGo().copies().single, isAt(asDrawn), reason: 'no guide');
  });
}
