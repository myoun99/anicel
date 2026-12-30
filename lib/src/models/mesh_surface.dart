import 'dart:math' as math;

import '../core/warp_style.dart' show WarpNet;
import 'canvas_point.dart';
import 'drawn_value.dart' show placesOfBoth;
import 'mesh_shape.dart';

/// WHERE EVERY PLACE OF THE PAPER IS DRAWN, carried by a [MeshShape]: patch by
/// patch a polynomial of three either way, so what the engine is told of it is
/// the surface itself and no likeness of it ([net]).
final class MeshSurface {
  MeshSurface(this._shape);

  final MeshShape _shape;

  /// How many patches a side the engine draws at the most
  /// (rust/src/kernels/effects/blur/warped.rs).
  static const int mostPatches = 64;

  /// Where one patch ends and the next begins, across and down, 0 to 1:
  /// wherever a grid the shape is held by has handles.
  late final List<double> across = _endsOf((grid) => grid.columns);
  late final List<double> down = _endsOf((grid) => grid.rows);

  List<double> _endsOf(int Function(MeshHandles grid) cellsOf) {
    final ends = _shape.grids.fold(
      _evenly(1),
      (ends, grid) => placesOfBoth(ends, _evenly(cellsOf(grid))),
    );
    // Of more grids than anyone lays over one another: as near as those come.
    return ends.length - 1 > mostPatches ? _evenly(mostPatches) : ends;
  }

  static List<double> _evenly(int cells) => [
    for (var at = 0; at <= cells; at += 1) at / cells,
  ];

  /// Where the place [at] of the paper is drawn, both shares of it.
  CanvasPoint goes(CanvasPoint at) => _spotAt(at.x, at.y).at;

  /// The places Bernstein draws the patches by, a row after another, from the
  /// corner of a paper [width] by [height]: four a patch each way, the last
  /// of one the first of the next.
  WarpNet net({required double width, required double height}) {
    final spots = [
      for (final v in down) [for (final u in across) _spotAt(u, v)],
    ];
    return [
      for (final (row, v) in _placesBy(down))
        for (final (column, u) in _placesBy(across))
          () {
            final (:at, :byU, :byV, :byBoth) = spots[row][column];
            return (
              (at.x + u * byU.x + v * byV.x + u * v * byBoth.x) * width,
              (at.y + u * byU.y + v * byV.y + u * v * byBoth.y) * height,
            );
          }(),
    ];
  }

  /// Of each of Bernstein's places along [ends] which of those it lies by, and
  /// how far from it: a third of the patch on that side.
  static Iterable<(int, double)> _placesBy(List<double> ends) sync* {
    for (final (index, end) in ends.indexed) {
      if (index > 0) {
        yield (index, (ends[index - 1] - end) / 3);
      }
      yield (index, 0);
      if (index < ends.length - 1) {
        yield (index, (ends[index + 1] - end) / 3);
      }
    }
  }

  /// The line of the paper [at] so far across, from the top down — or,
  /// [level], so far down, from the left on —, by [steps] places.
  List<CanvasPoint> line(double at, {required bool level, required int steps}) =>
      [
        for (var step = 0; step <= steps; step += 1)
          goes(
            level
                ? CanvasPoint(x: step / steps, y: at)
                : CanvasPoint(x: at, y: step / steps),
          ),
      ];

  _Spot _spotAt(double u, double v) {
    var (x, y) = (u, v);
    var (byUx, byUy, byVx, byVy) = (1.0, 0.0, 0.0, 1.0);
    var (bothX, bothY) = (0.0, 0.0);
    for (final (:columns, :rows, :carried) in _shape.grids) {
      for (final (handle: j, share: down, speed: downSpeed) in _sharesAt(
        v,
        rows,
      )) {
        for (final (handle: i, :share, :speed) in _sharesAt(u, columns)) {
          final by = carried[j * (columns + 1) + i];
          x += share * down * by.x;
          y += share * down * by.y;
          byUx += speed * down * by.x;
          byUy += speed * down * by.y;
          byVx += share * downSpeed * by.x;
          byVy += share * downSpeed * by.y;
          bothX += speed * downSpeed * by.x;
          bothY += speed * downSpeed * by.y;
        }
      }
    }
    return (
      at: CanvasPoint(x: x, y: y),
      byU: CanvasPoint(x: byUx, y: byUy),
      byV: CanvasPoint(x: byVx, y: byVy),
      byBoth: CanvasPoint(x: bothX, y: bothY),
    );
  }

  /// How much of each handle of a line of [cells] cells, evenly apart over
  /// 0…1, there is [at] a place of it, and how fast that goes: a cubic from a
  /// handle to the next, as steep at each as from the one before it to the
  /// one after it — at an end, to the next.
  static List<_Share> _sharesAt(double at, int cells) {
    final cell = (at * cells).floor().clamp(0, cells - 1);
    final on = at * cells - cell;
    final left = 1 - on;
    // Hermite's: of where the cell's two ends lie, and of how steep each is.
    final lies = [
      (left * left * (1 + 2 * on), -6 * on * left),
      (on * on * (3 - 2 * on), 6 * on * left),
    ];
    final steep = [
      (on * left * left, left * (1 - 3 * on)),
      (-on * on * left, on * (3 * on - 2)),
    ];
    _Share of(int handle, (double, double) cubic, double times) => (
      handle: handle,
      share: cubic.$1 * times,
      speed: cubic.$2 * times * cells,
    );
    final shares = <_Share>[];
    for (final end in const [0, 1]) {
      final handle = cell + end;
      final (before, after) = (
        math.max(handle - 1, 0),
        math.min(handle + 1, cells),
      );
      shares
        ..add(of(handle, lies[end], 1))
        ..add(of(after, steep[end], 1 / (after - before)))
        ..add(of(before, steep[end], -1 / (after - before)));
    }
    return shares;
  }
}

/// A place of the surface: where it is, how fast it goes across and down the
/// paper, and how that turns by both.
typedef _Spot = ({
  CanvasPoint at,
  CanvasPoint byU,
  CanvasPoint byV,
  CanvasPoint byBoth,
});

typedef _Share = ({int handle, double share, double speed});
