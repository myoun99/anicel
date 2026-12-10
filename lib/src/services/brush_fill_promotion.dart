import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_blend_mode.dart';
import '../models/brush_dab.dart';
import '../models/brush_dab_sequence.dart';
import '../models/frame_id.dart';
import '../models/layer_id.dart';
import '../models/tile_coord.dart';
import 'bitmap_surface_brush_commit.dart';
import 'brush_commit_builder.dart';
import 'brush_live_stroke_rasterizer.dart';
import 'selection_clip.dart';

/// The stroke revision a promoted fill's tiles carry: a fill's pieces are
/// blended in one pass, so there is exactly one revision to hand over at
/// commit ([ActiveStrokeOverlayModel.takeTileImageAt] compares it).
const int fillPromotionRevision = 1;

/// 🚨★★★A FILL IS A STROKE OF ITS STAMP PIECES (유저 절대규칙 2026-09-17:
/// 「보이는 중이랑 결과랑 절대로 다르면 안 되」). The result tiles a fill tap
/// will land, made NOW by the commit's own function —
/// [brushCommitResultForBrushDabSequenceOnBitmapSurface] exactly as the
/// commit would call it, each piece cut by the selection where it lands
/// (↩️till 2026-11-14 cut first by the CPU, `clipStampDabToSelection`) —
/// so what the screen shows before the commit IS
/// the commit, byte for byte and at every level (the tiles reach the
/// overlay as its pre-blended result tiles, and the commit installs these
/// very objects through `promotedTiles`, recomputing nothing).
///
/// ↩️It was one dab until 2026-10-09: a fill is cut into pieces on the
/// cel's tile grid — one per run of covered tiles along a tile row
/// (`FillRange.dabsIn`) — which land the same bytes.
///
/// 🪦R23 (2026-08) previewed a fill as ONE stamp image at its landing
/// rect, because blending it into live-raster tiles and re-decoding
/// thousands of them asynchronously stalled an 8K settle frame. That
/// image was reduced by nearest below 100% while the committed tiles are
/// exact box means (the level round), so the preview and the result
/// disagreed until the commit's decodes landed. Result tiles uploaded
/// synchronously (Impeller, every platform since 3.47) cost a tile's
/// upload each — tens of microseconds — and are the same pictures the
/// commit keeps, so nothing is decoded twice and nothing settles.
///
/// Empty when the fill lands nothing: wholly outside the selection, or a
/// no-op on these pixels.
List<PromotedStrokeTile> promoteFillDabs({
  required BitmapSurface surface,
  required List<BrushDab> dabs,
  required BrushBlendMode blendMode,
  required SelectionClip? selection,
  required LayerId layerId,
  required FrameId frameId,
}) {
  final result = brushCommitResultForBrushDabSequenceOnBitmapSurface(
    surface: surface,
    sequence: BrushDabSequence(dabs),
    layerId: layerId,
    frameId: frameId,
    blendMode: blendMode,
    selection: selection,
  );
  if (!result.hasChanges) {
    return const [];
  }
  return _promoted(result.afterSurface, result.dirtyTiles.coords);
}

/// [promoteFillDabs] of ONE piece, [dab], with no wait for the GPU: asked
/// now, over [surface]'s tiles as the engine holds them now, and answered
/// once the GPU has said what each became. [unput] is called where the
/// tiles answered were not put after all: what was made of them is
/// forgotten there.
///
/// 🗣️the-stamp-cursor-rebuilds-on-every-hover-move-Q1 = a (유저
/// 2026-12-10): 「한 프레임 늦게 따라가도 된다 — 앱이 안 멈춤」 — 🔬the stamp's
/// ghost stood the UI's thread 3.5 ms a frame for the GPU on the Surface,
/// laid where the cursor rests (검증/서피스 12-09 21:12).
///
/// ⚠️NOT A SECOND WAY TO THE PIXELS: one stamp at full strength reaches the
/// commit's own function
/// ([brushCommitResultForBrushDabSequenceOnBitmapSurface]) on one of two
/// roads — in its mode where [blendMode] takes the whole stroke, the
/// materialize where it does not — and each has its door with no wait
/// ([stampInItsModeOnceTold], [materializeStampOnceTold]), held to the
/// waited one tile for tile
/// (a_piece_promoted_once_told_is_the_piece_promoted_waited_test.dart).
Future<List<PromotedStrokeTile>> promoteFillDabOnceTold({
  required BitmapSurface surface,
  required BrushDab dab,
  required BrushBlendMode blendMode,
  required SelectionClip? selection,
  required void Function() unput,
}) async {
  final made = blendMode.blendsTheWholeStroke
      ? await stampInItsModeOnceTold(
          surface: surface,
          stroke: BrushDabSequence([dab]),
          blendMode: blendMode,
          selection: selection,
          unput: unput,
        )
      : await materializeStampOnceTold(
          surface: surface,
          dab: dab,
          selection: selection,
          unput: unput,
        );
  if (!made.hasChanges) {
    return const [];
  }
  return _promoted(made.surface, made.dirtyTiles.coords);
}

/// The tiles a promotion left at [coords] of [after], each as the commit
/// installs it.
List<PromotedStrokeTile> _promoted(
  BitmapSurface after,
  Iterable<TileCoord> coords,
) => [
  for (final coord in coords)
    PromotedStrokeTile(
      coord,
      // A coordinate the fill emptied (an erase) has no tile in the
      // result; a blank one says so, and the commit's put drops it again
      // ([BitmapSurface.putMaterializedTiles]).
      after.tileAt(coord) ?? BitmapTile.blank(size: after.tileSize),
      fillPromotionRevision,
    ),
];
