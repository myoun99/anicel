import 'dart:async' show Timer, unawaited;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/argb_channels.dart';
import '../core/floor_math.dart';
import '../core/rgba_premultiply.dart';
import '../core/sync_image_upload.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_blend_mode.dart';
import '../models/brush_dab.dart';
import '../models/brush_edit_canvas_input_settings.dart';
import '../models/brush_tip_mask.dart';
import '../models/brush_tip_shape.dart';
import '../models/brush_texture_mode.dart';
import '../models/dirty_region.dart';
import '../models/pasteboard_bounds.dart';
import '../models/tile_coord.dart';
import '../native/app_gpu_engine.dart';
import '../native/engine_strokes.dart';
import '../native/engine_tile_ledger.dart';
import 'brush_blur_picture.dart';
import 'brush_dab_dirty_region.dart';
import 'brush_dab_kernel.dart';
import 'brush_dab_tip_geometry.dart';
import 'round_tip_profile.dart' show roundTipReachPastRim;
import 'selection_clip.dart';
import 'brush_stroke_blend.dart'
    show engineBlendModeOf, paperModeNativeId, separableBlendModeNativeId;

/// A pre-blended overlay tile — the bytes the door ([pictureOf]) turns
/// into the coordinate's picture — and the stroke [revision] they were
/// blended at (pen-up hands the picture of a matching revision straight to
/// the adopted tile — a stale one would pin wrong pixels forever, so the
/// number travels with it).
///
/// Reads STRAIGHT from the result as it stands (the door's Skia road), and
/// PREMULTIPLIED from a premultiply made only when asked (the door's
/// Impeller road). Either way the engine's form is made once and the other
/// never.
class PreBlendedOverlayTile implements PictureBytes {
  /// A result the engine laid: [landed], its tile, the bytes read from it
  /// only where a caller on the CPU asks.
  PreBlendedOverlayTile._landed(this.landed, this.size, this.revision);

  /// The tile the engine laid this result in.
  final BitmapTile landed;
  final int size;
  final int revision;

  @override
  int get width => size;

  @override
  int get height => size;

  @override
  T readStraight<T>(T Function(Uint8List straight) use) =>
      landed.readPixels((_, straight) => use(straight));

  @override
  T readPremultiplied<T>(T Function(Uint8List premultiplied) use) =>
      landed.readPixels((_, straight) => use(premultipliedRgbaCopy(straight)));
}

/// A finished stroke tile handed to the cel surface, with the stroke
/// [revision] its pixels represent.
class PromotedStrokeTile {
  PromotedStrokeTile(this.coord, this.tile, this.revision);

  /// WHERE this tile goes. It is the map key the commit will store it
  /// under, carried beside the tile instead of read back off it — the
  /// coordinate is a fact about the SURFACE, not about the pixels.
  final TileCoord coord;

  final BitmapTile tile;
  final int revision;
}

/// Read access to the in-progress stroke's straight-alpha pixels — what
/// the live overlay snapshots its tile images from.
abstract interface class ActiveStrokePixelSource {
  /// The wall the stroke stops at — its cel's ([BitmapSurface.pasteboard]).
  PasteboardWall get pasteboard;

  /// Copies [count] straight-alpha RGBA pixels starting at canvas (x, y)
  /// into [target] at [targetOffset]. Unpainted pixels read as transparent
  /// zeros.
  void copyRow(int x, int y, int count, Uint8List target, int targetOffset);
}

/// The in-progress stroke, piled on the engine ([GpuStroke]) a tile at a
/// time as it reaches them, and laid over the cel by the very call that
/// lands it at pen-up — what the user watched is what lands (유저 09-17
/// 「보이는 중이랑 결과랑 절대로 다르면 안 되」). A cel off the engine's
/// grid is refused ([drawnByTheEngineAlone]).
///
/// Its tiles are sparse so the cost of a stroke scales with the region it
/// actually paints, never with the canvas: the old canvas-sized buffer
/// made big logical surfaces (the timesheet ink planes at high resolution)
/// pay tens/hundreds of MB per stroke.
///
/// ↩️Till 2026-11-14 a grid off the engine's ran the commit's own Dart
/// kernels here, byte for byte the commit's (board
/// `the-off-engine-cpu-commit-lives-only-for-tests`): asked by tests alone.
class BrushLiveStrokeRasterizer implements ActiveStrokePixelSource {
  BrushLiveStrokeRasterizer({
    required this.pasteboard,
    this.tileSize = defaultTileSize,
  }) {
    drawnByTheEngineAlone(tileSize);
  }

  /// Edge length of a sparse stroke tile in canvas pixels when the caller
  /// states none — the committed surface's own default.
  static const int defaultTileSize = defaultCelTileSize;

  /// Test seam: how many piles have gone to the engine ([_pileOnEngine]) —
  /// what a frame of a stroke costs there is one, however many dabs it
  /// made (F-642).
  @visibleForTesting
  static int debugPiles = 0;

  /// Edge length of a sparse stroke tile in canvas pixels.
  ///
  /// PROMOTION round: the interactive view sets this to the CEL surface's
  /// tile size, so a stroke tile, its pre-blended result tile and the
  /// committed tile at the same coordinate are ONE grid — the display
  /// replaces per coordinate (no clips, no isolation layer) and pen-up
  /// ADOPTS the result buffers as the committed tiles outright. (The old
  /// fixed 128 bounded the per-move upload a little tighter, but forced
  /// quadrant bookkeeping everywhere the two grids met.)
  final int tileSize;

  @override
  final PasteboardWall pasteboard;

  /// The stroke's straight-alpha RGBA tiles as the engine reads them back,
  /// keyed by `tileY * tilesPerRow + tileX` ([_viewsFromEngine]): for what
  /// reads the stroke on the CPU ([copyRow]).
  ///
  /// ↩️R21, till 2026-11-12: with the C engine loaded these were its
  /// buffers and a call's dabs went through its kernel — a 1000px dab is
  /// ~1M pixels, and this loop was the reported big-brush stall on the UI
  /// thread. Till 2026-11-14 a grid off the engine's piled them here, in
  /// the Dart kernel (`blendDabTilesDart`), with a 16-bit plane and a
  /// second tip's beside each.
  final Map<int, Uint8List> _tiles = <int, Uint8List>{};

  /// The stroke on the engine: a blur's rubbing its picture where another
  /// piles its dabs. Null till its first dab.
  GpuStroke? _engineStroke;

  /// The dabs a [blendFrom] call lays, piled together when it ends.
  final List<GpuDab> _engineDabs = [];

  /// Of a blur ([BrushDab.blurs]), the call's dabs in their stead, rubbed
  /// together when it ends.
  final List<GpuRub> _engineRubs = [];

  /// The stroke's paper and second tip, which every dab of it shares: a pile
  /// that lays none reads them all the same, where it takes one back.
  BrushDabPlan? _engineDabsOf;

  /// The dabs the last call showed ahead ([blendFrom]), as it laid them.
  List<BrushDabPlan> _ahead = [];

