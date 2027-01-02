import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/canvas/ants_on_texels.dart';
import 'package:anicel/src/ui/canvas/ants_round.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/canvas/squares_met.dart';

/// 🚨THE ANTS ROUND A SELECTION LIE ON THE EDGES OF ITS PIXELS ([AntsRound]),
/// every contour of it, as a line's ants would lie along each — in the app's
/// canvas and on the engine's texels —, laid once for a view and moved with a
/// pan (card a-brush-inside-a-selection-shows-half-its-pictures).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const wide = 320;
  const high = 240;

  CanvasSelectionShape box(double l, double t, double r, double b) =>
      CanvasSelectionShape.rect(left: l, top: t, right: r, bottom: b);

  /// An ellipse with a hole in it, and a box apart: three contours, one of
  /// them the other way round.
  CanvasSelectionRegion threeContours() => CanvasSelectionRegion([
    CanvasSelectionStep.copies([
      CanvasSelectionShape.ellipse(left: 20, top: 15, right: 95, bottom: 80),
      box(105, 30, 125, 70),
    ], SelectionCombineMode.replace),
    CanvasSelectionStep.copies([
      box(45, 35, 70, 60),
    ], SelectionCombineMode.subtract),
  ]);

  Future<List<int>> pixels(void Function(ui.Canvas canvas) paint) async {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(wide, high);
    final bytes = (await image.toByteData())!;
    image.dispose();
    picture.dispose();
    return bytes.buffer.asUint32List();
  }

  /// A line along each contour of [region], closed.
  List<AntsStrip> linesAlong(CanvasSelectionRegion region) => [
    for (final contour in region.pixelContours.points) AntsStrip(contour),
  ];

  final views = [
    CanvasViewport(zoom: 1.7, panX: 5.3, panY: 8.2),
    CanvasViewport(zoom: 0.63, panX: 40.4, panY: 30.7, flipHorizontal: true),
    CanvasViewport(zoom: 1.9, panX: 60.1, panY: -20.6, rotationDegrees: 23),
  ];

  test('🚨drawn by the app, is a line\'s ants along each contour', () async {
    final region = threeContours();
    expect(region.pixelContours.points, hasLength(3), reason: '⛔premise');
    for (final view in views) {
      final round = await pixels(
        (canvas) => AntsRound(region).paint(canvas, view: view, phase: 2.5),
      );
      final lines = await pixels((canvas) {
        for (final line in linesAlong(region)) {
          line.paint(
            canvas,
            length: line.line.length,
            then: [line.line.first],
            closed: true,
            view: view,
            phase: 2.5,
          );
        }
      });
      final ink = lines.where((pixel) => pixel != 0).length;
      expect(ink, greaterThan(100), reason: '⛔premise');
      var unlike = 0;
      for (var at = 0; at < round.length; at += 1) {
        unlike += round[at] == lines[at] ? 0 : 1;
      }
      // An edge that runs through a pixel's very middle goes either way.
      expect(unlike, lessThan(ink ~/ 20), reason: '$view');
    }
  });

  const size = (900, 700);

  /// The squares of [squares], each by its column and its row.
  Set<(int, int)> metBy(Iterable<SquaresMet> squares) => {
    for (final (left, top, right, bottom) in SquaresMet.boxesOf(squares))
      for (var y = top; y < bottom; y += SquaresMet.side)
        for (var x = left; x < right; x += SquaresMet.side)
          (x ~/ SquaresMet.side, y ~/ SquaresMet.side),
  };

  /// The squares [shape] alone meets through [view], a texel a pixel.
  Set<(int, int)> metRound(CanvasSelectionShape shape, CanvasViewport view) {
    final (turns: _, :squares) = AntsRound(CanvasSelectionRegion.shape(shape))
        .laid(on: (view: view, scale: 1, corner: (0, 0), size: size));
    return metBy(squares);
  }

  test('🚨on the engine\'s texels, is a line\'s ants along each contour, with '
      'nothing drawn from one to the next, on the squares they lie on', () {
    final region = threeContours();
    for (final view in views) {
      final on = (view: view, scale: 2.0, corner: (13, 7), size: size);
      final (:turns, :squares) = AntsRound(region).laid(on: on);
      final along = [
        for (final line in linesAlong(region))
          AntsOnTexels(line.line, width: AntsStrip.aPixel).laid(
            length: line.line.length,
            then: [line.line.first],
            closed: true,
            on: on,
          ),
      ];

      const aTurn = 5;
      var at = 0;
      for (final (which, line) in along.indexed) {
        if (which > 0) {
          final [leftX, leftY, leftX2, leftY2, _] = turns.sublist(at, at + 5);
          final [toX, toY, toX2, toY2, _] = turns.sublist(at + 5, at + 10);
          expect((leftX, leftY), (leftX2, leftY2), reason: 'no width');
          expect((leftX, leftY), (turns[at - 3], turns[at - 2]));
          expect((toX, toY), (toX2, toY2), reason: 'no width');
          expect((toX, toY), (turns[at + 10], turns[at + 11]));
          at += 2 * aTurn;
        }
        for (var turn = 0; turn < line.turns.length; turn += aTurn) {
          // A line begins at its first point joined to nothing, and ends at
          // it joined: this begins as that one ends.
          final its = turn == 0 ? line.turns.length - aTurn : turn;
          // Seen in a mirror, its one side is a line's other.
          final one = view.flipHorizontal ? 2 : 0;
          for (final (here, there) in [
            (0, one),
            (1, one + 1),
            (2, 2 - one),
            (3, 3 - one),
          ]) {
            expect(
              turns[at + here],
              closeTo(line.turns[its + there], 2e-3),
              reason: '$view, contour $which, float $turn',
            );
          }
          expect(turns[at + 4], closeTo(line.turns[turn + 4], 2e-3));
          at += aTurn;
        }
      }
      expect(at, turns.length);

      final met = metBy(squares);
      // Everywhere the strip covers, from each turn to the next, a texel at
      // a time.
      final covered = <(int, int)>{};
      for (final line in along) {
        final its = line.turns;
        for (var turn = aTurn; turn < its.length; turn += aTurn) {
          for (final side in const [0, 2]) {
            final from = ui.Offset(its[turn - aTurn + side],
                its[turn - aTurn + side + 1]);
            final to = ui.Offset(its[turn + side], its[turn + side + 1]);
            final steps = (to - from).distance.ceil();
            for (var step = 0; step <= steps; step += 1) {
              final at = ui.Offset.lerp(from, to, step / math.max(steps, 1))!;
              if (at.dx >= 0 && at.dx < size.$1 && at.dy >= 0 && at.dy < size.$2) {
                covered.add((
                  at.dx ~/ SquaresMet.side,
                  at.dy ~/ SquaresMet.side,
                ));
              }
            }
          }
        }
      }
      expect(covered.length, greaterThan(3), reason: '⛔premise');
      expect(met, containsAll(covered), reason: '$view');
      expect(met.length, lessThan(covered.length * 1.5 + 4));
    }
  });

  test('🚨a long side meets the squares along it, and none of a side past the '
      'target is met', () {
    final far = CanvasSelectionRegion.shape(box(10, 10, 5000, 600));
    final (turns: _, :squares) = AntsRound(far).laid(
      on: (view: CanvasViewport(), scale: 1, corner: (0, 0), size: size),
    );
    var texels = 0;
    for (final (left, top, right, bottom) in SquaresMet.boxesOf(squares)) {
      texels += (right - left) * (bottom - top);
    }
    // The left side and the top and the bottom as far as the target goes,
    // each a square wide.
    expect(texels, greaterThan((900 * 2 + 500) * 60));
    expect(texels, lessThan((900 * 2 + 700) * SquaresMet.side * 1.1));
  });

  test('a small selection meets the square it is on, and one past any side of '
      'the target none', () {
    final view = CanvasViewport();
    expect(metRound(box(70, 200, 80, 210), view), {(1, 3)});
    for (final past in [
      box(-90, 200, -80, 210),
      box(980, 200, 990, 210),
      box(70, -90, 80, -80),
      box(70, 780, 80, 790),
    ]) {
      expect(metRound(past, view), isEmpty, reason: '$past');
    }
  });

  test('🚨it meets the squares along it, not those of the box round it: a '
      'round one\'s short steps, and a box\'s long sides seen aslant', () {
    // 600 across, on squares of 64: some 30 round it, and 100 in its box.
    final ring = metRound(
      CanvasSelectionShape.ellipse(left: 50, top: 50, right: 650, bottom: 650),
      CanvasViewport(),
    );
    expect(ring.length, inInclusiveRange(28, 60));
    // The same of a box, each of its sides across the squares.
    final aslant = metRound(
      box(0, 0, 420, 420),
      CanvasViewport(rotationDegrees: 45, panX: 450, panY: 50),
    );
    expect(aslant.length, inInclusiveRange(28, 60));
  });

  test('🚨is laid once for a view: neither its pan nor the march lays a point, '
      'and another zoom lays each once', () async {
    final region = threeContours();
    final points = region.pixelContours.pointCount;
    final ants = AntsRound(region);
    final view = views.first;
    void paint(CanvasViewport view, double phase) => ants.paint(
      ui.Canvas(ui.PictureRecorder()),
      view: view,
      phase: phase,
    );
    int laidBy(void Function() what) {
      final before = AntsRound.debugLaid;
      what();
      return AntsRound.debugLaid - before;
    }

    expect(laidBy(() => paint(view, 0)), points);
    expect(laidBy(() => paint(view, 3)), 0);
    expect(laidBy(() => paint(view.copyWith(panX: 90), 3)), 0);
    expect(laidBy(() => paint(view.copyWith(zoom: 3), 3)), points);

    void lay(CanvasViewport view) => ants.laid(
      on: (view: view, scale: 2, corner: (0, 0), size: size),
    );
    expect(laidBy(() => lay(view)), points);
    expect(laidBy(() => lay(view)), 0);
    expect(laidBy(() => lay(view.copyWith(panX: 90))), points);

    // Panned, it is what it is laid there.
    final panned = view.copyWith(panX: 31.25, panY: -4.5);
    expect(
      await pixels((canvas) => ants.paint(canvas, view: panned, phase: 1)),
      await pixels(
        (canvas) => AntsRound(region).paint(canvas, view: panned, phase: 1),
      ),
    );
  });

  test('a selection that holds no pixel has no ants', () async {
    final none = CanvasSelectionRegion.shape(box(10.6, 10.6, 11.4, 11.4));
    expect(none.pixelContours.pointCount, 0, reason: '⛔premise');
    final ink = await pixels(
      (canvas) => AntsRound(none).paint(canvas, view: views.first, phase: 0),
    );
    expect(ink.every((pixel) => pixel == 0), isTrue);
    final (:turns, :squares) = AntsRound(none).laid(
      on: (view: views.first, scale: 1, corner: (0, 0), size: size),
    );
    expect(turns, isEmpty);
    expect(SquaresMet.boxesOf(squares), isEmpty);
  });

  test('🚨what the picture has the app draws none of: a standing selection\'s, '
      'and not a box\'s', () async {
    final region = threeContours();
    final told = AntsOnceTold((_) => Future<void>.value());
    addTearDown(told.dispose);
    final standing = AntsStanding(region);
    told.upOf(standing);
    await Future<void>.value();
    Future<int> ink(AntsShape shape, {required bool inThePicture}) async {
      final drawn = await pixels(
        (canvas) => SelectionAntsPainter(
          repaint: const AlwaysStoppedAnimation(0),
          viewport: views.first,
          committed: (shape: shape, told: told),
          screenOffset: ui.Offset.zero,
          openTrails: const [],
          antsAreInThePicture: inThePicture,
        ).paint(canvas, const ui.Size(320, 240)),
      );
      return drawn.where((pixel) => pixel != 0).length;
    }

    expect(await ink(standing, inThePicture: true), 0);
    final all = await ink(standing, inThePicture: false);
    expect(all, greaterThan(100), reason: '⛔premise');
    expect(await ink(AntsThroughTheBox(region), inThePicture: true), all);
  });

  test('🚨a box\'s move and the panel\'s own offset move the ants by as much on '
      'the screen, whatever the view', () async {
    final region = threeContours();
    final by = CanvasPoint(x: 12, y: -5);
    const offset = ui.Offset(9, 4);
    for (final view in views) {
      final told = AntsOnceTold((_) => Future<void>.value());
      addTearDown(told.dispose);
      final standing = AntsStanding(region);
      told.upOf(standing);
      await Future<void>.value();
      Future<List<int>> drawn(AntsShape shape, ui.Offset screenOffset) =>
          pixels(
            (canvas) => SelectionAntsPainter(
              repaint: const AlwaysStoppedAnimation(0),
              viewport: view,
              committed: (shape: shape, told: told),
              screenOffset: screenOffset,
              openTrails: const [],
            ).paint(canvas, const ui.Size(320, 240)),
          );
      final moved = await drawn(
        AntsMovedByTheBox(standing: region, by: by, region: region),
        offset,
      );
      final there = await drawn(
        AntsThroughTheBox(
          region.mapped((p) => CanvasPoint(x: p.x + by.x, y: p.y + by.y)),
        ),
        offset,
      );
      final ink = there.where((pixel) => pixel != 0).length;
      expect(ink, greaterThan(100), reason: '⛔premise');
      var unlike = 0;
      for (var at = 0; at < moved.length; at += 1) {
        unlike += moved[at] == there[at] ? 0 : 1;
      }
      expect(unlike, lessThan(ink ~/ 50), reason: '$view');
      expect(moved, isNot(await drawn(standing, offset)));
    }
  });
}
