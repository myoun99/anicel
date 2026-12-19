import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/services/brush_stroke_landing.dart';

/// What [dabs] lay over nothing on the engine, piled as a pen's stroke
/// piles them and landed at the stroke's whole opacity (`strokeLandedOn`):
/// each pixel they inked, keyed by where, its alpha a share of one — a
/// byte's steps. On a canvas [side] across from the origin; what falls
/// past it is not laid.
///
/// ↩️The law's tests read a dab's pixels off a CPU walk of its cascade
/// (`forEachBrushPixelCoverage`) till 2026-12-17: a copy of the kernel's
/// formula (dab.wgsl `dab_source`), which the law keeps no copy of, not
/// even as the tests' oracle (rust `kernels/mod.rs`).
Map<(int, int), double> dabsLaidAlone(List<BrushDab> dabs, {int side = 256}) {
  final landed = strokeLandedOn(
    BitmapSurface(
      canvasSize: CanvasSize(width: side, height: side),
      pasteboardReach: PasteboardReach.none,
    ),
    BrushDabSequence(dabs),
  );
  final laid = <(int, int), double>{};
  for (final (:coord, :tile) in landed) {
    final pixels = tile.pixels;
    for (var row = 0; row < tile.size; row += 1) {
      for (var column = 0; column < tile.size; column += 1) {
        final alpha = pixels[(row * tile.size + column) * 4 + 3];
        if (alpha > 0) {
          final at = (coord.x * tile.size + column, coord.y * tile.size + row);
          laid[at] = alpha / 255;
        }
      }
    }
  }
  return laid;
}

/// [dabsLaidAlone] of one dab.
Map<(int, int), double> aDabLaidAlone(BrushDab dab, {int side = 256}) =>
    dabsLaidAlone([dab], side: side);
