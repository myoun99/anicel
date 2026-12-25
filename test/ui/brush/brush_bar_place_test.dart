import 'package:anicel/src/ui/brush/brush_bar_place.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the brush's bar stands, and which place a hand over the canvas
/// means ([BrushBarPlace], [BrushBarGround]).
void main() {
  const own = Size(30, 200);
  const lying = Size(300, 44);
  const sizes = (stood: own, lying: lying);

  group('a place', () {
    test('goes into the layout file and comes back', () {
      for (final place in [
        BrushBarPlace.home,
        const BrushBarPlace.on(CanvasEdge.bottom, 0.125),
        const BrushBarPlace.strip(),
        const BrushBarPlace.strip(0.4),
      ]) {
        expect(BrushBarPlace.fromJson(place.toJson()), place);
      }
    });

    test('a file that names none is no place', () {
      for (final json in <Object?>[
        null,
        'left',
        {'edge': 'left'},
        {'edge': 'nowhere', 'along': 0.5},
        {'edge': 'left', 'along': 1.5},
        {'edge': 'left', 'along': -0.1},
        {'edge': 'left', 'along': double.nan},
      ]) {
        expect(BrushBarPlace.fromJson(json), isNull, reason: '$json');
      }
    });

    test('snaps within reach, and is held inside its run past it', () {
      double at(double start, {double snap = 0.5}) =>
          BrushBarPlace.alongAt(start, travel: 400, snap: snap);
      expect(at(200 + 24), 0.5);
      expect(at(200 - 24), 0.5);
      expect(at(200 + 25), closeTo(225 / 400, 1e-9));
      expect(at(-50), 0);
      expect(at(900), 1);
      expect(at(376, snap: 1), 1);
      expect(at(375, snap: 1), lessThan(1));
      expect(BrushBarPlace.alongAt(3, travel: 0, snap: 1), 1);
    });
  });

  group('on the floor', () {
    test('each edge: its ends and its middle', () {
      const ground = BrushBarGround(size: Size(1000, 600));
      Rect at(CanvasEdge edge, double along) =>
          ground.rectOf(edge, along, edge.upright ? own : lying);
      expect(at(CanvasEdge.left, 0).topLeft, const Offset(6, 6));
      expect(at(CanvasEdge.left, 1).bottomLeft, const Offset(6, 594));
      expect(at(CanvasEdge.left, 0.5).center.dy, 300);
      expect(at(CanvasEdge.right, 0).topRight, const Offset(994, 6));
      expect(at(CanvasEdge.top, 0).topLeft, const Offset(6, 6));
      expect(at(CanvasEdge.top, 1).topRight, const Offset(994, 6));
      expect(at(CanvasEdge.top, 0.5).center.dx, 500);
      expect(at(CanvasEdge.bottom, 0.5).bottomCenter, const Offset(500, 594));
    });

    test('a region docked there and the collapsed row over it keep the bar '
        'off that edge', () {
      const ground = BrushBarGround(
        size: Size(1000, 600),
        cover: EdgeInsets.only(bottom: 200),
        overlay: EdgeInsets.only(bottom: 20),
      );
      expect(ground.rectOf(CanvasEdge.bottom, 0.5, lying).bottom, 374);
      expect(ground.rectOf(CanvasEdge.left, 1, own).bottom, 374);
      expect(ground.rectOf(CanvasEdge.left, 0.5, own).center.dy, 190);
    });

    test('a rail opening moves a bar on the top edge only where it would lie '
        'over it', () {
      const ground = BrushBarGround(
        size: Size(1000, 600),
        cover: EdgeInsets.only(left: 250, right: 100),
        leftRailBand: (top: 0, bottom: 300),
        rightRailBand: (top: 100, bottom: 600),
      );
      expect(ground.rectOf(CanvasEdge.top, 0.5, lying).center.dx, 500);
      expect(ground.rectOf(CanvasEdge.top, 0, lying).left, 256);
      // The right rail starts under the top edge's bar, and beside the
      // bottom one's.
      expect(ground.rectOf(CanvasEdge.top, 1, lying).right, 994);
      expect(ground.rectOf(CanvasEdge.bottom, 1, lying).right, 894);
      expect(ground.rectOf(CanvasEdge.bottom, 0, lying).left, 6);
    });

    test('an edge shorter than the bar holds all of it, smaller', () {
      const ground = BrushBarGround(size: Size(162, 112));
      final stood = ground.rectOf(CanvasEdge.right, 0.5, own);
      expect(stood.top, 6);
      expect(stood.bottom, 106);
      expect(stood.width, 15);
      expect(stood.right, 156);
      final lies = ground.rectOf(CanvasEdge.top, 0.2, lying);
      expect(lies.left, 6);
      expect(lies.right, 156);
      expect(lies.height, 22);
    });

    test('a hand means the edge nearest it, the bar held where it is held', () {
      const ground = BrushBarGround(
        size: Size(1000, 600),
        cover: EdgeInsets.only(left: 100, bottom: 100),
      );
      BrushBarPlace at(Offset hand) =>
          ground.placeAt(hand, sizes: sizes, held: 12);
      expect(at(const Offset(120, 250)).edge, CanvasEdge.left);
      expect(at(const Offset(20, 250)).edge, CanvasEdge.left);
      expect(at(const Offset(950, 250)).edge, CanvasEdge.right);
      expect(at(const Offset(500, 40)).edge, CanvasEdge.top);
      expect(at(const Offset(500, 580)).edge, CanvasEdge.bottom);
      final along = at(const Offset(950, 60)).along;
      final bar = ground.rectOf(CanvasEdge.right, along, own);
      expect(bar.top + 12, closeTo(60, 1e-6));
      expect(
        at(const Offset(950, 250 - 100 + 12 + 5)),
        const BrushBarPlace.on(CanvasEdge.right),
        reason: 'five pixels off the middle',
      );
    });
  });
}
