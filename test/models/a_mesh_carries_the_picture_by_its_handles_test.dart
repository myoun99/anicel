import 'dart:convert';
import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/mesh_shape.dart';
import 'package:anicel/src/models/mesh_surface.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/ui/timeline/effect_lane_editing.dart'
    show effectKeyedAt, meshCellsAt, meshKeyedAt;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_bicubic_patch.dart';

/// fx Mesh Warp's mesh: where it carries every place of the paper, held by
/// few handles or by many, and what the engine is told of that.
void main() {
  CanvasPoint at(double x, double y) => CanvasPoint(x: x, y: y);

  Matcher isAt(CanvasPoint place, {double within = 1e-12}) =>
      isA<CanvasPoint>()
          .having((at) => at.x, 'x', closeTo(place.x, within))
          .having((at) => at.y, 'y', closeTo(place.y, within));

  /// [shape] with the handle [across] and [down] of a grid of [cells] cells
  /// carried [by] more.
  MeshShape carried(
    MeshShape shape,
    (int, int) cells,
    (int, int) handle,
    CanvasPoint by,
  ) => shape.carriedOn(
    handle.$2 * (cells.$1 + 1) + handle.$1,
    columns: cells.$1,
    rows: cells.$2,
    by: by,
  );

  final places = [
    for (var each = 0; each < 200; each += 1)
      at((each * 0.6180339887) % 1, (each * 0.7548776662) % 1),
    at(0, 0),
    at(1, 1),
    at(1, 0.3),
  ];

  /// Held by a coarse grid, a finer one of other cells, and one finer in one
  /// way alone.
  final held = () {
    final random = math.Random(3);
    var shape = MeshShape.atRest;
    for (final (cells, many) in const [((3, 2), 5), ((7, 5), 9), ((1, 4), 3)]) {
      for (var each = 0; each < many; each += 1) {
        shape = carried(
          shape,
          cells,
          (random.nextInt(cells.$1 + 1), random.nextInt(cells.$2 + 1)),
          at(random.nextDouble() * 0.2 - 0.1, random.nextDouble() * 0.2 - 0.1),
        );
      }
    }
    return shape;
  }();

  test('at rest every place is where it was', () {
    final surface = MeshSurface(MeshShape.atRest);
    for (final place in places) {
      expect(surface.goes(place), isAt(place));
    }
    expect([surface.across, surface.down], [[0, 1], [0, 1]]);
  });

  test('a handle goes where it is carried, the others stay, and past two '
      'cells nothing moves', () {
    final surface = MeshSurface(
      carried(MeshShape.atRest, (6, 5), (2, 3), at(0.08, -0.05)),
    );
    for (var down = 0; down <= 5; down += 1) {
      for (var across = 0; across <= 6; across += 1) {
        final rest = at(across / 6, down / 5);
        expect(
          surface.goes(rest),
          isAt(
            (across, down) == (2, 3) ? at(rest.x + 0.08, rest.y - 0.05) : rest,
          ),
        );
      }
    }
    for (final place in places) {
      final near = (place.x * 6 - 2).abs() < 2 && (place.y * 5 - 3).abs() < 2;
      if (!near) {
        expect(surface.goes(place), isAt(place), reason: '$place');
      }
    }
    // Halfway to the next it is carried 9/16 of the way, by the spline's sums,
    // and a little back past that one.
    expect(surface.goes(at(2.5 / 6, 3 / 5)).x, closeTo(2.5 / 6 + 0.045, 1e-12));
    expect(surface.goes(at(3.5 / 6, 3 / 5)).x, closeTo(3.5 / 6 - 0.005, 1e-12));
  });

  test('all carried alike carry the picture so: aside, larger, aslant', () {
    var shape = MeshShape.atRest;
    CanvasPoint there(CanvasPoint place) =>
        at(0.1 + 1.3 * place.x - 0.2 * place.y, 0.05 * place.x + 0.7 * place.y);
    for (var index = 0; index < 5 * 4; index += 1) {
      final rest = MeshShape.restOf(index, columns: 4, rows: 3);
      final to = there(rest);
      shape = shape.carriedOn(
        index,
        columns: 4,
        rows: 3,
        by: at(to.x - rest.x, to.y - rest.y),
      );
    }
    final surface = MeshSurface(shape);
    for (final place in places) {
      expect(surface.goes(place), isAt(there(place)));
    }
  });

  test('held by other cells it is the shape it was, and a handle of those '
      'moves what lies by it alone', () {
    final before = MeshSurface(held);
    final after = MeshSurface(carried(held, (12, 12), (6, 6), at(0.02, 0.03)));
    for (final place in places) {
      final far = math.max(
        (place.x * 12 - 6).abs(),
        (place.y * 12 - 6).abs(),
      );
      if (far >= 2) {
        expect(after.goes(place), isAt(before.goes(place)), reason: '$place');
      }
    }
    final was = before.goes(at(0.5, 0.5));
    expect(after.goes(at(0.5, 0.5)), isAt(at(was.x + 0.02, was.y + 0.03)));
    expect(
      carried(carried(held, (12, 12), (6, 6), at(0.25, 0)), (12, 12), (6, 6), at(-0.25, 0)),
      held,
      reason: 'and put back it is as if it never was',
    );
  });

  test('two grids of as many cells one way are two', () {
    final by = at(0.1, 0.05);
    final both = carried(
      carried(MeshShape.atRest, (3, 2), (1, 1), by),
      (3, 5),
      (1, 1),
      by,
    );
    expect(both.grids, hasLength(2));
    // The one's handle stands a half down, the other's a fifth.
    final (here, there) = (at(1 / 3, 1 / 2), at(1 / 3, 1 / 5));
    final (one, other) = (
      MeshSurface(carried(MeshShape.atRest, (3, 2), (1, 1), by)),
      MeshSurface(carried(MeshShape.atRest, (3, 5), (1, 1), by)),
    );
    for (final place in [here, there]) {
      final (a, b) = (one.goes(place), other.goes(place));
      expect(
        MeshSurface(both).goes(place),
        isAt(at(a.x + b.x - place.x, a.y + b.y - place.y)),
      );
    }
    // As many handles carried alike, and another shape.
    final turned = carried(MeshShape.atRest, (2, 3), (1, 1), by);
    expect(
      turned.isAbout(carried(MeshShape.atRest, (3, 2), (0, 1), by)),
      isFalse,
    );
  });

  test('a handle is keyed where it is dropped, whatever carried it before, '
      'by the cells there are at that frame', () {
    final effect = [
      (0, 2.0),
      (10, 6.0),
    ].fold(
      LayerEffect.defaults(
        id: const EffectId('fx'),
        kind: EffectKind.meshWarp,
      ).withDrawn(meshId, PropertyTrack(keys: {0: PropertyKey(held)})),
      (effect, key) =>
          effectKeyedAt(effect, key.$1, {meshColumnsId: key.$2, meshRowsId: 3}),
    );
    expect(meshCellsAt(effect, 0), (columns: 2, rows: 3));
    expect(meshCellsAt(effect, 10), (columns: 6, rows: 3));
    final to = at(0.4, 0.7);
    for (final (frame, columns) in const [(0, 2), (10, 6)]) {
      final keyed = meshKeyedAt(effect, frame, index: 8, to: to);
      expect(
        MeshSurface(
          keyed.handDrawn[meshId]!.keyAt(frame)!.value as MeshShape,
        ).goes(MeshShape.restOf(8, columns: columns, rows: 3)),
        isAt(to),
        reason: 'at $frame',
      );
    }
  });

  test('the engine is told the surface itself, patch by patch', () {
    final surface = MeshSurface(held);
    final (across, down) = (surface.across, surface.down);
    // Thirds and sevenths; halves, fifths and quarters.
    expect((across.length, down.length), (1 + 2 + 6 + 1, 1 + 1 + 4 + 2 + 1));
    final net = surface.net(width: 1920, height: 1080);
    final row = 3 * (across.length - 1) + 1;
    expect(net, hasLength(row * (3 * (down.length - 1) + 1)));
    for (final place in places) {
      int cellOf(double at, List<double> ends) =>
          math.min(ends.lastIndexWhere((end) => end <= at), ends.length - 2);
      double within(double at, List<double> ends) {
        final cell = cellOf(at, ends);
        return (at - ends[cell]) / (ends[cell + 1] - ends[cell]);
      }

      final (i, j) = (cellOf(place.x, across), cellOf(place.y, down));
      final patch = [
        for (var at = 0; at < 16; at += 1)
          net[(3 * j + at ~/ 4) * row + 3 * i + at % 4],
      ];
      final (x, y) = patchAt(
        patch,
        within(place.x, across),
        within(place.y, down),
      ).drawn;
      final told = surface.goes(place);
      expect(at(x, y), isAt(at(told.x * 1920, told.y * 1080), within: 1e-9));
    }
  });

  test('a line goes where each place of it does, whichever way and at '
      'whatever steps it is asked for', () {
    final surface = MeshSurface(held);
    for (final steps in const [1, 5, 96]) {
      for (final along in const [0.0, 0.2, 1 / 3, 0.5, 0.91, 1.0]) {
        for (final level in const [true, false]) {
          final line = surface.line(along, level: level, steps: steps);
          expect(line, hasLength(steps + 1));
          for (final (step, place) in line.indexed) {
            final on = step / steps;
            expect(
              place,
              isAt(surface.goes(level ? at(on, along) : at(along, on))),
              reason: '$along, level: $level, $step of $steps',
            );
          }
        }
      }
    }
  });

  test('of more grids than it draws it is told as near as sixty-four come', () {
    var shape = MeshShape.atRest;
    for (final cells in const [31, 30, 29]) {
      shape = carried(shape, (cells, cells), (cells ~/ 2, 9), at(0.01, 0.02));
    }
    final surface = MeshSurface(shape);
    expect(surface.across, hasLength(65));
    expect(
      surface.net(width: 1, height: 1),
      hasLength((3 * 64 + 1) * (3 * 64 + 1)),
    );
  });

  test('halfway to another it is halfway everywhere, whatever holds the two', () {
    final other = carried(
      carried(MeshShape.atRest, (4, 4), (1, 1), at(0.1, 0.1)),
      (7, 5),
      (3, 3),
      at(-0.1, 0),
    );
    final (from, to) = (MeshSurface(held), MeshSurface(other));
    for (final t in const [0.0, 0.25, 1.0]) {
      final between = MeshSurface(held.towards(other, t));
      for (final place in places) {
        expect(
          between.goes(place),
          isAt(CanvasPoint.lerp(from.goes(place), to.goes(place), t)),
        );
      }
    }
  });

  test('it is one shape in whichever order it was drawn, and about another '
      'off by a sum', () {
    final (coarse, fine) = (at(0.1, 0.2), at(-0.05, 0.3));
    final one = carried(
      carried(MeshShape.atRest, (2, 2), (1, 1), coarse),
      (9, 2),
      (4, 0),
      fine,
    );
    final other = carried(
      carried(MeshShape.atRest, (9, 2), (4, 0), fine),
      (2, 2),
      (1, 1),
      coarse,
    );
    expect(other, one);
    expect(other.hashCode, one.hashCode);
    expect(one.carried, 2);
    final off = carried(one, (2, 2), (1, 1), at(1e-15, 0));
    expect(off, isNot(one));
    expect(off.isAbout(one), isTrue);
    expect(carried(one, (2, 2), (1, 1), at(0, 0.01)).isAbout(one), isFalse);
    expect(one.isAbout(MeshShape.atRest), isFalse);
  });

  test('it is kept in a file, key by key', () {
    final effect = LayerEffect.defaults(
      id: const EffectId('fx'),
      kind: EffectKind.meshWarp,
    ).withDrawn(meshId, PropertyTrack(keys: {3: PropertyKey(held)}));
    final read = LayerEffect.fromJson(
      jsonDecode(jsonEncode(effect.toJson())) as Map<String, dynamic>,
    );
    expect(read, effect);
    expect(read.handDrawn[meshId]!.keyAt(3)!.value, held);
    expect(MeshShape.fromJson(const <List<num>>[]), MeshShape.atRest);
    // A grid that does not say of each of its handles is none.
    expect(
      MeshShape.fromJson(const [
        [1, 1, 0.5, 0.5],
        [1, 1, 0, 0, 0, 0, 0, 0, 0.5, 0.5],
      ]).carried,
      1,
    );
  });
}
