import '../../models/bitmap_surface.dart';
import '../../models/brush_blend_mode.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_edit_canvas_input_settings.dart';
import '../../models/canvas_point.dart';
import '../../services/brush_live_stroke_rasterizer.dart';
import '../../services/brush_stroke_commit_data.dart';
import '../../services/selection_clip.dart';
import 'active_stroke_overlay.dart';
import 'bitmap_tile_image_cache.dart';

/// A STROKE ON ONE CEL — its dabs piled, shown over the cel as it stands,
/// and landed on it — whoever draws them: the hand on the cel's own view
/// ([InteractiveBrushEditCanvasView]), or one on another cel of the same
/// sheet that ran on into this one (`SheetStrokeAcross`).
///
/// ↩️It was the view's own, spread over its stroke, its overlay and its
/// state, while a stroke was one cel's.
final class StrokeOnACel {
  StrokeOnACel({
    required this.celNow,
    required this.overlayNow,
    required this.onLanded,
  });

  /// The cel as it stands.
  final BitmapSurface Function() celNow;

  /// What shows the stroke ([ActiveStrokeOverlayModel]) — asked each time:
  /// a host may name another as the stroke's view is built again.
  final ActiveStrokeOverlayModel Function() overlayNow;

  final void Function(BrushStrokeCommitData stroke) onLanded;

  /// What the stroke is piled in — null before the first one stands, and
  /// from one's landing to the next.
  BrushLiveStrokeRasterizer? get rasterizer => _rasterizer;
  BrushLiveStrokeRasterizer? _rasterizer;

  /// The overlay opened for a stroke in [strokeSettings]' blend, on the cel
  /// as it stands.
  ///
  /// Whatever the overlay still holds belonged to the stroke that just ended
  /// and was handed over at its commit.
  ///
  /// 🪦Until 2026-09-17 this had to KEEP the tiles covering for committed
  /// tiles whose pen-up handoff had missed (the "stand-ins"), because
  /// dropping them put those coordinates back on the painter's stale
  /// fallback — the PRE-stroke tile — and the stroke the user had just
  /// finished vanished in tile-shaped patches until its decodes landed. A
  /// committed tile pictures itself inside the paint now, so nothing is
  /// covering for anything and a reset takes nothing away.
  void open(BrushEditCanvasInputSettings strokeSettings) {
    final overlay = overlayNow()..reset();
    // Overlay stroke configuration AFTER the reset — reset() clears
    // preBlendBase, so setting it earlier silently disabled the whole
    // pre-blend pipeline for real pointer strokes (the R27 #4 ordering
    // bug: every parity test staged the model manually and never caught
    // it). The overlay must display in the stroke's blend mode from the
    // first dab.
    final strokeSurface = celNow();
    overlay
      ..configureTileSize(strokeSurface.tileSize)
      ..erase = strokeSettings.erase
      ..blendMode = strokeSettings.blendMode;
    // R27 #4: EVERY stroke pre-blends its live tiles with the commit's
    // own kernels against the cel as it stands (user rule 07-23: ONE
    // display pipeline for all modes — color included). The GPU never
    // computes a pixel of the stroke composite, so pen-up cannot move a
    // byte in any mode. Revert switch if stroke feel regresses on
    // device: gate this on `blendMode != color` to give plain strokes
    // their classic stroke-only GPU-srcOver overlay back.
    overlay.preBlendBase = strokeSurface;
  }

  /// The stroke stands on the cel as it is with nothing laid yet, cut by
  /// [within]: the live rasterizer made for it, or the last one's cleared.
  void stand(BrushEditCanvasInputSettings settings, {SelectionClip? within}) {
    final surface = celNow();
    final pasteboard = surface.pasteboard;
    var rasterizer = _rasterizer;
    // The stroke grid IS the cel grid (the promotion round's premise: a
    // result tile stands in for the committed tile at its coordinate).
    if (rasterizer == null ||
        rasterizer.pasteboard != pasteboard ||
        rasterizer.tileSize != surface.tileSize) {
      rasterizer?.clear(); // Native tiles return to the engine (R21).
      _rasterizer = rasterizer = BrushLiveStrokeRasterizer(
        pasteboard: pasteboard,
        tileSize: surface.tileSize,
      );
    } else {
      rasterizer.clear();
    }
    // R26 #18: the selection reaches the KERNEL through the rasterizer.
    // Captured once per stroke — it cannot change mid-stroke (the
    // selection layer is not mounted while a painting tool is active).
    rasterizer.selectionClip = within;
    // F-12: and so does the opacity ceiling, by the same route and with
    // the same "captured once per stroke" rule — the dabs carry only their
    // own variation now, so this is the only place the tool's opacity
    // enters the live pixels.
    rasterizer.strokeOpacity = settings.opacity;
    // I-75: a blur stroke rewrites the cel as the stroke finds it — the
    // same cel the overlay pre-blends against ([open]).
    if (settings.blurs) {
      rasterizer.blurOver(surface);
    }
    // A mixing brush reads the same cel under its dabs, on the engine.
    if (settings.shape.picksUpGround) {
      rasterizer.mixOver(surface);
    }
  }

