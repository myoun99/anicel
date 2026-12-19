// A MASK DRAWN ON THE CANVAS IS KEPT IN ITS ROW'S OWN SPACE
// (fx-masks-and-mattes) — so its edge lies where the hand drew it, whatever
// the row and the folders above it do to its picture, and goes on with the
// row when that moves.
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/guide_geometry.dart';
import 'package:anicel/src/services/line_left_standing.dart';
import 'package:anicel/src/services/mask_cut.dart';
import 'package:anicel/src/services/mask_drawing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/an_effect_sampled.dart';

CanvasPoint at(double x, double y) => CanvasPoint(x: x, y: y);

void expectAt(CanvasPoint actual, CanvasPoint expected, {String? reason}) {
  expect(actual.x, closeTo(expected.x, 1e-6), reason: reason);
  expect(actual.y, closeTo(expected.y, 1e-6), reason: reason);
}

void main() {
  const box = Rect.fromLTRB(100, 60, 300, 140);
  final corners = [at(100, 60), at(300, 60), at(300, 140), at(100, 140)];

  /// Turned, scaled and moved — and, the last, stretched one way first, as
  /// a folder may.
  final rows = <String, GuideTransform?>{
    'the canvas itself': null,
    'a row moved': const GuideTransform(1, 0, 0, 1, 40, -25),
    'a row turned a quarter and doubled': const GuideTransform(
      0,
      2,
      -2,
      0,
      500,
      30,
    ),
    'a row flipped across': const GuideTransform(-1.5, 0, 0, 1.5, 640, 10),
  };

  test('what a mask cuts is read off its lanes, its box on the paper '
      'wherever that lies', () {
    final cut = masksOf(
      [
        fx(
          EffectKind.mask,
          {
            maskModeId: 2,
            maskInvertedId: 1,
            maskWidthId: 120,
            maskHeightId: 70,
            maskRotationId: 15,
            maskFeatherId: 24,
            maskOpacityId: 40,
            maskExpansionId: -6.5,
          },
          points: {maskCenterId: at(30, 20)},
          drawn: (shape: MaskShape.ellipse, path: MaskPath.none, laid: null),
        ),
        fx(EffectKind.mask, const {}),
      ],
      paper: const Rect.fromLTWH(-50, 10, 640, 360),
    ).single;
    expect(cut.mode, MaskMode.intersect);
    expect(cut.inverted, isTrue);
    expect([cut.feather, cut.opacity, cut.expansion], [24, 0.4, -6.5]);
    expect(cut.featherReach, closeTo(28.704398340249, 1e-9));
    expectAt(cut.outline.center, at(-20, 30));
    expect(
      [cut.outline.width, cut.outline.height, cut.outline.rotation],
      [120, 70, 15],
    );
    expect(cut.outline.drawn.shape, MaskShape.ellipse);
  });

  test('an ellipse is as many corners as keep its sides on the curve, '
      'whatever its size', () {
    for (final (width, height) in [(40.0, 900.0), (3000.0, 3000.0)]) {
      final ring = maskRing((
        center: at(0, 0),
        width: width,
        height: height,
        rotation: 0,
        drawn: (shape: MaskShape.ellipse, path: MaskPath.none, laid: null),
      ));
      for (final (index, from) in ring.indexed) {
        final middle = CanvasPoint.lerp(
          from,
          ring[(index + 1) % ring.length],
          0.5,
        );
        final (x, y) = (middle.x * 2 / width, middle.y * 2 / height);
        final out = math.sqrt(x * x + y * y);
        // From the middle out to the curve, along the ray through it: no
        // nearer than the side stands off.
        expect(
          math.sqrt(middle.x * middle.x + middle.y * middle.y) * (1 / out - 1),
          inInclusiveRange(0, 0.05),
          reason: '$width × $height, side $index',
        );
      }
    }
  });

  for (final MapEntry(key: name, value: shownBy) in rows.entries) {
    test('a rectangle on $name', () {
      final mask = maskDrawnOnCanvas(
        shape: MaskShape.rect,
        outline: corners,
        box: box,
        shownBy: shownBy,
      )!;
      expect(mask.drawn.path, MaskPath.none, reason: 'its box says it all');
      final shown = maskOnCanvas(mask, shownBy: shownBy);
      final ring = maskRing(maskOutlineLaid(mask, shownBy));
      for (final corner in corners) {
        expect(
          ring.map((on) => on.distanceTo(corner)).reduce(math.min),
          lessThan(1e-6),
          reason: 'it cuts by $corner',
        );
        expect(
          shown.box.map((on) => on.distanceTo(corner)).reduce(math.min),
          lessThan(1e-6),
          reason: 'and is held by it',
        );
      }
      expect(shown.outline, isEmpty, reason: 'its box is its line');
      expect(shown.corners, isEmpty);
    });

    test('a polygon on $name — each corner where it was put', () {
      final drawn = [at(100, 60), at(300, 90), at(180, 140)];
      final mask = maskDrawnOnCanvas(
        shape: MaskShape.polygon,
        outline: drawn,
        box: box,
        shownBy: shownBy,
      )!;
      final shown = maskOnCanvas(mask, shownBy: shownBy);
      for (final (index, corner) in drawn.indexed) {
        expectAt(shown.corners[index], corner);
        expectAt(shown.outline[index], corner);
        expectAt(
          shown.pathPointAt!(corner),
          mask.drawn.path.points[index],
          reason: 'and read back',
        );
      }
    });
  }

  test('its size is the box in the row\'s own pixels, turned as the row is '
      'turned back', () {
    final mask = maskDrawnOnCanvas(
      shape: MaskShape.ellipse,
      outline: const [],
      box: box,
      shownBy: rows['a row turned a quarter and doubled'],
    )!;
    expect(mask.width, closeTo(100, 1e-9), reason: '200 wide, halved');
    expect(mask.height, closeTo(40, 1e-9));
    expect(mask.rotation, closeTo(-90, 1e-9));
  });

  test('a row shown as nothing takes no mask, and a box of no area is none', () {
    expect(
      maskDrawnOnCanvas(
        shape: MaskShape.rect,
        outline: corners,
        box: box,
        shownBy: const GuideTransform(0, 0, 0, 1, 10, 10),
      ),
      isNull,
    );
    expect(
      maskDrawnOnCanvas(
        shape: MaskShape.rect,
        outline: corners,
        box: const Rect.fromLTRB(100, 60, 300, 60),
        shownBy: null,
      ),
      isNull,
    );
  });

  test('a hand\'s own line keeps the corners that say it — no more than half '
      'a pixel off it, and few enough to take hold of', () {
    final traced = [
      for (var step = 0; step < 720; step += 1)
        at(
          400 + 150 * math.cos(step * math.pi / 360),
          300 + 150 * math.sin(step * math.pi / 360),
        ),
    ];
    final mask = maskDrawnOnCanvas(
      shape: MaskShape.lasso,
      outline: traced,
      box: const Rect.fromLTRB(250, 150, 550, 450),
      shownBy: null,
    )!;
    final kept = maskOnCanvas(mask, shownBy: null).corners;
    expect(kept.length, inInclusiveRange(20, 80), reason: 'of 720 traced');
    for (final point in traced) {
      var off = double.infinity;
      for (var i = 0; i < kept.length; i += 1) {
        off = math.min(
          off,
          point.distanceToSegment(kept[i], kept[(i + 1) % kept.length]),
        );
      }
      expect(off, lessThanOrEqualTo(0.5 + 1e-9));
    }
  });

  test('a shape set out by its corners keeps every one, however straight', () {
    final drawn = [at(100, 60), at(200, 60), at(300, 60), at(200, 140)];
    final mask = maskDrawnOnCanvas(
      shape: MaskShape.polygon,
      outline: drawn,
      box: box,
      shownBy: null,
    )!;
    expect(mask.drawn.path.points, hasLength(4));
    expect(
      pointsLeftStanding(drawn, within: 0.5),
      [0, 2, 3],
      reason: '⛔premise: the pass would have taken the one on the line',
    );
  });

  test('a corner carried out of it is framed with the rest', () {
    final mask = maskDrawnOnCanvas(
      shape: MaskShape.polygon,
      outline: corners,
      box: box,
      shownBy: null,
    )!;
    final out = (
      drawn: (
        shape: MaskShape.polygon,
        path: mask.drawn.path.withPoint(
          2,
          maskOnCanvas(mask, shownBy: null).pathPointAt!(at(400, 200)),
        ),
        laid: null,
      ),
      center: mask.center,
      width: mask.width,
      height: mask.height,
      rotation: mask.rotation,
    );
    final shown = maskOnCanvas(out, shownBy: null);
    expectAt(shown.corners[2], at(400, 200));
    expectAt(shown.box[0], at(100, 60));
    expectAt(shown.box[2], at(400, 200));
  });

  test('an ellipse is held by its box and shows its own line', () {
    final mask = maskDrawnOnCanvas(
      shape: MaskShape.ellipse,
      outline: const [],
      box: box,
      shownBy: null,
    )!;
    final shown = maskOnCanvas(mask, shownBy: null);
    expectAt(shown.box[0], at(100, 60));
    expect(shown.corners, isEmpty);
    final line = CanvasSelectionShape(shown.outline);
    expect(line.containsPoint(at(200, 100)), isTrue);
    expect(line.containsPoint(at(105, 64)), isFalse, reason: 'its corner');
    expect(Offset(shown.outline.first.x, shown.outline.first.y).isFinite, isTrue);
  });
}