  /// Each tile the stroke reached, per linear key — the promotion pass
  /// walks the touched tiles and needs their coordinates back. Its keys ARE
  /// the touched set, a paint stroke's (a tile made) and a blur's
  /// ([_touch]) alike ([_reach]).
  final Map<int, _Reached> _reached = <int, _Reached>{};

  /// R28 selection: strokes land only inside this region. Set before the
  /// first dab and never changed mid-stroke — the selection layer is not
  /// even mounted while a painting tool is active.
  ///
  /// The mask reaches the KERNEL (it scales the accumulated stroke's
  /// alpha), so the pre-blended result equals the base wherever the
  /// selection excludes it — which is what lets the overlay keep
  /// replacing whole coordinates instead of falling back to a clip: the
  /// engine's stroke lands under [SelectionClip.maskOnEngine].
  SelectionClip? selectionClip;

  /// 🚨★F-12 — the stroke's opacity CEILING, in the same channel and by the
  /// same route as the selection above, because it is the same kind of
  /// thing: **a mask with no shape.**
  ///
  /// Opacity could not ride the dabs. Dabs accumulated source-over, so a
  /// per-dab factor was not a ceiling — overlap it enough and any factor
  /// below 1 still converged on opaque, which is the report (「불투명도
  /// 낮춰도 dab 겹치면 100%까지 진해진다」). It has to scale the ACCUMULATED
  /// stroke, once, which is precisely what this mask already does.
  ///
  /// ⚠️Since F-205 a dab's own opacity IS a ceiling (`GpuDab.opacity`: it
  /// settles there), and a constant one settles exactly where this mask
  /// puts the stroke — in exact arithmetic. The slider stays HERE all the
  /// same: one scale of the finished stroke rounds once, the dab route
  /// rounds at every dab, and moving it would shift every stroke under
  /// 100% by a level.
  ///
  /// Folding it in here rather than adding a scalar to the dab kernel is
  /// what kept the kernel's transcriptions parity-pinned for free: none
  /// learnt a new input. Like the region it is set before the first dab and
  /// never changes mid-stroke, which is what lets one mask serve the
  /// stroke's whole life.
  double strokeOpacity = 1;

  /// I-75: the cel a stroke REWRITES ([BrushDab.rewritesTheCel]) — a blur's,
  /// a mixing brush's — set by [rewrites] before the first dab, as
  /// [selectionClip] is; null for a stroke whose ink lies over its cel. The
  /// engine rubs, or moves, the stroke's picture, made of this cel's tiles
  /// where it first meets them ([_rubOnEngine], [_pileOnEngine]).
  ///
  /// Such a stroke keeps no stroke tiles: its result at a coordinate is the
  /// picture's, capped by the same mask a paint stroke's is, and everything
  /// downstream — the display's tiles, their revisions, the promotion at
  /// pen-up — is this rasterizer's as it is for paint.
  BitmapSurface? _rewritten;

  /// Whether it rubs that picture, as a blur's does — each call's rubs, and
  /// one that only takes back what the last showed ahead — or piles on it.
  bool _rubs = false;

  /// Makes this stroke one that rewrites [base], the cel as it finds it.
  void rewrites(BitmapSurface base) {
    assert(
      base.tileSize == tileSize,
      'a stroke rewrites the cel on the cel grid, which is the stroke grid',
    );
    _rewritten = base;
  }

  /// The steps the call's dabs named that no pile has run, in their
  /// order ([BrushDab.mix]).
  final List<GpuMixStep> _mixSteps = [];

  /// How many of the stroke's steps have been handed to the engine.
  int _mixStepsTaken = 0;

  /// [dabs] — this stroke's, as they were laid — each laying the colour
  /// the engine resolved for its mixing step as its own
  /// ([BrushDab.mixedAs]); a copy of them where none names one. Reads the
  /// steps' colours back: the caller waits for all the GPU was handed —
  /// as pen-up does already, for the landing it compares.
  List<BrushDab> mixedAsResolved(List<BrushDab> dabs) {
    final stroke = _engineStroke;
    if (stroke == null || _mixStepsTaken == 0) {
      return List.of(dabs);
    }
    final colours = stroke.mixed(_mixStepsTaken);
    return [
      for (final dab in dabs)
        switch (dab.mix) {
          null => dab,
          final mix => dab.mixedAs(colours[mix.step]),
        },
    ];
  }

  /// [mix]'s step, handed to the engine with the call's pile where none
  /// before it has been: a step's dabs — its own and a symmetry's
  /// copies — come in its order, and every one runs, whether its dabs
  /// lay anything or not: the reservoir is a chain.
  void _takeStep(BrushDabMix? mix) {
    if (mix == null || mix.step < _mixStepsTaken) {
      return;
    }
    assert(mix.step == _mixStepsTaken, 'a mixing step was skipped');
    _mixSteps.add(
      GpuMixStep(
        centreX: mix.center.x,
        centreY: mix.center.y,
        radius: mix.radius,
        colour:
            argbRed(mix.color) |
            argbGreen(mix.color) << 8 |
            argbBlue(mix.color) << 16 |
            argbAlpha(mix.color) << 24,
        paint: mix.paint,
        pull: mix.pull,
        density: mix.density,
      ),
    );
    _mixStepsTaken += 1;
  }

  /// How many times a dab has touched each tile: the revision a tile shown
  /// at a coordinate carries, which pen-up matches to hand the screen's
  /// picture to the committed tile. (Conservative: a dab that writes no
  /// pixel still bumps, and a picture of the tile not put ([_unput]).)
  ///
  /// ↩️Till 2026-11-14 it also told a resident Dart result (`_results`,
  /// under `residentResultByteBudget` — the memory allowance's
  /// `liveStroke` line) whether it had to blend again: off the engine's
  /// grid alone, where that route is gone.
  final Map<int, int> _tileRevisions = <int, int>{};

  // The linear key grid spans the PASTEBOARD (strokes reach the wall, not
  // the canvas edge), offset so keys stay non-negative.
  late final TileRange _wallTiles = pasteboard.tileRange(tileSize);
  late final int _tileXMin = _wallTiles.firstX;
  late final int _tileYMin = _wallTiles.firstY;
  late final int _tilesPerRow = _wallTiles.lastX + 1 - _tileXMin;

  int _tileKey(int tileX, int tileY) =>
      (tileY - _tileYMin) * _tilesPerRow + (tileX - _tileXMin);

  DirtyRegion? _strokeBounds;
  int _blendedDabCount = 0;

  /// Whether the engine told that a step of this stroke's was not put
  /// ([_unput]): pen-up then lands what is left of it waiting, so a stroke
  /// the engine refuses fails there, aloud ([promoteStrokeTiles]).
  bool _aStepWasNotPut = false;

  /// Union of every blended dab's dirty region, or `null` when nothing has
  /// been painted yet.
  DirtyRegion? get strokeBounds => _strokeBounds;

  /// Number of allocated stroke tiles (test/debug oracle for sparseness).
  int get allocatedTileCount => _reached.length;

