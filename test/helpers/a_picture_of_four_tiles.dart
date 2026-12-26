import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';

/// How many pixels a side [aPictureOfFourTiles] is.
const int fourTilesSide = 256;

/// A picture two tiles a side, each [pixel] of it told by where it lies:
/// what After Effects' own pictures were laid over, and a law's are.
BitmapSurface aPictureOfFourTiles(List<int> Function(int x, int y) pixel) {
  const tile = fourTilesSide ~/ 2;
  return BitmapSurface(
    canvasSize: const CanvasSize(width: fourTilesSide, height: fourTilesSide),
    tileSize: tile,
    tiles: {
      for (final (left, top) in const [(0, 0), (1, 0), (0, 1), (1, 1)])
        TileCoord(x: left, y: top): BitmapTile(
          size: tile,
          pixels: Uint8List.fromList([
            for (var y = top * tile; y < (top + 1) * tile; y += 1)
              for (var x = left * tile; x < (left + 1) * tile; x += 1)
                ...pixel(x, y),
          ]),
        ),
    },
  );
}
