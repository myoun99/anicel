import 'dart:ui' show Offset;

import 'package:vector_math/vector_math_64.dart' show Matrix4;

import '../../core/floor_math.dart';
import '../../models/bitmap_surface.dart';
import '../../models/canvas_point.dart';
import '../../models/tile_coord.dart';
import '../../services/canvas_color_sampler.dart'
    show CelPixels, surfacePixelRgba, tilePixelRgba;
import '../../services/cel_text_laying.dart' show celSurfaceWithTextsLaid;
import 'bitmap_surface_painter.dart' show RowFloat;
import 'landing_preview.dart';

/// The pixels of a row as a canvas shows it while it holds something open
/// over its cel: [under] — the cel it draws there, with its hole — and
/// [over], what floats, laid over it in order as the engine lays it
/// ([LandingPreview.heldTiles], `layHeld`) — read a pixel at a time, for a
/// pick. A row resampled into is read at the nearest pixel of what floats.
///
/// ⛔A pixel and not the landing: a lift can hold a range's every row, and
/// to make each one's landing so that a pick may read one pixel of it
/// stands the UI still (H108). What is read is the tiles under the pointer.
CelPixels shownWith(BitmapSurface under, List<RowFloat> over) => (
  paper: under.canvasSize,
  shows: over.isNotEmpty || under.showsSomethingNow,
  at: (x, y) => _shownAt(under, over, x, y),
);

int? _shownAt(BitmapSurface under, List<RowFloat> over, int x, int y) {
  final cel = surfacePixelRgba(celSurfaceWithTextsLaid(under), x, y);
  if (cel == null) {
    return null;
  }
  var shown = cel;
  for (final (:preview, :canvasToRow) in over) {
    for (final held in preview.heldTiles) {
      final pixel = _pixelOf(held, canvasToRow, x, y);
      shown = switch (held.laying) {
        LaidOver() => _over(pixel, shown),
        LaidErasing() => _over(0, shown, left: 255 - (pixel & 0xFF)),
        LaidReplacing(:final region) =>
          region.contains(Offset(x + 0.5, y + 0.5)) ? pixel : shown,
      };
    }
  }
  return shown;
}

/// The straight RGBA [held] lays on pixel ([x], [y]) of its row.
int _pixelOf(HeldTiles held, Matrix4? canvasToRow, int x, int y) {
  final size = held.tiles.values.firstOrNull?.size;
  if (size == null) {
    return 0;
  }
  final there = rowToHeld(
    held,
    canvasToRow,
  ).apply(CanvasPoint(x: x + 0.5, y: y + 0.5));
  final heldX = there.x.floor();
  final heldY = there.y.floor();
  final tile = held.tiles[TileCoord(
    x: floorDiv(heldX, size),
    y: floorDiv(heldY, size),
  )];
  return tile == null ? 0 : tilePixelRgba(tile, heldX, heldY);
}

/// [pixel] laid source-over [under], both straight RGBA — [under] with
/// [left] of 255 left of it, where the laying takes some away.
int _over(int pixel, int under, {int left = 255}) {
  final laid = (pixel & 0xFF) / 255;
  final below = (under & 0xFF) / 255 * (left / 255) * (1 - laid);
  final alpha = laid + below;
  if (alpha <= 0) {
    return 0;
  }
  int channel(int shift) =>
      ((((pixel >> shift) & 0xFF) * laid + ((under >> shift) & 0xFF) * below) /
              alpha)
          .round();
  return (channel(24) << 24) |
      (channel(16) << 16) |
      (channel(8) << 8) |
      (alpha * 255).round();
}