  /// Drops the stroke's tiles so the rasterizer can host the next stroke
  /// (the engine's stroke goes back to be piled on again).
  void clear() {
    final stroke = _engineStroke;
    if (stroke != null) {
      EngineStrokes.giveBack(stroke);
      _engineStroke = null;
    }
    _engineDabs.clear();
    _engineRubs.clear();
    _engineDabsOf = null;
    _ahead = [];
    _viewsAt = null;
    _tiles.clear();
    _reached.clear();
    _tileRevisions.clear();
    _rewritten = null;
    _rubs = false;
    _mixSteps.clear();
    _mixStepsTaken = 0;
    _strokeBounds = null;
    _blendedDabCount = 0;
    _aStepWasNotPut = false;
  }

  /// Pre-blends the stroke tile at ([tileX], [tileY]) against [base] and
  /// returns it for display: the engine lays it as pen-up lands it
  /// ([_landedOnEngine]).
  ///
  /// Null when the tile is untouched (nothing to show there: the base
  /// tile the painter already draws IS the result).
  PreBlendedOverlayTile? preBlendedOverlayTile({
    required int tileX,
    required int tileY,
    required BitmapSurface base,
    required BrushBlendMode mode,
    required bool erase,
  }) {
    return preBlendedOverlayTiles(
      coords: [TileCoord(x: tileX, y: tileY)],
      base: base,
      mode: mode,
      erase: erase,
    )[0];
  }

  /// The pre-blend of every [coords] tile at once — the frame's shape: a
  /// pointer move touches a whole neighbourhood of tiles.
  ///
  /// Entries are null where the tile has nothing to show: untouched by
  /// the stroke, one the selection takes none of, or one an eraser crosses
  /// where [base] holds no ink it meets ([_lands]).
  List<PreBlendedOverlayTile?> preBlendedOverlayTiles({
    required List<TileCoord> coords,
    required BitmapSurface base,
    required BrushBlendMode mode,
    required bool erase,
  }) {
    if (_engineStroke == null) {
      return List.filled(coords.length, null);
    }
    return _landedOnEngine(coords, base, mode, erase);
  }

  /// The results at [coords] on the engine: a coordinate the stroke lays
  /// nothing at ([_lands]) has none.
  List<PreBlendedOverlayTile?> _landedOnEngine(
    List<TileCoord> coords,
    BitmapSurface base,
    BrushBlendMode mode,
    bool erase,
  ) {
    final results = List<PreBlendedOverlayTile?>.filled(coords.length, null);
    final laid = engineBlendModeOf(mode, erase: erase);
    final slots = [
      for (var slot = 0; slot < coords.length; slot += 1)
        if (_lands(coords[slot], base, laid)) slot,
    ];
    final landed = _landOnEngine(
      _asksOf([for (final slot in slots) coords[slot]], base),
      laid,
      compared: false,
    );
    for (var at = 0; at < slots.length; at += 1) {
      final coord = coords[slots[at]];
      // A tile the landing left empty is the stroke's nothing, shown as one.
      results[slots[at]] = PreBlendedOverlayTile._landed(
        landed[at].tile ?? BitmapTile.blank(size: tileSize),
        tileSize,
        _tileRevisions[_tileKey(coord.x, coord.y)] ?? 0,
      );
    }
    return results;
  }

  /// Whether the stroke, [laid] over [base], lays anything at [coord]: a
  /// coordinate it reached and the selection may take — and, of an eraser,
  /// one where it meets ink [base] may hold ([_Reached.meetsInkOf]).
  ///
  /// 🗣️F-666 (유저 2026-12-08 「지우개로 아무것도 없는곳 지워도 초록띠
  /// 사라졋다 다시차는거보니 다시 굽는거같은데 바뀐게 없으면?」, 관제 the
  /// same day ①): an eraser adds no ink (🗣️F-482), so where the cel holds
  /// no ink it reaches it leaves the cel as it was — answered here, before
  /// the engine is asked, for the screen under the pen and for pen-up
  /// alike. ↩️Till then pen-up handed the engine's tile there over as a
  /// change, and a stroke that erased nothing marked the cel edited: the
  /// active cut baked again, an undo step stood, the redo line went.
  bool _lands(TileCoord coord, BitmapSurface base, int laid) {
    final reached = _reached[_tileKey(coord.x, coord.y)];
    if (reached == null) {
      return false;
    }
    if (laid == GpuBlend.erase && !reached.meetsInkOf(base.tileAt(coord))) {
      return false;
    }
    final clip = selectionClip;
    return clip == null || clip.mayCover(_regionOf(coord));
  }

  DirtyRegion _regionOf(TileCoord coord) => DirtyRegion(
    left: coord.x * tileSize,
    top: coord.y * tileSize,
    rightExclusive: (coord.x + 1) * tileSize,
    bottomExclusive: (coord.y + 1) * tileSize,
  );

  /// [coords] as a landing asks for them: each over [base]'s tile there.
  static List<TileAsk> _asksOf(List<TileCoord> coords, BitmapSurface base) => [
    for (final coord in coords)
      (column: coord.x, row: coord.y, under: base.tileAt(coord)),
  ];

  /// What the stroke makes of [asks], each over the tile it names: its
  /// dabs laid at the slider's ceiling in the stroke's mode, under the
  /// selection — [again] how, where the landing can be made once more.
  List<LandedTile> _landOnEngine(
    List<TileAsk> asks,
    int mode, {
    required bool compared,
    LandsAgain? again,
  }) {
    if (asks.isEmpty) {
      return const [];
    }
    final stroke = _engineStroke!;
    final ledger = EngineTileLedger.instance;
    var landed = const <LandedTile>[];
    void unput() {
      _unput(asks);
      ledger.notPut([for (final one in landed) ?one.tile]);
    }

    return landed = ledger.land(
      asks,
      ofTheHand: true,
      // A stroke on its way waits for no turn of the engine's: its frame
      // waits for nothing (`GpuStroke.landOnItsWay`, one that rewrites its
      // cel's `GpuStroke.landPictureOnItsWay`) — nor does what pen-up lands
      // of it
      // ([promoteStrokeTiles]). One made again compares, which waits for
      // the GPU ([StrokeLandsAgain]).
      by: _rewritten == null
          ? _landsLaid(stroke, mode, compared: compared, unput: unput)
          : _landsRewritten(stroke, mode, compared: compared, unput: unput),
      tellsInk: compared,
      again: again,
    );
  }

  /// The stroke's ceiling, as the engine takes it: ★F-12 — it scales the
  /// ACCUMULATED stroke, once.
  int get _ceiling => (strokeOpacity * 65535).round();

  /// How [_landOnEngine] lands a stroke that lays its dabs.
  LandedBy _landsLaid(
    GpuStroke stroke,
    int mode, {
    required bool compared,
    required void Function() unput,
  }) {
    final opacity = _ceiling;
    final mask = _selectionMask();
    return (pool, cel, asked) => compared
        ? stroke.land(
            appGpuComposite,
            pool,
            cel,
            asked,
            opacity: opacity,
            mode: mode,
            mask: mask,
            compared: true,
          )
        : stroke.landOnItsWay(
            appGpuComposite,
            pool,
            cel,
            asked,
            opacity: opacity,
            mode: mode,
            mask: mask,
            unput: unput,
          );
  }

