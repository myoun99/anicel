import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/canvas/ants_on_texels.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/squares_met.dart';

/// Card an-outline-drawn-by-hand-keeps-up-with-the-cursor (유저 2026-12-31):
/// a line under the hand as it lies on the engine's texels — the squares a
/// show draws again for it, and its strip laid by its end as it grows.
void main() {
  const size = (700, 500);

  /// Whether two of [boxes] lie one over another.
  bool overlap(List<(int, int, int, int)> boxes) {
    for (final (i, a) in boxes.indexed) {
      for (final b in boxes.skip(i + 1)) {
        if (a.$1 < b.$3 && b.$1 < a.$3 && a.$2 < b.$4 && b.$2 < a.$4) {
          return true;
        }
      }
    }
    return false;
  }

  bool holds(List<(int, int, int, int)> boxes, int x, int y) => boxes.any(
    (box) => box.$1 <= x && x < box.$3 && box.$2 <= y && y < box.$4,
  );

  /// The texels of the target within [reach] of the way [from] a place [to]
  /// another, walked a third of a texel at a time.
  Iterable<(int, int)> texelsBy(Offset from, Offset to, double reach) sync* {
    final way = to - from;
    final steps = math.max(1, (way.distance * 3).ceil());
    for (var i = 0; i <= steps; i += 1) {
      final at = from + way * (i / steps);
      for (final dx in [-reach, 0.0, reach]) {
        for (final dy in [-reach, 0.0, reach]) {
          final (x, y) = ((at.dx + dx).floor(), (at.dy + dy).floor());
          if (x >= 0 && x < size.$1 && y >= 0 && y < size.$2) {
            yield (x, y);
          }
        }
      }
    }
  }

  group('the squares a line lies on', () {
    test('🚨hold every texel of it, however it goes and wherever past the '
        'target, in boxes none of which lies over another', () {
      final random = math.Random(7);
      Offset anywhere() => Offset(
        random.nextDouble() * 1500 - 400,
        random.nextDouble() * 1300 - 400,
      );
      var missed = 0;
      var met = 0;
      for (var line = 0; line < 400; line += 1) {
        final (from, to) = (anywhere(), anywhere());
        final squares = SquaresMet(size)..meet(from, to, 5);
        final boxes = SquaresMet.boxesOf([squares]);
        expect(overlap(boxes), isFalse, reason: 'line $line');
        for (final (left, top, right, bottom) in boxes) {
          expect(left >= 0 && top >= 0, isTrue);
          expect(right <= size.$1 && bottom <= size.$2, isTrue);
          expect(left < right && top < bottom, isTrue);
        }
        for (final (x, y) in texelsBy(from, to, 5)) {
          met += 1;
          missed += holds(boxes, x, y) ? 0 : 1;
        }
      }
      expect(missed, 0);
      expect(met, greaterThan(100000), reason: '⛔premise');
    });

    test('are the thread it is and not the box round it', () {
      final squares = SquaresMet((3000, 2000))
        ..meet(const Offset(10, 10), const Offset(2990, 1990), 5);
      final texels = SquaresMet.boxesOf([squares]).fold(
        0,
        (sum, box) => sum + (box.$3 - box.$1) * (box.$4 - box.$2),
      );
      // Some 47 columns, two or three squares in each.
      expect(texels, lessThan(3000 * 2000 ~/ 10));
    });

    test('are the squares it is on and none between two lines, whichever way '
        'they lie apart', () {
      const far = SquaresMet.side * 2 + 9.0;
      final squares = SquaresMet(size);
      for (final at in const [Offset(9, 9), Offset(far, 9), Offset(9, far)]) {
        squares.meet(at, at + const Offset(3, 3), 1);
      }
      const one = SquaresMet.side;
      const two = one * 2;
      const three = one * 3;
      expect(SquaresMet.boxesOf([squares]).toSet(), {
        (0, 0, one, one),
        (two, 0, three, one),
        (0, two, one, three),
      });
    });

    test('of a slanted one are as many as it goes through, whatever its slant',
        () {
      final squares = SquaresMet((3000, 2000))
        ..meet(const Offset(10, 10), const Offset(2990, 500), 1);
      final texels = SquaresMet.boxesOf([squares]).fold(
        0,
        (sum, box) => sum + (box.$3 - box.$1) * (box.$4 - box.$2),
      );
      // A square a column of the 47, and by each of the 8 rows the box of the
      // step that crosses into it: two more at most.
      const square = SquaresMet.side * SquaresMet.side;
      expect(texels, lessThanOrEqualTo(square * (47 + 8 * 2)));
    });

    test('moved, are the same boxes moved, as much of them as is on the '
        'target — and those of two lines are one', () {
      final one = SquaresMet(size)
        ..meet(const Offset(100, 100), const Offset(300, 120), 2);
      final other = SquaresMet(size)
        ..meet(const Offset(280, 90), const Offset(290, 400), 2);
      final both = SquaresMet.boxesOf([one, other]);
      expect(overlap(both), isFalse);
      for (final squares in [one, other]) {
        for (final (left, top, _, _) in SquaresMet.boxesOf([squares])) {
          expect(holds(both, left, top), isTrue);
        }
      }
      expect(
        SquaresMet.boxesOf([one], by: (-70, 33)),
        [
          for (final (left, top, right, bottom) in SquaresMet.boxesOf([one]))
            if (right > 70)
              (math.max(left - 70, 0), top + 33, right - 70, bottom + 33),
        ],
      );
      expect(SquaresMet.boxesOf([one], by: (-1000, 0)), isEmpty);
      expect(SquaresMet.boxesOf([SquaresMet(size)]), isEmpty);
    });
  });

  group('a line under the hand', () {
    final on = (
      view: CanvasViewport(zoom: 1.4, panX: 30, panY: -12, rotationDegrees: 7),
      scale: 1.5,
      corner: (24, 9),
      size: size,
    );

    CanvasPoint at(int i) {
      final angle = i / 40;
      final out = 60 + 40 * math.sin(i / 23);
      return CanvasPoint(
        x: 150 + out * math.cos(angle),
        y: 120 + out * math.sin(angle),
      );
    }

    LaidOnTexels laid(
      AntsOnTexels ants,
      int length, {
      OnTheTarget? shownOn,
    }) => ants.laid(
      length: length,
      then: [ants.line.first],
      closed: true,
      on: shownOn ?? on,
      width: AntsStrip.aPixel,
    );

    void growsAsItIsLaidWhole(int stride) {
      final line = <CanvasPoint>[at(0), at(stride)];
      final growing = AntsOnTexels(line);
      for (var length = 3; length <= 700; length += 1) {
        line.add(at((length - 1) * stride));
        // Not at each point: a stall's come as one.
        if (length % 7 != 0 && length % 5 != 0) {
          continue;
        }
        final grown = laid(growing, length);
        if (length % 35 != 0) {
          continue;
        }
        final whole = laid(AntsOnTexels([...line]), length);
        expect(grown.turns.length, whole.turns.length);
        for (var i = 0; i < whole.turns.length; i += 1) {
          expect(grown.turns[i], closeTo(whole.turns[i], 1e-2));
        }
        final boxes = SquaresMet.boxesOf(grown.squares);
        for (final (left, top, right, bottom)
            in SquaresMet.boxesOf(whole.squares)) {
          for (final (x, y) in [(left, top), (right - 1, bottom - 1)]) {
            expect(holds(boxes, x, y), isTrue, reason: '$length: ($x, $y)');
          }
        }
      }
    }

    test('🚨laid by its end as it grows, is what it is laid whole — its strip, '
        'and squares that hold it', () => growsAsItIsLaidWhole(1));
    test('🚨and so where each point is a leap from the one before',
        () => growsAsItIsLaidWhole(37));

    test('🚨a point more costs a point, however long it is', () {
      final line = <CanvasPoint>[at(0), at(1)];
      final growing = AntsOnTexels(line);
      final costs = <int>[];
      for (var length = 3; length <= 4000; length += 1) {
        line.add(at(length - 1));
        final before = AntsOnTexels.debugLaid;
        laid(growing, length);
        costs.add(AntsOnTexels.debugLaid - before);
      }
      expect(costs.reduce(math.max), lessThan(5));
    });

    test('is laid anew where the target shows the canvas otherwise, and where '
        'it is asked as it was when it was shorter', () {
      final line = [for (var i = 0; i < 90; i += 1) at(i)];
      final ants = AntsOnTexels(line);
      final asked = [
        (90, on),
        (90, (view: on.view, scale: 1.0, corner: on.corner, size: size)),
        (90, (view: on.view, scale: 1.5, corner: (0, 0), size: size)),
        (90, on),
        (40, on),
        (90, on),
      ];
      for (final (length, shownOn) in asked) {
        expect(
          laid(ants, length, shownOn: shownOn).turns.toList(),
          laid(
            AntsOnTexels([...line]),
            length,
            shownOn: shownOn,
          ).turns.toList(),
        );
      }
    });

    test('🚨closed, ends in the corner it goes round there, as at its every '
        'other', () {
      final ants = AntsOnTexels([
        CanvasPoint(x: 40, y: 40),
        CanvasPoint(x: 90, y: 40),
        CanvasPoint(x: 90, y: 90),
        CanvasPoint(x: 40, y: 90),
      ]);
      double acrossTheLast({required bool closed}) {
        final (:turns, squares: _) = ants.laid(
          length: 4,
          then: [ants.line.first],
          closed: closed,
          on: (view: CanvasViewport(), scale: 1, corner: (0, 0), size: size),
          width: 1,
        );
        final [x, y, otherX, otherY, _] = turns.sublist(turns.length - 5);
        return Offset(x - otherX, y - otherY).distance;
      }

      expect(acrossTheLast(closed: false), closeTo(2, 1e-4));
      expect(acrossTheLast(closed: true), closeTo(2 * math.sqrt2, 1e-4));
    });

    test('has a corner either side of it, half its width and half a texel off, '
        'and says how far along it is', () {
      final ants = AntsOnTexels([
        CanvasPoint(x: 10, y: 20),
        CanvasPoint(x: 50, y: 20),
      ]);
      final (:turns, squares: _) = ants.laid(
        length: 2,
        then: const [],
        closed: false,
        on: (view: CanvasViewport(), scale: 2, corner: (3, 5), size: size),
        width: 1,
      );
      expect(turns, [
        for (final (x, along) in const [(23.0, 0.0), (103.0, 80.0)])
          ...[x, 46.5, x, 43.5, along],
      ]);
    });
  });
}
