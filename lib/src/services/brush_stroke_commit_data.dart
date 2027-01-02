import 'dart:typed_data';

import '../models/placed_tile.dart';
import '../models/bitmap_surface.dart';
import '../models/brush_blend_mode.dart';
import '../models/brush_dab.dart';
import '../models/canvas_point.dart';
import '../models/dirty_region.dart';
import 'brush_live_stroke_rasterizer.dart' show PromotedStrokeTile;
import 'selection_clip.dart';

/// A finished stroke handed from the interactive canvas to the commit route.
///
/// [sourceDabs] remain the durable source of truth. [strokePixels] /
/// [strokeBounds], when present, carry the stroke already rasterized
/// incrementally while drawing (`BrushLiveStrokeRasterizer`, straight-alpha
/// RGBA, BOUNDS-LOCAL: row-major with stride = the bounds width): the
/// commit then composites this buffer over the existing artwork in one
/// pass instead of re-running the per-dab loop, which both removes the
/// pen-up hiccup and guarantees the committed pixels are exactly the
/// pixels that were on screen while drawing.
///
/// [blendMode] (BB-1, R26 #9) is the stroke's BRUSH blend — carried here
/// so a history REDO reproduces the same pixels no matter what the tool
/// state says by then.
/// [promotedTiles] (promotion round) go one step further: the live
/// overlay already blended the stroke into FINISHED tiles — the exact
/// bytes the commit would compute — against [promotedBase]. When the cel
/// surface is still that same object, the commit is a tile PUT: no
/// re-blend, no re-decode, and the images the user watched hand over to
/// the new tiles. If the surface moved underneath (anything committed in
/// between), the commit re-derives the stroke from its dabs — piled up on
/// an empty buffer and composited once, the way the overlay built it — and
/// the promotion is simply ignored: correctness never depends on the fast
/// path.
class BrushStrokeCommitData {
  BrushStrokeCommitData({
    required List<BrushDab> sourceDabs,
    this.strokePixels,
    this.strokeBounds,
    this.blendMode = BrushBlendMode.color,
    this.strokeOpacity = 1,
    this.promotedBase,
    this.promotedTiles,
    this.end,
    this.selection,
  }) : sourceDabs = List<BrushDab>.unmodifiable(sourceDabs);

  /// The commit that makes [tiles] — the result of [dabs] on [base] under
  /// [blend], already worked out — the cel's: a fill's landing, what lands
  /// under a stroke the shape tool lays over its inside, and a fill come
  /// out on another box of a sheet.
  BrushStrokeCommitData.ofResult({
    required Iterable<PromotedStrokeTile> tiles,
    required List<BrushDab> dabs,
    required BrushBlendMode blend,
    required BitmapSurface base,
  }) : this(
         sourceDabs: dabs,
         blendMode: blend,
         promotedBase: base,
         promotedTiles: [
           for (final entry in tiles) (coord: entry.coord, tile: entry.tile),
         ],
       );

  final List<BrushDab> sourceDabs;
  final Uint8List? strokePixels;
  final DirtyRegion? strokeBounds;
  final BrushBlendMode blendMode;

  /// F-12: the stroke's opacity CEILING — carried here for the same reason
  /// [blendMode] is, so a REDO reproduces the same pixels however the tool
  /// has been set since.
  ///
  /// ⚠️A stamp route (the bucket, a shape fill, a pasted piece) leaves this
  /// at 1 and keeps its opacity on its DABS: a stamp lands once and a
  /// fill's pieces share no pixel, so nothing accumulates for a ceiling to
  /// cap.
  final double strokeOpacity;

  /// The cel surface the promoted tiles were blended against.
  final BitmapSurface? promotedBase;

  /// Finished tiles ready to adopt (only the coordinates whose pixels
  /// actually differ from [promotedBase]).
  final List<PlacedTile>? promotedTiles;

  /// Where the stroke's path ended, in its dabs' space — the point the
  /// line from the last stroke starts at (I-119: 「저번에 찍은 마지막 dab?
  /// 점 부터」). Null for a mark that was not drawn along a path: a fill, a
  /// stamp, a shape's area.
  ///
  /// ⚠️The path's own end, not the last dab's centre: a symmetry guide's
  /// copies are among [sourceDabs], and the last of them may be a mirror's.
  final CanvasPoint? end;

  /// The selection the commit cuts it by where it lands
  /// (`brushCommitResultForBrushDabSequenceOnBitmapSurface`) — on whichever
  /// cel that is, 확정 laying it down again included; null where nothing
  /// cuts it. [promotedTiles] were cut as they were made and are installed
  /// as they are while their base stands; what is re-derived is cut by this.
  ///
  /// ↩️Till 2026-11-14 the funnel cut it on the CPU before it came here
  /// (`clipStrokeCommitToSelection`): a mask and a copy of each stamp's
  /// picture, and of a stroke's buffer, at every commit under a selection.
  final SelectionClip? selection;

  // 🚨THE TWO COPIES OF THIS STROKE ARE HERE, BESIDE ITS FIELDS — a field
  // added above goes into both. ↩️The slot 확정 lays from copied it field
  // by field where it held it and left [selection] behind: a stamp pressed
  // through a feathered marquee was laid down whole (2026-11-14, 관제).

  /// This stroke landing through [clip] (`clipStrokeCommitToSelection`).
  BrushStrokeCommitData through(SelectionClip clip) => BrushStrokeCommitData(
    sourceDabs: sourceDabs,
    strokePixels: strokePixels,
    strokeBounds: strokeBounds,
    blendMode: blendMode,
    strokeOpacity: strokeOpacity,
    promotedBase: promotedBase,
    promotedTiles: promotedTiles,
    end: end,
    selection: clip,
  );

  /// This stroke without its promotion — what 확정 holds (`LastStrokeSlot`):
  /// those tiles were blended against the cel it landed on.
  BrushStrokeCommitData withoutPromotion() => BrushStrokeCommitData(
    sourceDabs: sourceDabs,
    strokePixels: strokePixels,
    strokeBounds: strokeBounds,
    blendMode: blendMode,
    strokeOpacity: strokeOpacity,
    end: end,
    selection: selection,
  );
}