  /// How [_landOnEngine] lands a stroke that rewrote its cel: a mixing
  /// brush's ink in the stroke's mode, a blur's picture in none.
  LandedBy _landsRewritten(
    GpuStroke stroke,
    int mode, {
    required bool compared,
    required void Function() unput,
  }) {
    final opacity = _ceiling;
    final mask = _selectionMask();
    return (pool, cel, asked) => compared
        ? stroke.landPicture(
            EngineStrokes.blurs,
            appGpuComposite,
            pool,
            cel,
            asked,
            opacity: opacity,
            mode: mode,
            mask: mask,
            compared: true,
          )
        : stroke.landPictureOnItsWay(
            EngineStrokes.blurs,
            appGpuComposite,
            pool,
            cel,
            asked,
            opacity: opacity,
            mode: mode,
            mask: mask,
            unput: unput,
          );
  }

  /// What a landing on its way did not put ([GpuStroke.landOnItsWay]):
  /// each tile [asked] forgotten as shown — at a revision past the one its
  /// picture carries, which pen-up then hands to no committed tile — and
  /// landed again where a dab next moves it, as the letters' plate not put
  /// is made again (`EngineLetters._plateOf`). One pen-up handed over
  /// already the ledger makes again ([EngineTileLedger.notPut]). Why it was
  /// not is the engine's to tell, by the next done (`Pool::lands_unwaited`).
  void _unput(List<TileAsk> asked) {
    _aStepWasNotPut = true;
    for (final (:column, :row, under: _) in asked) {
      final key = _tileKey(column, row);
      // A stroke cleared since holds no revision to move past.
      final revision = _tileRevisions[key];
      if (revision != null) {
        _tileRevisions[key] = revision + 1;
      }
    }
  }

  /// The selection's mask over every pixel it can select, made on the
  /// engine once for the clip and kept with it
  /// ([SelectionClip.maskOnEngine]); null with no selection. ↩️Till
  /// 2026-11-13 the CPU made the bytes over the tiles of each landing
  /// (`SelectionClip.maskFor`) and handed them up — at every move of a
  /// stroke under a selection.
  GpuMask? _selectionMask() => selectionClip?.maskOnEngine();

  /// Whether what the brush in hand reads goes on the engine once the hand
  /// rests from picking it ([readyTheReadsOf]): a launch's word,
  /// before its first frame (`main`). False where no launch said so — a
  /// test's arms no timer, which a widget test's clock would not end of its
  /// own accord.
  static bool readsAtRest = false;

  static Timer? _readsRest;

  /// The brush in hand changed — [brush] reads it as it stands: its paper
  /// and its tips go on the engine ahead of its first dab ([EngineStrokes.placeAhead])
  /// once the hand has rested from it [EngineTileLedger.rest]. A slider
  /// dragged bakes a paper at each value it passes
  /// (`brushTipMaskWithCachedLevels`); the one it rests on is drawn with.
  ///
  /// ↩️The tip went with its first dab till 2026-12-27, when it was 256 a
  /// side at most. 🔬A first pile on the RTX 4080 with a tip of 1024 a side:
  /// 22 ms read as its texels, 6 to 9 through its summed table; of 256, 1.6
  /// (card a-big-tip-picture-is-kept-at-256-and-lays-blurred-at-its-own-
  /// size).
  static void readyTheReadsOf(BrushEditCanvasInputSettings Function() brush) {
    if (!readsAtRest) {
      return;
    }
    _readsRest?.cancel();
    _readsRest = Timer(EngineTileLedger.rest, () {
      final settings = brush();
      final paper = settings.textureMask;
      EngineStrokes.placeAhead([
        if (paper != null) _paperOf(paper),
        for (final tip in settings.tips) ..._tipReadsOf(settings, tip),
      ], blurs: settings.blurs);
    });
  }

  /// [tip] as the dabs of [settings] read it: at its full size, and at those
  /// a lighter hand takes it to — under its picture's own, read through a box
  /// at every step (`brushTipGeometry`), and the one read down.
  static Set<GpuDabTexture> _tipReadsOf(
    BrushEditCanvasInputSettings settings,
    BrushTipMask tip,
  ) {
    final (own, least) = (tip.size.toDouble(), tip.least.size.toDouble());
    final reads = <GpuDabTexture>{};
    for (final size in [
      settings.size,
      if (settings.size > own && own > least) (own + least) / 2,
      if (settings.size > least) least,
    ]) {
      final read = brushTipGeometry((
        size: size,
        hardness: settings.hardness,
        falloff: settings.shape.falloff,
        roundness: settings.roundness,
        angleDegrees: settings.angleDegrees,
        tipShape: BrushTipShape.round,
        tipMask: tip,
        edge: settings.antiAlias.edge,
        threshold: false,
      ));
      reads.add(_tipTextureOf(read.tipMask!, read));
    }
    return reads;
  }

  /// [mask] as [tip]'s step reads it: through its box, or its texels alone.
  static GpuDabTexture _tipTextureOf(
    BrushTipMask mask,
    BrushDabTipGeometry tip,
  ) => tip.boxAcross > 0.0 ? _summedOf(mask) : _textureOf(mask);

  /// [mask] as the engine reads a bitmap tip: once per mask.
  static GpuDabTexture _textureOf(BrushTipMask mask) =>
      _textures[mask] ??= GpuDabTexture(mask.alpha, mask.size, mask.size);
  static final Expando<GpuDabTexture> _textures = Expando('dab textures');

  /// [mask] as the engine tiles a paper — its picture, with none of what
  /// squared it: once per mask.
  static GpuDabTexture _paperOf(BrushTipMask mask) => _papers[mask] ??=
      GpuDabTexture(mask.picture, mask.width, mask.height);
  static final Expando<GpuDabTexture> _papers = Expando('dab papers');

  /// [mask] as the summed table a dab reads it by under its step's box
  /// (dab.wgsl `dab_tip_boxed`): once per mask, whatever the box.
  static GpuDabTexture _summedOf(BrushTipMask mask) =>
      _summed[mask] ??= GpuDabTexture.summed(mask.alpha, mask.size);
  static final Expando<GpuDabTexture> _summed = Expando('summed dab tips');

