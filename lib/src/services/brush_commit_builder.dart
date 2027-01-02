import 'dart:typed_data';

import '../models/placed_tile.dart';
import '../models/bitmap_surface.dart';
import '../models/brush_blend_mode.dart';
import '../models/dirty_region.dart';
import '../models/dirty_tile_set.dart';
import '../models/brush_commit_result.dart';
import '../models/brush_dab.dart';
import '../models/brush_dab_sequence.dart';
import '../models/cache_invalidation_plan.dart';
import '../models/frame_id.dart';
import '../models/layer_id.dart';
import '../models/tile_coord.dart';
import 'bitmap_surface_brush_commit.dart';
import 'brush_stroke_landing.dart';
import 'brush_commit_cache_invalidation.dart';
import 'brush_stroke_blend.dart';
import 'canvas_selection_paint_clip.dart';
import 'selection_clip.dart';

/// [selection] cuts what lands, where it lands: a stamp under its mask, a
/// stroke's buffer as one ([compositeStrokePixelsOntoBitmapSurface]), a blur
/// by its rasterizer — promoted tiles were cut as they were made.
BrushCommitResult brushCommitResultForBrushDabSequenceOnBitmapSurface({
  required BitmapSurface surface,
  required BrushDabSequence sequence,
  required LayerId layerId,
  required PictureId pictureId,
  Uint8List? prerasterizedStrokePixels,
  DirtyRegion? prerasterizedStrokeBounds,
  BrushBlendMode blendMode = BrushBlendMode.color,
  BitmapSurface? promotedBase,
  List<PlacedTile>? promotedTiles,
  SelectionClip? selection,
}) {
  // PROMOTION fast path: the live overlay already produced the finished
  // tiles — pre-blended against `promotedBase` with these very kernels,
  // and displayed to the user for the whole stroke. If the cel surface is
  // still that object, committing is a tile PUT: the pixels do not move,
  // they are simply installed. The identity check is the gate — anything
  // that touched the surface in between (a concurrent commit, an undo)
  // drops us onto the ordinary route below, which re-derives everything
  // from the dabs.
  if (promotedTiles != null &&
      promotedBase != null &&
      identical(promotedBase, surface)) {
    return _installed(
      promotedTiles,
      on: surface,
      layerId: layerId,
      pictureId: pictureId,
    );
  }
  // Pen-up fast path: when the interactive view already rasterized the
  // stroke incrementally while drawing, commit is a single composite pass
  // of that buffer. A stroke is homogeneous: every dab shares the tool's
  // erase mode.
  var strokePixels = prerasterizedStrokePixels;
  var strokeBounds = prerasterizedStrokeBounds;
  // 🚨★★★A STROKE OF BRUSH DABS LANDS AS THE LIVE OVERLAY LANDED IT
  // (erase-live-and-dab-route-round-apart, 2026-09-28): its dabs pile up on
  // an EMPTY buffer and the buffer composites ONCE. Laying the same dabs on
  // the cel one by one reaches the same sum in exact arithmetic — an erase
  // leaves b·Π(1−s) and source-over associates either way — but rounds to
  // a byte after every dab instead of once, so over paint the two answers
  // part by a level: three eraser dabs at s=0.52 over alpha 95 kept 11
  // where the screen had shown 10. A stroke arrives here without its live
  // buffer only when it is re-derived from its dabs — the commit when the
  // cel moved under the promotion, 확정 laying the last stroke down again —
  // and what it lands must be what the user watched. ↩️Until then only a
  // brush blend, 뒤에 그리기 and a stroke opacity took this route (BB-1,
  // F-12); plain colour and the eraser went dab by dab, on the premise
  // that the overlay ran "the same per-dab math" — true of each dab, not
  // of where the rounding falls.
  //
  // ⚠️A STAMP keeps its own route. No overlay ever draws one — every stamp
  // enters through a programmatic commit: a fill, a pasted or stamped
  // piece, a lift's hole and its landing — one stamp piles up with
  // nothing, and a lift's landing is not a stroke but a PROGRAM (cut the
  // hole, then lay the piece) that means what it says only dab by dab.
  final brushDabs = sequence.firstOrNull?.stamp == null;
  // ...and it piles them up and lays them once by the rasterizer that
  // showed them (`strokeLandedOn` — its ceiling, its selection and its
  // blend, the promotion's own): what a pen-up lays, with nothing read back
  // (card a-rederived-stroke-reads-back-each-tile-and-uploads-a-stamp,
  // 2026-12-09). ↩️Piled on an empty surface by the engine, read back to the
  // CPU a tile at a time, capped there and handed up to be laid again:
  // 🔬7.7 ms for a 300 px stroke this door lays in 2.8 (11-12, the VM).
  //
  // I-75: a stroke that rewrites its cel — a blur's, a mixing brush's —
  // takes this door whatever it carries: it has no stroke buffer for the
  // routes below to composite.
  final rewrites = sequence.firstOrNull?.rewritesTheCel ?? false;
  final rederived = strokePixels == null || strokeBounds == null;
  if (rewrites || brushDabs && rederived) {
    return _installed(
      strokeLandedOn(
        surface,
        sequence,
        selection: selection,
        mode: blendMode,
      ),
      on: surface,
      layerId: layerId,
      pictureId: pictureId,
    );
  }
  // 🚨F-12: a stroke OPACITY needs the whole stroke as one buffer for
  // exactly the reason a brush blend does — it is a ceiling on what the
  // accumulated stroke may reach, and dab-by-dab it is not a ceiling at all
  // (dabs pile up source-over and converge on 1). So it takes the same
  // route BB-1 built, and the two conditions are one condition.
  final needsWholeStroke =
      blendMode.blendsTheWholeStroke ||
      strokeOpacityCoverage(sequence.opacity) < 255;
  // 🚨★★★A RUN OF STAMPS IN SUCH A BLEND LANDS EACH BY ITSELF
  // (a-stamp-drag-undoes-a-stamp-at-a-time, 2026-11-19): a stamp drag lands
  // its whole trail as one landing, and a blend that piles a run into one
  // layer would land the trail as one picture. Each is laid here over what
  // the one before it left, as each landed when it was a step of its own.
  // 🧪Piled, three overlapping half-alpha stamps laid 뒤에 그리기 parted from
  // the same three laid one at a time where they overlap.
  if (!brushDabs &&
      blendMode.blendsTheWholeStroke &&
      sequence.dabs.length > 1) {
    return _eachStampByItself(
      surface,
      sequence,
      (on, stamp) => brushCommitResultForBrushDabSequenceOnBitmapSurface(
        surface: on,
        sequence: BrushDabSequence([stamp], sequence.opacity),
        layerId: layerId,
        pictureId: pictureId,
        blendMode: blendMode,
        selection: selection,
      ),
      (dirtyTiles) => cacheInvalidationPlanForDirtyTiles(
        layerId: layerId,
        pictureId: pictureId,
        dirtyTiles: dirtyTiles,
      ),
    );
  }
  // ...and ONE stamp in such a blend is its own whole buffer — its picture,
  // which the engine lays in the mode ([stampInItsModeOnBitmapSurface]): the
  // other half of the law above, each stamp by itself. ↩️Till 2026-12-04 it
  // was piled on an empty surface below and read back to the CPU to be
  // handed up again (card whole-canvas-pixel-verbs-are-slow-on-a-5000-
  // canvas: 픽셀 아래 붙여넣기 of a 5000² board, 1,600 tile reads, 2.0 s).
  // ⛔Not a stamp under a stroke opacity in plain colour: a run of those
  // piles as one buffer below, and one alone must round as a run does.
  final oneStamp =
      !brushDabs &&
      blendMode.blendsTheWholeStroke &&
      sequence.dabs.length == 1 &&
      (strokePixels == null || strokeBounds == null);
  if (needsWholeStroke && !oneStamp) {
    // BB-1: a brush blend needs the WHOLE stroke as one buffer (the mode
    // must never apply dab-by-dab). Without a live raster (a run of stamps
    // under a stroke opacity — a stroke re-derived from its brush dabs left
    // above), materialize the dabs onto an EMPTY surface first — same
    // kernels, same pixels.
    if (strokePixels == null || strokeBounds == null) {
      // 🚨★★★**THE SAME RASTERIZER THE CLIP PATH USED, and it had to be:
      // this was a second copy of it that had lost the one rule that
      // matters.** Both built the stroke's coverage on an EMPTY surface,
      // and there `dab.erase` erases nothing from nothing — the copy here
      // kept the flag on, so an erase stroke arriving without live pixels
      // rasterized to an all-zero buffer and committed as a no-op. The
      // sibling flips it off and says why (「what is wanted here is the
      // stroke's COVERAGE, which the commit then re-applies as one erase
      // stamp」). Two implementations of one algorithm, and the one
      // without the law was this one. (The clip path went 2026-11-14: a
      // selection cuts on the engine, where the stroke lands.)
      final raster = rasterizeStrokeCoverage(
        dabs: sequence.dabs,
        canvasSize: surface.canvasSize,
        tileSize: surface.tileSize,
      );
      if (raster == null) {
        return BrushCommitResult.noOp(surface: surface);
      }
      strokePixels = raster.pixels;
      strokeBounds = raster.bounds;
    }
  }
  // The CEILING, applied once to the accumulated buffer — the same channel
  // and the same rounding a selection mask uses, because it is the same
  // question ("one factor on the whole stroke") with a constant answer.
  //
  // ⚠️Only on the buffer route. A promoted stroke returned above with its
  // tiles already blended THROUGH this coverage (the live rasterizer folds
  // it into its own mask), and doing it again here would square it.
  if (strokePixels != null && strokeBounds != null) {
    final coverage = strokeCoverageMask(
      pixelCount: strokeBounds.width * strokeBounds.height,
      opacity: sequence.opacity,
    );
    if (coverage != null) {
      strokePixels = Uint8List.fromList(strokePixels);
      applyCoverageToStrokeAlpha(
        pixels: strokePixels,
        mask: coverage,
        pixelCount: coverage.length,
      );
    }
  }
  final materialization = oneStamp
      ? stampInItsModeOnBitmapSurface(
          surface: surface,
          stroke: sequence,
          blendMode: blendMode,
          selection: selection,
        )
      : strokePixels != null && strokeBounds != null
      ? compositeStrokePixelsOntoBitmapSurface(
          surface: surface,
          strokePixels: strokePixels,
          bounds: strokeBounds,
          // The sequence answers both halves itself — reaching through
          // `dabs` to ask `isNotEmpty` and `first` is asking the list for
          // what the object already knows.
          erase: sequence.firstOrNull?.erase ?? false,
          blendMode: blendMode,
          selection: selection,
        )
      : materializeBrushDabSequenceOnBitmapSurface(
          surface: surface,
          sequence: sequence,
          selection: selection,
        );
  final cacheInvalidationPlan = cacheInvalidationPlanForDirtyTiles(
    layerId: layerId,
    pictureId: pictureId,
    dirtyTiles: materialization.dirtyTiles,
  );

  if (!materialization.hasChanges) {
    return BrushCommitResult.noOp(surface: surface);
  }

  return BrushCommitResult.changed(
    beforeSurface: surface,
    afterSurface: materialization.surface,
    dirtyTiles: materialization.dirtyTiles,
    cacheInvalidationPlan: cacheInvalidationPlan,
  );
}

