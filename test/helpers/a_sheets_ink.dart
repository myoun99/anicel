import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/export/sheet_ink_picture.dart';

/// A sheet's surface of [size], [colour] (straight, red first) over its
/// first [width] columns of its first [height] rows.
BitmapSurface inkedSurface(
  CanvasSize size,
  List<int> colour, {
  int? width,
  int? height,
}) {
  const side = defaultCelTileSize;
  final right = width ?? size.width;
  final bottom = height ?? size.height;
  BitmapTile tile(int left, int top) {
    final pixels = Uint8List(side * side * 4);
    for (var y = 0; y < side && top + y < bottom; y += 1) {
      for (var x = 0; x < side && left + x < right; x += 1) {
        pixels.setAll((y * side + x) * 4, colour);
      }
    }
    return BitmapTile(size: side, pixels: pixels);
  }

  return BitmapSurface(
    canvasSize: size,
    tileSize: side,
    tiles: {
      for (var y = 0; y * side < bottom; y += 1)
        for (var x = 0; x * side < right; x += 1)
          TileCoord(x: x, y: y): tile(x * side, y * side),
    },
  );
}

/// A sheet's ink as an export lays it: what each of [windows] shows of its
/// surface, [surfaceOf] it — of none where that is null.
SheetInkPaper inkPaperOf(
  Iterable<SheetInk> windows,
  BitmapSurface? Function(SheetInk window) surfaceOf,
) {
  final paper = SheetInkPaper(windows);
  for (final window in paper.windows) {
    if (surfaceOf(window) case final surface?) {
      paper.lay(window, surface);
    }
  }
  return paper;
}
