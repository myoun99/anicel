import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/cell_noise.dart';
import 'package:anicel/src/core/drawn_numbers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show PaintedCells;

import '../helpers/an_effect_sampled.dart';

/// fx Cell Pattern's cells as its parameters say them, worked out here in
/// reals from Worley's paper, against what the app reads itself — and hands
/// the engine (`the_engine_throws_a_grain_as_the_eyedropper_reads_it_test`).
void main() {
  const paper = Rect.fromLTWH(-30, 20, 300, 200);

  int greyAt(
    Map<String, double> lanes,
    int x,
    int y, {
    CanvasPoint? offset,
  }) => PaintedCells(
    fx(
      EffectKind.cellPattern,
      lanes,
      points: {'cellOffset': offset ?? CanvasPoint(x: 0, y: 0)},
    ),
  ).on(paper).greyAt(x, y);

  test('with nothing thrown the points stand in the middle of their cells: '
      'domes, pyramids, and what lies between', () {
    // The corner of a cell lies on the paper's own, and one is 40 wide.
    const still = {'cellDisperse': 0.0, 'cellSize': 40.0};
    double far(int x, int y, {required bool bySides}) {
      double side(num at, num from) => ((at + .5 - from) / 40 % 1 - .5).abs();
      final (across, down) = (side(x, paper.left), side(y, paper.top));
      return bySides
          ? math.max(across, down)
          : math.sqrt(across * across + down * down);
    }

    for (var at = 0; at < 300; at += 1) {
      final (x, y) = (at * 7 % 211 - 30, at * 13 % 190 + 20);
      final by = far(x, y, bySides: false);
      final lies = {
        CellKind.bubbles: 1 - by * by,
        CellKind.crystals: 1 - far(x, y, bySides: true),
      };
      for (final MapEntry(key: kind, value: says) in lies.entries) {
        expect(
          greyAt({...still, 'cellKind': kind.index.toDouble()}, x, y) / 65535,
          closeTo(says, 5e-4),
          reason: '$kind at $x, $y',
        );
      }
    }
    // On a border one is as far as the other, and in the middle of a cell the
    // next lies a cell off.
    const pillow = {...still, 'cellKind': 3.0};
    expect(greyAt(pillow, -30 + 39, 41) / 65535, closeTo(.5 / 40 * 2, .02));
    // An eightieth off it both ways.
    final (near, next) = (.0125 * math.sqrt2, math.sqrt(.9875 * .9875 + .0125 * .0125));
    expect(greyAt(pillow, -30 + 19, 39) / 65535, closeTo(next - near, 5e-4));
    const tubular = {...still, 'cellKind': 4.0};
    expect(greyAt(tubular, -30 + 39, 41) / 65535, closeTo(1, .01));
    expect(greyAt(tubular, -30 + 19, 39), lessThan(200));
    // Ten pixels off a border, a quarter of a cell, the tube ends.
    expect(greyAt(tubular, -30 + 34, 39) / 65535, closeTo(1 - .55 * .55, .03));
  });

  test('a plate is one grey to its border, each its own', () {
    const plates = {'cellKind': 2.0, 'cellDisperse': 0.0, 'cellSize': 40.0};
    final greys = <int>{};
    for (var cell = 0; cell < 6; cell += 1) {
      final own = {
        for (final x in const [2, 20, 37])
          for (final y in const [2, 20, 37])
            greyAt(plates, -30 + 40 * cell + x, 20 + y),
      };
      expect(own, hasLength(1), reason: '$cell');
      greys.addAll(own);
    }
    expect(greys, hasLength(6));
    // And the pixel its border goes through is of both: the paper's corner
    // half a pixel off, one lies half in each.
    final [here, there, both] = [
      for (final x in const [30, 50, 39])
        greyAt(plates, -30 + x, 40, offset: CanvasPoint(x: -.5, y: 0)),
    ];
    expect(both, closeTo((here + there) / 2, 1200));
  });

  test('each cell\'s point is thrown as far as it is told, and goes on in a '
      'time of its own', () {
    // Where a dome is highest its point stands.
    CanvasPoint top(Map<String, double> lanes, int cell) {
      var (most, found) = (0, (0, 0));
      for (var y = 0; y < 100; y += 1) {
        for (var x = 0; x < 100; x += 1) {
          final grey = greyAt(
            {...lanes, 'cellSize': 100.0},
            -30 + 100 * cell + x,
            20 + y,
          );
          if (grey > most) {
            (most, found) = (grey, (x, y));
          }
        }
      }
      return CanvasPoint(x: found.$1.toDouble(), y: found.$2.toDouble());
    }

    final (right, below, _) = drawnNumbers(0, 0, 0);
    CanvasPoint says(int cell, double turns) {
      final (x, y) = (right + cell, below);
      final time = turns * 4 + (x * 49471 + y * 37345 & 0xFFFF) / 65536;
      final from = drawnNumbers(x, y, time.floor());
      final to = drawnNumbers(x, y, time.floor() + 1);
      final part = time - time.floor();
      final eased = part * part * part * (part * (part * 6 - 15) + 10);
      double thrown(int from, int to) =>
          50 + 50 * ((from + (to - from) * eased) / 4294967296 - .5);
      return CanvasPoint(
        x: thrown(from.$1, to.$1),
        y: thrown(from.$2, to.$2),
      );
    }

    for (final (cell, degrees) in const [(0, 0.0), (1, 0.0), (1, 36.0), (0, 400.0)]) {
      final at = top({'cellDisperse': .5, 'evolution': degrees}, cell);
      final told = says(cell, degrees / 360);
      expect(at.x + .5, closeTo(told.x, 1), reason: '$cell at $degrees');
      expect(at.y + .5, closeTo(told.y, 1), reason: '$cell at $degrees');
    }
  });

  test('where it comes round it is as it was, and seeds are others', () {
    List<int> greys(Map<String, double> lanes) => [
      for (var at = 0; at < 40; at += 1) greyAt(lanes, at * 7 - 30, at * 5 + 20),
    ];
    const round = {'cycleEvolution': 1.0, 'cycle': 2.0};
    expect(greys({...round, 'evolution': 720}), greys(round));
    expect(greys({...round, 'evolution': 360}), isNot(greys(round)));
    expect(greys({'evolution': 720}), isNot(greys({})));
    expect(greys({'randomSeed': 1}), isNot(greys({})));
  });
}