  /// Lays [dabs] as the stroke's next, and shows them — and [ahead] over
  /// them till the next, no part of the stroke
  /// ([BrushLiveStrokeRasterizer.blendFrom]).
  void lay(List<BrushDab> dabs, {List<BrushDab> ahead = const []}) {
    final rasterizer = _rasterizer;
    if (rasterizer == null) {
      return;
    }
    final overlay = overlayNow();
    final from = overlay.dabs.length;
    overlay.dabs.addAll(dabs);
    final region = rasterizer.blendFrom(
      overlay.dabs,
      from: from,
      ahead: ahead,
    );
    if (region != null) {
      overlay.updateRegion(source: rasterizer, region: region);
    }
  }

  /// PROMOTION pen-up: the stroke is ALREADY blended into finished tiles
  /// (that is what has been on screen the whole time), so committing is
  /// installing them — no re-blend of the whole stroke, no second picture.
  ///
  /// The order is what makes it invisible: promote the tiles, hand each
  /// one the overlay image that shows exactly its pixels, commit, then
  /// drop the overlay — all inside this one pointer event, so the very
  /// next frame paints committed tiles that already have their pictures
  /// ([landPromoted]).
  ///
  /// 🪦THE SETTLE WINDOW, 2026-07-08 → 2026-09-17. While the overlay's
  /// pictures were decoded asynchronously, a tile the final flush touched
  /// could not have its picture at pen-up (the revision was written inside
  /// the decode callback, and the flush and the commit ran in one
  /// synchronous handler) — on an ordinary two-segment stroke 12 of 21
  /// promoted coordinates missed. The overlay then had to stay up as a
  /// stand-in until the committed tiles decoded, and every hole in that
  /// cover was a user report: a tile-shaped patch of the line missing for
  /// a frame, showing the pre-stroke pixels the painter's stale fallback
  /// answered with (the stale fallback landed 2026-07-05, the settle pin
  /// 2026-07-08, `ccafbd74` took the pin off this path 2026-07-23 — the
  /// "intermittent, since early July" of the report). The flush pictures
  /// every tile inside the call now, on every engine, so the handoff never
  /// misses and there is nothing to settle.
  ///
  /// [dabs] is the stroke, every one of them laid ([lay]); it blends as
  /// [blendMode], and [end] is where its path went last, for a stroke drawn
  /// along one ([BrushStrokeCommitData.end]).
  void land(
    List<BrushDab> dabs, {
    required BrushBlendMode blendMode,
    CanvasPoint? end,
  }) {
    final rasterizer = _rasterizer;
    final overlay = overlayNow();
    final base = overlay.preBlendBase;
    final erase = overlay.erase;
    _rasterizer = null;
    if (rasterizer == null) {
      return;
    }
    // A mixing brush's dabs lay the colours the engine resolved, as their
    // own from here on: every road that lays them again reads those.
    final sourceDabs = rasterizer.mixedAsResolved(dabs);
    if (base == null) {
      // Without a pre-blend base (a host whose overlay shows the stroke
      // alone) there is nothing to promote, and the stroke's own buffer
      // commits: a bounds-local row-major stroke buffer the commit lays.
      // ↩️It was asked of a host whose overlay grid differed from its
      // surface's too, till 2026-11-14: the stroke, the overlay and the
      // cel are all on the engine's grid, or refused (board
      // `the-off-engine-cpu-commit-lives-only-for-tests`).
      onLanded(
        BrushStrokeCommitData(
          sourceDabs: sourceDabs,
          blendMode: blendMode,
          strokePixels: rasterizer.strokePixelsWithinBounds(),
          strokeBounds: rasterizer.strokeBounds,
          // F-12: the ceiling the live overlay has been drawing THROUGH —
          // the buffer route is exactly where it has not been applied yet.
          strokeOpacity: rasterizer.strokeOpacity,
          end: end,
        ),
      );
      rasterizer.clear();
      overlay.reset();
      return;
    }
    final promoted = rasterizer.promoteStrokeTiles(
      base: base,
      mode: blendMode,
      erase: erase,
      dabs: sourceDabs,
      // What each step put, as shown — handed over where it is the
      // stroke's newest ([ActiveStrokeOverlayModel.landedTiles], which
      // pictures what it still owes first).
      shown: overlay.landedTiles,
    );
    rasterizer.clear();
    landPromoted(
      promoted,
      BrushStrokeCommitData(
        sourceDabs: sourceDabs,
        // BB-1: the stroke's blend rides the payload — captured from the
        // stroke's settings SNAPSHOT, so a tool change can never flip a
        // committed stroke's mode.
        blendMode: blendMode,
        promotedBase: base,
        promotedTiles: [
          for (final entry in promoted) (coord: entry.coord, tile: entry.tile),
        ],
        // F-12: promoted tiles already carry the ceiling (it is folded into
        // the mask the pre-blend runs), and the commit's promotion path
        // installs them untouched.
        // ⚠️The payload carries it ALL THE SAME: every route that does not
        // install these tiles re-derives the stroke from its dabs — the
        // commit when the surface moved under it, and 확정 laying the stroke
        // down on another cel (confirm-button) — and a stroke re-derived
        // without its ceiling lands at full strength.
        strokeOpacity: rasterizer.strokeOpacity,
        end: end,
      ),
    );
  }

