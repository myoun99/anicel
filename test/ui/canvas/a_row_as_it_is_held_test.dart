import 'dart:typed_data';
import 'dart:ui';

import 'package:anicel/src/models/bitmap_surface.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart';
import 'package:anicel/src/ui/canvas/a_row_as_it_is_held.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart'
    show RowFloat;
import 'package:anicel/src/ui/canvas/landing_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// A pick reads a row a canvas holds something open over as it is shown:
/// what floats laid over the hole in order, by its place and its laying
/// (card an-alt-tap-lands-an-open-transform-box).
void main() {
  const side = defaultCelTileSize;
  const red = 0xFF0000FF;
  const blue = 0x0000FFFF;

  BitmapTile tileWith(Map<(int, int), int> pixels) {
    final bytes = Uint8List(side * side * 4);
    for (final MapEntry(key: (x, y), value: rgba) in pixels.entries) {
      ByteData.sublistView(bytes).setUint32((y * side + x) * 4, rgba);
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  BitmapSurface celWith(Map<(int, int), int> pixels) => BitmapSurface(
    canvasSize: const CanvasSize(width: 64, height: 64),
    tiles: {TileCoord(x: 0, y: 0): tileWith(pixels)},
  );

  int? Function(int x, int y) read(BitmapSurface under, List<RowFloat> over) =>
      shownWith(under, over).at;

  _Held floating(
    Map<(int, int), int> pixels, {
    double dx = 0,
    double dy = 0,
    HeldLaying laying = const LaidOver(),
  }) => _Held([
    (
      tiles: {TileCoord(x: 0, y: 0): tileWith(pixels)},
      dx: dx,
      dy: dy,
      laying: laying,
    ),
  ]);

  test('with nothing over it, the cel it draws — on its own paper', () {
    final cel = celWith({(3, 4): red});
    final row = read(cel, const []);
    expect((row(3, 4), row(4, 4)), (red, 0));
    expect(shownWith(cel, const []).paper, cel.canvasSize);
  });

  test('shows something where its cel does or anything floats, and nothing '
      'where neither is — a cel cleared of its ink has none', () {
    final RowFloat float = (
      preview: floating({(3, 5): blue}),
      canvasToRow: null,
    );
    final inked = celWith({(3, 4): red});
    final cleared = celWith({});
    expect(
      [
        for (final (cel, over) in [
          (inked, const <RowFloat>[]),
          (cleared, [float]),
          (cleared, const <RowFloat>[]),
        ])
          shownWith(cel, over).shows,
      ],
      [true, true, false],
    );
  });

  test('🚨what floats, at its place — the cel where it lays nothing', () {
    final row = read(celWith({(3, 4): red, (13, 5): red}), [
      (
        preview: floating({(3, 5): blue}, dx: 10),
        canvasToRow: null,
      ),
    ]);
    expect((row(13, 5), row(3, 5), row(3, 4)), (blue, 0, red));
  });

  test('a float left of its tile and above it', () {
    final row = read(celWith({}), [
      (
        preview: floating({(8, 9): blue}, dx: -6, dy: -7),
        canvasToRow: null,
      ),
    ]);
    expect((row(2, 2), row(8, 9)), (blue, 0));
  });

  test('🚨on a row placed elsewhere, where the canvas shows it', () {
    // The row moved right by 30 and down by 2, and grown twice.
    const placement = LayerPlacement(2, 0, 0, 2, 30, 2);
    final row = read(celWith({}), [
      (
        preview: floating({(34, 8): blue, (35, 9): blue}),
        canvasToRow: placementUndone(placement),
      ),
    ]);
    expect((row(2, 3), row(34, 8)), (blue, 0));
  });

  test('a partly clear pixel over ink, in order', () {
    const halfBlue = 0x0000FF80;
    final row = read(celWith({(1, 1): red}), [
      (preview: floating({(1, 1): halfBlue}), canvasToRow: null),
    ]);
    expect(row(1, 1), 0x7F0080FF);
    final bare = read(celWith({}), [
      (preview: floating({(1, 1): halfBlue}), canvasToRow: null),
    ]);
    expect(bare(1, 1), halfBlue);
  });

  test('one that erases takes away by its alpha', () {
    final row = read(celWith({(1, 1): red, (2, 1): red, (3, 1): red}), [
      (
        preview: floating(
          {(1, 1): 0x000000FF, (2, 1): 0x00000080},
          laying: const LaidErasing(),
        ),
        canvasToRow: null,
      ),
    ]);
    expect((row(1, 1), row(2, 1), row(3, 1)), (0, 0xFF00007F, red));
  });

  test('🚨one that replaces is the row over its region, clear pixels and '
      'all', () {
    final row = read(celWith({(1, 1): red, (2, 1): red, (5, 1): red}), [
      (
        preview: floating(
          {(2, 1): blue},
          laying: const LaidReplacing(Rect.fromLTWH(0, 0, 4, 4)),
        ),
        canvasToRow: null,
      ),
    ]);
    expect((row(1, 1), row(2, 1), row(5, 1)), (0, blue, red));
  });

  test('none past the pasteboard, whatever floats there', () {
    final cel = celWith({});
    final past = cel.pasteboard.rightExclusive;
    final row = read(cel, [
      (
        preview: floating({(0, 0): blue}, dx: past.toDouble()),
        canvasToRow: null,
      ),
    ]);
    expect(row(past, 0), isNull);
  });
}

class _Held implements LandingPreview {
  _Held(this.heldTiles);

  @override
  final List<HeldTiles> heldTiles;

  @override
  Rect get drawnWorldRect => Rect.largest;

  @override
  void paintInto(Canvas canvas, {required double pixelRatio}) =>
      throw UnsupportedError('read a pixel at a time');
}