  /// [plan] as the engine piles it — laying the colour of [mixStep] where
  /// it names one.
  GpuDab _gpuDabOf(BrushDabPlan plan, {int? mixStep}) {
    final tip = plan.tip;
    final profile = tip.profile;
    final mask = tip.tipMask;
    return GpuDab(
      centreX: plan.centerX,
      centreY: plan.centerY,
      left: plan.left,
      top: plan.top,
      right: plan.rightExclusive,
      bottom: plan.bottomExclusive,
      colour:
          plan.sourceR |
          plan.sourceG << 8 |
          plan.sourceB << 16 |
          (plan.sourceAlphaNorm * 255).round() << 24,
      opacity: plan.dabOpacity,
      flow: plan.dabFlow,
      contrast: plan.aaContrast,
      threshold: plan.aaThreshold,
      edgeHeld: plan.edgeHeld,
      erase: plan.erase,
      second: plan.second,
      keepsDarkest: plan.keepsDarkest,
      opens: plan.opens,
      round: profile == null
          ? null
          : (
              coverage: profile.coverage,
              pile: profile.pile,
              scale: profile.scale,
              reach: tip.reach,
              inner: profile.inner,
              rim: tip.reach - roundTipReachPastRim,
              wide: tip.ramp,
              rowLength: profile.rowLength,
            ),
      tip: mask == null ? null : _tipTextureOf(mask, tip),
      across: tip.boxAcross,
      down: tip.boxDown,
      radius: tip.radius,
      cos: tip.tipCos,
      sin: tip.tipSin,
      roundness: 1.0 / tip.inverseRoundness,
      evening: plan.evening,
      density: plan.textureMask == null ? null : plan.textureDensity,
      mixStep: mixStep,
      sweep: switch (plan.sweep) {
        null => null,
        final sweep => (
          backX: sweep.backX,
          backY: sweep.backY,
          startSize: sweep.startSize,
          stamps: plan.stamps,
        ),
      },
    );
  }

  /// The call's dabs on the engine, together: before anything reads the
  /// tiles they touched. Of them the first [kept] stay, and of their steps
  /// the first [keptSteps]; the last call's that did not go, [takesBack]
  /// where it had any.
  void _pileOnEngine({
    required int kept,
    required int keptSteps,
    required bool takesBack,
  }) {
    if (_engineDabs.isEmpty &&
        _engineRubs.isEmpty &&
        _mixSteps.isEmpty &&
        !takesBack) {
      return;
    }
    debugPiles += 1;
    final first = _engineDabsOf;
    final mask = first?.textureMask;
    final paper = mask == null ? null : _paperOf(mask);
    final stroke = _engineStroke ??= EngineStrokes.take();
    final rewritten = _rewritten;
    if (_rubs) {
      _rubOnEngine(stroke, rewritten!, first!, paper, kept: kept);
    } else {
      final ledger = EngineTileLedger.instance;
      ledger.held((hold) {
        final dual = first?.dual;
        stroke.pile(
          _engineDabs,
          kept: kept,
          paper: paper,
          paperScale: first?.textureScale ?? 1,
          paperMode: paperModeNativeId(
            first?.textureMode ?? BrushTextureMode.multiply,
          ),
          paperOver: first != null && first.textureOnStroke
              ? first.textureDensity
              : null,
          secondMode: dual == null
              ? null
              : separableBlendModeNativeId(dual.compositeMode),
          secondDensity: dual?.density ?? 1,
          mixing: rewritten == null
              ? null
              : (
                  blurs: EngineStrokes.blurs,
                  composite: appGpuComposite,
                  pool: ledger.pool,
                  steps: _mixSteps,
                  kept: keptSteps,
                  first: _mixStepsTaken - _mixSteps.length,
                  under: (ground) => hold.slotsOfThose(
                    EngineTileLedger.landedCel,
                    [
                      for (final (:column, :row) in ground)
                        rewritten.tileAt(TileCoord(x: column, y: row)),
                    ],
                  ),
                ),
        );
      });
    }
    // The chain goes on from the last step that stays.
    _mixStepsTaken -= _mixSteps.length - keptSteps;
    _engineDabs.clear();
    _engineRubs.clear();
    _mixSteps.clear();
  }

  /// The call's blur dabs — [first] the first of them — rubbed into
  /// [stroke]'s picture, made of [base]'s tiles where they first read it.
  void _rubOnEngine(
    GpuStroke stroke,
    BitmapSurface base,
    BrushDabPlan first,
    GpuDabTexture? paper, {
    required int kept,
  }) {
    final ledger = EngineTileLedger.instance;
    ledger.held(
      (hold) => stroke.rub(
        EngineStrokes.blurs,
        appGpuComposite,
        ledger.pool,
        _engineRubs,
        kept: kept,
        under: (read) => hold.slotsOfThose(EngineTileLedger.landedCel, [
          for (final (:column, :row) in read)
            base.tileAt(TileCoord(x: column, y: row)),
        ]),
        paper: paper,
        paperScale: first.textureScale,
        paperMode: paperModeNativeId(first.textureMode),
      ),
    );
  }

  /// The finished tiles of this stroke, ready to be ADOPTED by the cel
  /// surface — the pen-up commit in one move.
  ///
  /// 🚨★WHAT THE STEPS PUT IS HANDED OVER: a coordinate [shown] holds the
  /// tile the stroke's newest step there put on its way, as the overlay
  /// showed it ([_landedOnEngine] — the same call, 유저 09-17), and that very
  /// tile is the cel's from here on — not laid again, no wait for the GPU
  /// ([_handedOver]). Every other coordinate the stroke reached is laid
  /// now, as one step more: on its way, and handed over with the rest. 🗣️
  /// 관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab ③-2): ↩️every coordinate was laid again compared till then, the
  /// UI's thread waiting at pen-up for the GPU to say what each landed tile
  /// is; and what no step had shown at its newest was till 2026-12-19 (card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places ②b). A tile handed
  /// over is the step's whatever it is beside the base — the same bytes, or
  /// none left —: what it is is told ([EngineTileLedger.toldOf]), and the
  /// cel puts the tile under back in place of one told the same
  /// (`toldTidied`).
  ///
  /// The returned tiles are the surface's from here on; [clear] afterwards
  /// lets go of what the stroke still holds.
  ///
  /// [dabs] are the stroke's, as they lay again ([mixedAsResolved]): what
  /// each tile is made of once more, should the engine's device go before
  /// the tile's bytes are kept anywhere else ([StrokeLandsAgain]).
  List<PromotedStrokeTile> promoteStrokeTiles({
    required BitmapSurface base,
    required BrushBlendMode mode,
    required bool erase,
    List<BrushDab>? dabs,
    Map<TileCoord, ({BitmapTile tile, int revision})> shown = const {},
  }) {
    final laid = engineBlendModeOf(mode, erase: erase);
    final again = _againOf(dabs, laid);
    final handed = <PromotedStrokeTile>[];
    final unlaid = <TileCoord>[];
    for (final coord in _landsOver(base, laid)) {
      final revision = _tileRevisions[_tileKey(coord.x, coord.y)] ?? 0;
      final step = shown[coord];
      if (step != null && step.revision == revision) {
        handed.add(PromotedStrokeTile(coord, step.tile, revision));
      } else {
        unlaid.add(coord);
      }
    }
    // ⚠️A STROKE THE ENGINE TOLD IT DID NOT PUT A STEP OF IS WAITED FOR,
    // compared as it was made again: a pile refused refuses every landing
    // after it, and only one waited for says so here — handed over on its
    // way, the cel would keep tiles nothing was put in.
    final waited = _aStepWasNotPut;
    final last = _laidLast(
      _asksOf(unlaid, base),
      laid,
      again,
      compared: waited,
    );
    unawaited(
      _handedOver(
        [...handed, if (!waited) ...last],
        again,
        erases: laid == GpuBlend.erase,
      ),
    );
    return [...handed, ...last];
  }