  /// 🚨★★★THE ONE LANDING OF PROMOTED TILES — a stroke's at pen-up, a
  /// fill's after its tap frame (`promoteFillDabs`): hand each committed
  /// tile the overlay image that shows exactly its pixels, commit, drop
  /// the overlay — all in this one call, so the very next frame paints
  /// committed tiles that already have their pictures and not one byte on
  /// screen changes.
  ///
  /// The handoff is revision-gated (only an image at the promoted tile's
  /// own revision qualifies; a stale one would be pinned to that tile
  /// forever), and it hands over what a screen that draws pictures asked
  /// the overlay for. A tile no picture was made of gets none here: the
  /// screen that lays tiles asks for none (`EngineStackScreen`), and one
  /// that draws them makes it in the paint that shows the tile
  /// ([BitmapTileImageCache.pictureFor]). ↩️It was pictured on the spot,
  /// from its own bytes, till 2026-11-12: of a tile the engine landed, a
  /// wait for the GPU apiece, inside the pointer's handler
  /// ([ActiveStrokeOverlayModel]). The overlay is dropped in the same
  /// call.
  void landPromoted(
    List<PromotedStrokeTile> promoted,
    BrushStrokeCommitData data,
  ) {
    final overlay = overlayNow();
    for (final entry in promoted) {
      final image = overlay.takeTileImageAt(
        entry.coord,
        revision: entry.revision,
        landing: entry.tile,
      );
      if (image != null) {
        // ★The tile the coordinate SHOWS once this lands — the committed
        // tile, or it with the cel's texts laid over (R9-rest): the overlay
        // has been showing exactly that tile's pixels, so that is the tile
        // its picture belongs to. Handed to the committed tile instead, a
        // picture holding letters would stand for the bare drawing — and go
        // on showing them after the text was moved or deleted.
        BitmapTileImageCache.instance.adoptDecoded(
          overlay.tileShownFor(entry.coord, entry.tile),
          image,
        );
      }
    }
    onLanded(data);
    // Atomic: the overlay's remaining images retire in the same
    // notification that reveals the committed tiles.
    overlay.reset();
  }

  /// Lands [tiles], the result of [dabs] on [base] that the overlay shows,
  /// through the landing a stroke takes at pen-up ([landPromoted]): the
  /// pictures hand over and the commit installs these very tiles.
  void landResult({
    required List<PromotedStrokeTile> tiles,
    required List<BrushDab> dabs,
    required BrushBlendMode blend,
    required BitmapSurface base,
  }) => landPromoted(
    tiles,
    BrushStrokeCommitData.ofResult(
      tiles: tiles,
      dabs: dabs,
      blend: blend,
      base: base,
    ),
  );

  /// Lets the stroke go with nothing of it landed.
  void drop() {
    overlayNow().reset();
    letGoOfItsTiles();
  }

  /// The stroke's tiles go back to the engine: they are native-backed (R21)
  /// and return to its free list through this.
  void letGoOfItsTiles() {
    _rasterizer?.clear();
    _rasterizer = null;
  }
}