/// [sequence]'s stamps laid one after another by [lay], each over what the
/// one before it left — one commit for the run, its tiles planned by
/// [planFor].
BrushCommitResult _eachStampByItself(
  BitmapSurface surface,
  BrushDabSequence sequence,
  BrushCommitResult Function(BitmapSurface on, BrushDab stamp) lay,
  CacheInvalidationPlan Function(DirtyTileSet dirtyTiles) planFor,
) {
  var landed = surface;
  final touched = <TileCoord>{};
  for (final stamp in sequence.dabs) {
    final one = lay(landed, stamp);
    if (one.hasChanges) {
      landed = one.afterSurface;
      touched.addAll(one.dirtyTiles.coords);
    }
  }
  if (touched.isEmpty) {
    return BrushCommitResult.noOp(surface: surface);
  }
  final dirtyTiles = DirtyTileSet(touched);
  return BrushCommitResult.changed(
    beforeSurface: surface,
    afterSurface: landed,
    dirtyTiles: dirtyTiles,
    cacheInvalidationPlan: planFor(dirtyTiles),
  );
}

/// [tiles], finished against [on], installed as they are — a promotion's,
/// or a blur's laid again.
BrushCommitResult _installed(
  List<PlacedTile> tiles, {
  required BitmapSurface on,
  required LayerId layerId,
  required PictureId pictureId,
}) {
  if (tiles.isEmpty) {
    return BrushCommitResult.noOp(surface: on);
  }
  // ONE set build, not one per tile: `DirtyTileSet` is immutable, so
  // folding coordinates in with a per-coordinate add rebuilt the whole
  // set n times for an n-tile commit. The single-coord form is gone
  // now (see DirtyTileSet.addAll) — this is the shape that survives.
  final dirtyTiles = DirtyTileSet(tiles.map((placed) => placed.coord));
  return BrushCommitResult.changed(
    beforeSurface: on,
    afterSurface: on.putMaterializedTiles(tiles),
    dirtyTiles: dirtyTiles,
    cacheInvalidationPlan: cacheInvalidationPlanForDirtyTiles(
      layerId: layerId,
      pictureId: pictureId,
      dirtyTiles: dirtyTiles,
    ),
  );
}