  /// The tiles this stroke changes of [base], and none it leaves as they
  /// were: laid once and compared, the GPU waited for — what a stroke laid
  /// again from its dabs lands ([strokeLandedOn]), no pen going up on it.
  ///
  /// ⛔NOT PEN-UP'S ([promoteStrokeTiles]), which waits for nothing and
  /// hands over every tile the stroke reached: there the step that holds
  /// them takes back each told the same (`TidiesOnceTold`). Those who lay a
  /// stroke again — an import, a run of dabs on a surface — keep what they
  /// are given, and a tile the same as the one under it would be that
  /// picture held twice.
  List<PromotedStrokeTile> changedStrokeTiles({
    required BitmapSurface base,
    required BrushBlendMode mode,
    required bool erase,
    List<BrushDab>? dabs,
  }) {
    final laid = engineBlendModeOf(mode, erase: erase);
    return _laidLast(
      _asksOf(_landsOver(base, laid), base),
      laid,
      _againOf(dabs, laid),
      compared: true,
    );
  }

  /// [changedStrokeTiles] with no wait for the GPU here: laid on their way
  /// and told what each is, as pen-up's are ([promoteStrokeTiles]) — and
  /// answered once they are told, so what is answered is what a landing
  /// compared would have left. For who lays a stroke over turns
  /// (`strokeLandedOverTurns`).
  ///
  /// ⚠️Where any of them was not told — a pile the engine refused, its
  /// device gone — the stroke is laid once more compared: that one waits
  /// here, and says why, aloud, where tiles nothing was put in would be
  /// handed on in silence.
  Future<List<PromotedStrokeTile>> changedStrokeTilesOnceTold({
    required BitmapSurface base,
    required BrushBlendMode mode,
    required bool erase,
    List<BrushDab>? dabs,
  }) async {
    final laid = engineBlendModeOf(mode, erase: erase);
    final asks = _asksOf(_landsOver(base, laid), base);
    final again = _againOf(dabs, laid);
    final landed = _laidLast(asks, laid, again, compared: false);
    await _handedOver(landed, again, erases: laid == GpuBlend.erase);
    final ledger = EngineTileLedger.instance;
    if (landed.any((one) => one.tile.inkWithNoWait == null)) {
      for (final one in landed) {
        ledger.retire(one.tile);
      }
      return _laidLast(asks, laid, again, compared: true);
    }
    final changed = <PromotedStrokeTile>[];
    for (final one in landed) {
      final told = ledger.toldInPlaceOf(one.tile);
      if (told == null) {
        changed.add(one);
        continue;
      }
      // Its slot goes now: a landing compared took none for it.
      ledger.retire(one.tile);
      final under = base.tileAt(one.coord);
      if (under != null && !identical(told, under)) {
        changed.add(PromotedStrokeTile(one.coord, told, one.revision));
      }
    }
    return changed;
  }

  /// The coordinates the stroke lands at over [base] — none where it piled
  /// nothing on the engine, and none it lays nothing at ([_lands]).
  List<TileCoord> _landsOver(BitmapSurface base, int laid) {
    assert(
      base.tileSize == tileSize,
      'promotion requires the stroke grid to be the surface grid',
    );
    if (_engineStroke == null) {
      return const [];
    }
    return [
      for (final reached in _reached.values)
        if (_lands(reached.coord, base, laid)) reached.coord,
    ];
  }

  /// How the tiles this stroke lands are made again from its [dabs] — null
  /// where it has none to lay again.
  ///
  /// One that rewrites its cel reads it past each tile it lands — a blur's
  /// all round ([_rubOnEngine]) —, not the tile under it alone: what makes
  /// it again holds that cel ([StrokeLandsAgain._rewritten]). ↩️Till
  /// 2026-11-26 it was not made again.
  LandsAgain? _againOf(List<BrushDab>? dabs, int laid) =>
      dabs == null ? null : StrokeLandsAgain._(this, dabs, laid);

  /// The stroke's tiles of [asks], laid as its steps were (유저 09-17), as
  /// the last of them. [compared], each is compared with the tile under it,
  /// the GPU waited for, and one it left the same is none of them.
  List<PromotedStrokeTile> _laidLast(
    List<TileAsk> asks,
    int laid,
    LandsAgain? again, {
    required bool compared,
  }) {
    final landed = _landOnEngine(asks, laid, compared: compared, again: again);
    return [
      for (final (at, (:change, :tile)) in landed.indexed)
        if (change != GpuChange.same)
          PromotedStrokeTile(
            TileCoord(x: asks[at].column, y: asks[at].row),
            tile ?? BitmapTile.blank(size: tileSize),
            _tileRevisions[_tileKey(asks[at].column, asks[at].row)] ?? 0,
          ),
    ];
  }

  /// [handed] — tiles the stroke's steps put on their way — kept as a
  /// landing compared keeps its own: made again by [again] should the
  /// device go with them, and what each is beside the tile it landed on
  /// told, with no wait ([EngineTileLedger.toldOf]) — shown till then as
  /// the stroke showed its cel under the pen: [erases] where the engine lays
  /// it with its eraser, which adds no ink. Done once all are told.
  Future<void> _handedOver(
    List<PromotedStrokeTile> handed,
    LandsAgain? again, {
    required bool erases,
  }) async {
    if (handed.isEmpty) {
      return;
    }
    final ledger = EngineTileLedger.instance;
    final tiles = [
      for (final one in handed)
        (tile: one.tile, column: one.coord.x, row: one.coord.y),
    ];
    if (again != null) {
      ledger.makesAgain(tiles, again);
    }
    await ledger.toldOf(tiles, by: _engineStroke!.toldOf, erases: erases);
  }

  /// [plan]'s dab reached every tile its clip covers: each touched, at a
  /// revision past what it showed, its reach there grown by the clip — a
  /// paint dab's ([_blendDab]) and a blur's ([_rubbedOnEngine]) alike.
  void _touch(BrushDabPlan plan) {
    for (var tileY = plan.tileYStart; tileY <= plan.tileYEnd; tileY += 1) {
      final top = tileY * tileSize;
      for (var tileX = plan.tileXStart; tileX <= plan.tileXEnd; tileX += 1) {
        final key = _tileKey(tileX, tileY);
        _tileRevisions[key] = (_tileRevisions[key] ?? 0) + 1;
        final left = tileX * tileSize;
        (_reached[key] ??= _Reached(TileCoord(x: tileX, y: tileY))).grow(
          left: plan.left - left,
          top: plan.top - top,
          rightExclusive: plan.rightExclusive - left,
          bottomExclusive: plan.bottomExclusive - top,
        );
      }
    }
  }

