import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_shapes.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_ops.dart';

/// A shape a painter drew itself through the grid's CPU raster
/// (`paintTimelineGridShapes`), read back out of its op: in the logical
/// pixels of the canvas it was drawn on, its colour, its corner's radius
/// (none for a box), the op's mask — the corners a rounded box rounds,
/// the one a grip's right angle stands in, the sides a ring leaves open —
/// and a ring's line width, a rounded ring's or a head's triangle's (null
/// for any other op).
typedef DrawnGridShape = ({
  int op,
  Rect rect,
  Color color,
  double radius,
  int mask,
  double? line,
});

/// What the painters draw through the grid's CPU raster from here on in
/// this test, in order — each stream's ops, and the pixels each was written
/// in (`debugGridShapesWritten`).
final class GridShapesDrawn {
  GridShapesDrawn._(this.streams);

  final List<({Int32List ops, TimelineGridPixels pixels})> streams;

  /// Every shape drawn, stream by stream and op by op.
  List<DrawnGridShape> get shapes => [
    for (final (:ops, :pixels) in streams) ..._shapesOf(ops, pixels),
  ];

  /// The shapes of the [index]th stream drawn — one picture laid.
  List<DrawnGridShape> shapesOf(int index) {
    final (:ops, :pixels) = streams[index];
    return [..._shapesOf(ops, pixels)];
  }

  /// The grips drawn ([TimelineGridTileOp.grip]).
  List<DrawnGridShape> get grips => _of(TimelineGridTileOp.grip);

  /// The rounded boxes filled ([TimelineGridTileOp.rrectFill]) — a block's
  /// paper, and the lines drawn on it — an in-between mark aside ([marks]).
  List<DrawnGridShape> get fills => _of(TimelineGridTileOp.rrectFill);

  /// The rings ([TimelineGridTileOp.rrectRing]), an in-between mark aside.
  List<DrawnGridShape> get rings => _of(TimelineGridTileOp.rrectRing);

  /// A head's triangles ([TimelineGridTileOp.triangleRing], I-185).
  List<DrawnGridShape> get triangles => _of(TimelineGridTileOp.triangleRing);

  /// The in-between marks: a box filled or ringed as round as it is narrow
  /// (`InbetweenMarkOps.inbetweenMark`), to a q8 step — a letter of its block (F-297),
  /// set aside where a spy holds a row's boxes to its substrate, as the
  /// canvas spies set a stadium aside (`isInbetweenMarkShape`).
  List<DrawnGridShape> get marks => [
    for (final shape in shapes)
      if (_isMark(shape)) shape,
  ];

  List<DrawnGridShape> _of(int op) => [
    for (final shape in shapes)
      if (shape.op == op && !_isMark(shape)) shape,
  ];

  static bool _isMark(DrawnGridShape shape) =>
      (shape.op == TimelineGridTileOp.rrectFill ||
          shape.op == TimelineGridTileOp.rrectRing) &&
      (shape.radius * 2 - shape.rect.shortestSide).abs() <= 1 / 256;

  void clear() => streams.clear();
}

/// Listens to what the painters draw through the grid's CPU raster for
/// the rest of this test.
GridShapesDrawn listenToGridShapes() {
  final streams = <({Int32List ops, TimelineGridPixels pixels})>[];
  debugGridShapesWritten = streams;
  addTearDown(() => debugGridShapesWritten = null);
  return GridShapesDrawn._(streams);
}

/// The shapes of an op stream [ops] written in [pixels] — a tile's own
/// (`TimelineGridTileStore.debugForegroundOps`), read as a drawn stream's
/// are.
List<DrawnGridShape> gridShapesIn(Int32List ops, TimelineGridPixels pixels) =>
    [..._shapesOf(ops, pixels)];

Iterable<DrawnGridShape> _shapesOf(
  Int32List ops,
  TimelineGridPixels pixels,
) sync* {
  final (:origin, devicePixelRatio: dpr) = pixels;
  Rect logical(double x, double y, double w, double h) => Rect.fromLTWH(
    origin.dx + x / dpr,
    origin.dy + y / dpr,
    w / dpr,
    h / dpr,
  );
  double q8(int word) => word / 256;
  Rect q8Box(int at) => logical(
    q8(ops[at + 1]),
    q8(ops[at + 2]),
    q8(ops[at + 3]),
    q8(ops[at + 4]),
  );
  var at = 0;
  while (at < ops.length) {
    final op = ops[at];
    final (words, rect, radius, mask, rgba) = switch (op) {
      TimelineGridTileOp.fillRect || TimelineGridTileOp.hline => (
        6,
        logical(
          ops[at + 1].toDouble(),
          ops[at + 2].toDouble(),
          ops[at + 3].toDouble(),
          ops[at + 4].toDouble(),
        ),
        0.0,
        0,
        ops[at + 5],
      ),
      TimelineGridTileOp.vline => (
        6,
        logical(
          ops[at + 1].toDouble(),
          ops[at + 2].toDouble(),
          ops[at + 4].toDouble(),
          ops[at + 3].toDouble(),
        ),
        0.0,
        0,
        ops[at + 5],
      ),
      TimelineGridTileOp.glyph => (
        8,
        logical(
          ops[at + 1].toDouble(),
          ops[at + 2].toDouble(),
          ops[at + 5].toDouble(),
          ops[at + 6].toDouble(),
        ),
        0.0,
        0,
        ops[at + 7],
      ),
      TimelineGridTileOp.rrectFill => (
        8,
        q8Box(at),
        q8(ops[at + 5]) / dpr,
        ops[at + 6],
        ops[at + 7],
      ),
      TimelineGridTileOp.rrectRing => (
        10,
        q8Box(at),
        q8(ops[at + 5]) / dpr,
        ops[at + 8],
        ops[at + 9],
      ),
      TimelineGridTileOp.grip => (
        9,
        q8Box(at),
        q8(ops[at + 5]) / dpr,
        ops[at + 7],
        ops[at + 8],
      ),
      TimelineGridTileOp.triangleRing => (7, q8Box(at), 0.0, 0, ops[at + 6]),
      _ => throw StateError('op $op at word $at is no grid op'),
    };
    yield (
      op: op,
      rect: rect,
      color: Color.fromARGB(
        (rgba >> 24) & 0xff,
        rgba & 0xff,
        (rgba >> 8) & 0xff,
        (rgba >> 16) & 0xff,
      ),
      radius: radius,
      mask: mask,
      line: switch (op) {
        TimelineGridTileOp.rrectRing => q8(ops[at + 7]) / dpr,
        TimelineGridTileOp.triangleRing => q8(ops[at + 5]) / dpr,
        _ => null,
      },
    );
    at += words;
  }
}