  @override
  void copyRow(int x, int y, int count, Uint8List target, int targetOffset) {
    _viewsFromEngine();
    var remaining = count;
    var sourceX = x;
    var writeOffset = targetOffset;
    final tileY = floorDiv(y, tileSize);
    final localRowOffset = (y - tileY * tileSize) * tileSize;
    while (remaining > 0) {
      final tileX = floorDiv(sourceX, tileSize);
      final tileLeft = tileX * tileSize;
      final spanCount = math.min(remaining, tileLeft + tileSize - sourceX);
      final buffer = _tiles[_tileKey(tileX, tileY)];
      if (buffer == null) {
        target.fillRange(writeOffset, writeOffset + spanCount * 4, 0);
      } else {
        final sourceOffset = (localRowOffset + (sourceX - tileLeft)) * 4;
        target.setRange(
          writeOffset,
          writeOffset + spanCount * 4,
          buffer,
          sourceOffset,
        );
      }
      remaining -= spanCount;
      sourceX += spanCount;
      writeOffset += spanCount * 4;
    }
  }

  /// How many dabs [_tiles] held when it was last read from the engine.
  int? _viewsAt;

  /// The engine's view of the stroke as [_tiles], for what still reads it
  /// on the CPU: a host whose overlay grid is not its surface's.
  void _viewsFromEngine() {
    final stroke = _engineStroke;
    if (stroke == null || _rewritten != null || _viewsAt == _blendedDabCount) {
      return;
    }
    _viewsAt = _blendedDabCount;
    final coords = [for (final reached in _reached.values) reached.coord];
    final landed = EngineTileLedger.instance.land(
      [
        for (final coord in coords)
          (column: coord.x, row: coord.y, under: null),
      ],
      by: (pool, cel, asked) =>
          stroke.land(appGpuComposite, pool, cel, asked, mode: GpuBlend.normal),
      ofTheHand: true,
    );
    for (var at = 0; at < coords.length; at += 1) {
      final tile = landed[at].tile!;
      _tiles[_tileKey(coords[at].x, coords[at].y)] = tile.pixels;
      EngineTileLedger.instance.retire(tile);
    }
  }

  /// Materializes the stroke's pixels within [strokeBounds] as one
  /// row-major straight-alpha buffer (stride = bounds width) — the pen-up
  /// commit fast path's input. Allocation scales with the STROKE, not the
  /// canvas.
  Uint8List? strokePixelsWithinBounds() {
    final bounds = _strokeBounds;
    if (bounds == null) {
      return null;
    }
    final boundsWidth = bounds.rightExclusive - bounds.left;
    final boundsHeight = bounds.bottomExclusive - bounds.top;
    final buffer = Uint8List(boundsWidth * boundsHeight * 4);
    for (var row = 0; row < boundsHeight; row += 1) {
      copyRow(
        bounds.left,
        bounds.top + row,
        boundsWidth,
        buffer,
        row * boundsWidth * 4,
      );
    }
    return buffer;
  }

  /// Blends `dabs[from..]` into the stroke tiles and returns the union of
  /// the newly touched region (clamped to the canvas), or `null` if nothing
  /// changed.
  ///
  /// [ahead] are laid over them and shown till the next call, which takes
  /// them back whatever it lays — the end of the line, whose way there is not
  /// known yet (`StrokeCurve`): no part of the stroke, and of nothing that
  /// lands ([GpuStroke.pile]'s kept).
  DirtyRegion? blendFrom(
    List<BrushDab> dabs, {
    int? from,
    List<BrushDab> ahead = const [],
  }) {
    final start = from ?? _blendedDabCount;
    DirtyRegion? touched;
    void lay(BrushDabPlan? plan) {
      if (plan?.clip case final clip?) {
        touched = touched?.union(clip) ?? clip;
      }
    }

    final back = _ahead..forEach(_touch);
    back.forEach(lay);
    _ahead = [];
    var kept = 0;
    var keptSteps = 0;
    try {
      for (var index = start; index < dabs.length; index += 1) {
        lay(_blendDab(dabs[index]));
      }
      kept = _engineDabs.length + _engineRubs.length;
      keptSteps = _mixSteps.length;
      for (final dab in ahead) {
        final plan = _blendDab(dab);
        lay(plan);
        if (plan != null) {
          _ahead.add(plan);
        }
      }
    } finally {
      // The call's dabs on the engine land here, together — and before
      // anything reads the tiles they touched.
      _pileOnEngine(
        kept: kept,
        keptSteps: keptSteps,
        takesBack: back.isNotEmpty,
      );
    }
    _blendedDabCount = math.max(_blendedDabCount, dabs.length);
    if (back.isNotEmpty || ahead.isNotEmpty) {
      _viewsAt = null;
    }
    if (touched case final touched?) {
      _strokeBounds = _strokeBounds?.union(touched) ?? touched;
    }
    return touched;
  }

  /// [dab], a blur's, rubbed with the rest of its call ([_pileOnEngine]).
  BrushDabPlan? _rubbedOnEngine(BrushDab dab) {
    _rubs = true;
    final plan = BrushBlurPicture.coverageOf(
      dab,
      wall: pasteboard,
      tileSize: tileSize,
    );
    if (plan == null) {
      return null;
    }
    _engineRubs.add((
      dab: _gpuDabOf(plan),
      radius: BrushBlurPicture.blurRadiusOf(dab),
    ));
    _engineDabsOf ??= plan;
    _touch(plan);
    return plan;
  }

  /// [dab] on its way to the engine with its call's — as it is laid, or null
  /// where it lays nothing.
  BrushDabPlan? _blendDab(BrushDab dab) {
    // Stamp dabs never reach the LIVE rasterizer: they only enter through
    // programmatic commits (fill, lift, paste, the stroke-blend landing),
    // which call the materializer directly, and it lays each stamp by
    // itself. There is no live stamp path, so refuse rather than fall
    // through — the tip would paint the dab's flat COLOUR where the
    // stamp's bitmap belongs, and the overlay would show a solid blob until
    // pen-up corrected it.
    if (dab.stamp != null) {
      assert(false, 'the live rasterizer has no stamp path');
      return null;
    }

    // Before anything leaves it out: its step runs all the same.
    _takeStep(dab.mix);

    // A dab the selection cannot reach is never accumulated: the mask
    // would zero every pixel of it, so the tiles it would touch hold
    // exactly what they hold without it. That is what keeps one stroke
    // over a sheet's windows (each hearing it, each confined to its own
    // slice) at the cost of one stroke rather than one per window.
    final selection = selectionClip;
    final reach = selection == null ? null : dirtyRegionForBrushDab(dab);
    if (selection != null && (reach == null || !selection.mayCover(reach))) {
      return null;
    }

    if (dab.blurs) {
      if (_rewritten == null) {
        assert(false, 'a blur dab needs the cel it blurs ([rewrites])');
        return null;
      }
      return _rubbedOnEngine(dab);
    }
    assert(
      !dab.mixes || _rewritten != null,
      'a mixing dab needs the cel it moves ([rewrites])',
    );

    // ONE dab plan (see brush_dab_kernel.dart) — the same hoists, lattices
    // and clip the commit resolves. erase is false always: the live overlay
    // never carries the erase flag, because erase strokes composite at
    // display time.
    final plan = BrushDabPlan.of(
      dab,
      wall: pasteboard,
      tileSize: tileSize,
      erase: false,
    );
    if (plan == null) {
      return null;
    }
    _engineDabs.add(_gpuDabOf(plan, mixStep: dab.mix?.step));
    _engineDabsOf ??= plan;
    _touch(plan);
    return plan;
  }
}

/// A tile a stroke reached ([BrushLiveStrokeRasterizer._reached]): where,
/// and the box its dabs' clips reached, in the tile's own pixels — past its
/// edges where a dab reaches on.
final class _Reached {
  _Reached(this.coord);

  final TileCoord coord;

  int _left = _nowhere;
  int _top = _nowhere;
  int _rightExclusive = -_nowhere;
  int _bottomExclusive = -_nowhere;

  /// Past every pixel a box of the reach can name, either way.
  static const int _nowhere = 1 << 30;

  void grow({
    required int left,
    required int top,
    required int rightExclusive,
    required int bottomExclusive,
  }) {
    _left = math.min(_left, left);
    _top = math.min(_top, top);
    _rightExclusive = math.max(_rightExclusive, rightExclusive);
    _bottomExclusive = math.max(_bottomExclusive, bottomExclusive);
  }

  /// Whether the reach meets ink [under] holds, as far as is known with no
  /// wait: none where there is no tile; where [under]'s box is not known
  /// yet ([BitmapTile.inkBoundsKnown]) it may — the box is not asked for.
  ///
  /// 🗣️F-666 ③ (유저 2026-12-08, by 관제: 「빈곳 지우개는 그거때문에
  /// 성능이 안좋아지면 안된다는 얘기야. gpu가 기다리게된다하면 오히려
  /// 안좋아지잖아. 그런거만 고려하고싶단거. 성능은 구조적으로든 이득있으면
  /// 해볼만하고」): a tile's box is known once its stroke is told — the test
  /// that tells what each tile is tells its box too
  /// (`EngineTileLedger.toldOf`). Asking one not told yet would wait for the
  /// GPU, so that one lands as before.
  bool meetsInkOf(BitmapTile? under) {
    if (under == null) {
      return false;
    }
    if (!under.inkBoundsKnown) {
      return true;
    }
    final ink = under.inkBounds;
    return ink != null &&
        ink.left < _rightExclusive &&
        _left < ink.rightExclusive &&
        ink.top < _bottomExclusive &&
        _top < ink.bottomExclusive;
  }
}

/// A stroke's landing as it is made again ([LandsAgain]): its dabs piled
/// on a stroke of the engine the app stands on now, as the pen piled them,
/// and laid once over the tiles asked — by the rasterizer that showed the
/// stroke and landed it, as a stroke with nothing but its dabs is laid
/// (`strokeLandedOn`).
///
/// 🗣️유저 2026-11-19 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q2):
/// 「픽셀 대신 「한 일의 기록」을 들고, 잃으면 다시 그린다」. What it holds is
/// what the stroke was made of and nothing of an engine's: its dabs — a
/// mixing brush's with the colours its steps resolved
/// ([BrushLiveStrokeRasterizer.mixedAsResolved]) —, its ceiling, its mode,
/// the selection that cut it, the wall it stopped at, and the cel it rewrote
/// as the stroke found it ([_rewritten]).
///
/// 🔬What it weighs beside the tiles it stands for (2026-11-19, the app
/// with no window, the default pen): a line of 1,424 px is 1,428 dabs over
/// 12 tiles — 251 KB as the engine is handed them, 786 KB as the tiles'
/// bytes; forty lines hatched in one place are 5,419 dabs over 4 tiles —
/// 954 KB and 262 KB. It is kept as long as the engine alone holds a tile it
/// made, as that tile's copy (🗣️cel-originals-are-held-twice-in-ram-and-on-
/// the-gpu-Q4, 유저 2026-11-21: 「기록이 있는 타일은 RAM 사본을 안 만든다」) —
/// but one in every `EngineTileLedger.copyEvery` such laid one over another,
/// whose rest copies it. ⏳What keeps a tile longer — an undo step — weighs
/// none of it yet (ⓢ4).
final class StrokeLandsAgain implements LandsAgain {
  StrokeLandsAgain._(
    BrushLiveStrokeRasterizer stroke,
    List<BrushDab> dabs,
    this._mode,
  ) : _pasteboard = stroke.pasteboard,
      _tileSize = stroke.tileSize,
      _selection = stroke.selectionClip,
      _opacity = stroke.strokeOpacity,
      _rewritten = stroke._rewritten,
      _dabs = dabs;

  final PasteboardWall _pasteboard;
  final int _tileSize;
  final SelectionClip? _selection;
  final double _opacity;
  final List<BrushDab> _dabs;

  /// The cel the stroke rewrote, as it found it
  /// ([BrushLiveStrokeRasterizer.rewrites]): its tiles all round each it
  /// landed are what a rub reads. Null for one that lies over its cel. ⚖️Held
  /// as long as the record: the tiles the stroke changed as they were — the
  /// tiles each landed on, which the ledger keeps as long (`_Slot.under`,
  /// engine_tile_ledger.dart) — and the rest, the cel's still till it is
  /// drawn on.
  final BitmapSurface? _rewritten;

  /// The engine's mode the stroke was laid in (`engineBlendModeOf`).
  final int _mode;

  @override
  List<LandedTile> again(List<TileAsk> asks) {
    final stroke =
        BrushLiveStrokeRasterizer(pasteboard: _pasteboard, tileSize: _tileSize)
          ..selectionClip = _selection
          ..strokeOpacity = _opacity;
    if (_rewritten case final cel?) {
      stroke.rewrites(cel);
    }
    try {
      stroke.blendFrom(_dabs, from: 0);
      // Dabs that pile nothing lay nothing: each tile as it was.
      if (stroke._engineStroke == null) {
        return [for (final _ in asks) (change: GpuChange.same, tile: null)];
      }
      return stroke._landOnEngine(asks, _mode, compared: true);
    } finally {
      stroke.clear();
    }
  }

  /// Its dabs, at what a dab weighs as a record holds it ([_dabBytes]).
  /// Not [_rewritten]: that is tiles — those it changed, as they were, kept
  /// by the ledger as the tiles they landed on, and the cel's own.
  @override
  void countHeld(void Function(Object what, int bytes) count) =>
      count(_dabs, _dabs.length * _dabBytes);

  /// ⚖️THE WEIGHT MEASURED, NOT READ (브러시/렌더링 2026-11-25, the figure
  /// `EngineTileLedger.copyEvery` was chosen by): 🔬400,000 dabs held took
  /// the test VM 112 MB more — a dab is a Dart object, and nothing tells
  /// its size here. F-627 (2026-12-02) counts a stroke's record by it.
  static const int _dabBytes = 294;
}
