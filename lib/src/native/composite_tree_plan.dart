import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:gpu_engine/gpu_engine.dart';

import '../core/color_matrix.dart';
import '../core/oklab.dart' show oklabWords;
import '../core/pixel_law.dart' show PixelLawKind;
import '../core/place_law.dart' show PlaceLawKind;
import '../core/placed_picture.dart' show PlacedPicture;
import '../core/round_law.dart' show RoundLawKind;
import '../core/told_by_a_row.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/canvas_size.dart';
import '../models/composite_tree.dart';
import '../models/dirty_region.dart';
import '../models/guide_transform.dart';
import '../models/layer_blend_mode.dart';
import '../models/layer_effect.dart';
import '../models/layer_id.dart';
import '../models/mask_outline.dart' show MaskMode;
import '../models/pasteboard_bounds.dart' show PasteboardReach, PasteboardWall;
import '../models/tile_coord.dart';
import '../services/brush_stroke_blend.dart'
    show nonSeparableBlendModeNativeId, separableBlendModeNativeId;
import '../services/cel_source_effect_pass.dart'
    show CelColorKey, KeyRgbaTables, keyRgbaTablesOf;
import '../services/composite_effect_paint.dart'
    show
        BoxBlur,
        ChainDraw,
        CompositeEffectPlan,
        CompositeEffectStep,
        EffectStepLead,
        ExtremeSquare,
        GaussianBlur,
        KeyRun,
        MedianEffect,
        MosaicEffect,
        MovedEffect,
        PaintedApart,
        PaintedAsOpaque,
        PaintedBand,
        PaintedBeam,
        PaintedBevel,
        PaintedBright,
        PaintedByPixel,
        PaintedCast,
        PaintedCells,
        PaintedClouds,
        PaintedColour,
        PaintedCut,
        PaintedEffect,
        PaintedFourColors,
        PaintedGlow,
        PaintedGradient,
        PaintedHalftone,
        PaintedHeight,
        PaintedInLab,
        PaintedLaw,
        PaintedLines,
        PaintedMatteAlone,
        PaintedMix,
        PaintedNoise,
        PaintedOnEarlier,
        PaintedOver,
        PaintedPattern,
        PaintedPlaced,
        PaintedRelief,
        PaintedRim,
        PaintedRough,
        PaintedRound,
        PaintedShift,
        PaintedSolid,
        PaintedTables,
        PaintedTaken,
        PaintedUnmult,
        PaintedWipe,
        PaintedWithin,
        PaperEdgeEffect,
        PluginEffect,
        ShadedEffect,
        ToldEffect,
        WayBlur,
        effectReadsRow,
        onionTintColorMatrix,
        paintedEffectsOf,

        paperOnWholePixels,
        resolveColorOnlyMatrix,
        resolveCompositeEffectPlan;
import '../services/layer_pose_matrix.dart'
    show LayerPlacement, canvasToArtwork, placedRectBounds;
import '../services/mask_cut.dart' show MaskCut, masksOf;
import '../services/shaded_passes.dart'
    show IrisGatherPass, IrisMap, IrisMapChannel, LineBoxPass, irisTurnsOf;
import '../services/tile_origin.dart'
    show
        squaresMet,
        surfaceContentWorldRect,
        surfaceInkWorldRect,
        tileCoordsWorldRect;
import '../ui/canvas/landing_preview.dart';
import '../ui/canvas/subtree_buffer_bounds.dart'
    show Covered, RowCovered, coveredPastItsChain, subtreeCovered;
import 'engine_chain_holds.dart' show ChainHold;
import 'engine_letters.dart';
import 'engine_mask_plates.dart';
import 'engine_row_pose.dart';
import 'engine_tile_ledger.dart';
import 'plan_plugins.dart';

/// What a row of a composite tree lays on the engine. Each route folds its
/// own rows into these ([mapCompositeLeaves]) and [planCompositeTree] lays
/// the tree: the one translator the screen, a frame's picture, the panels
/// and the export go through (screen-on-the-engine c5, 관제 2026-11-07
/// 17:0x — 「계획 번역기 하나」).
///
/// What a route reads is the tree it folds — every row for the screen, the
/// rows a source names for the eyedropper and the fill — and the paper is
/// a row of that tree, its bottom one ([onUnderlay]), where the route lays
/// one (캔버스 베이스 ❓c, 11-07 22:30).
sealed class EngineRow {
  const EngineRow();
}

/// A row of [surface]'s tiles, kept in the engine's pool as [lineage]'s
/// ([TileHold.slotsOf]): laid where [placement] carries them, at [opacity]
/// in [blendMode], keyed by [keyedBy], through [effects] and then [tint],
/// the onion skin's.
final class EngineTiles extends EngineRow {
  const EngineTiles({
    required this.lineage,
    required this.surface,
    this.placement,
    this.opacity = 1,
    this.blendMode = LayerBlendMode.normal,
    this.effects = const [],
    this.keyedBy = const [],
    this.tint,
    this.held = const [],
    this.mark,
  });

  /// What the row's tiles are kept under, one cel a lineage — the row and
  /// the frame it shows: the pages a cel's tiles share outlive its edits.
  final Object lineage;

  final BitmapSurface surface;
  final LayerPlacement? placement;
  final double opacity;
  final LayerBlendMode blendMode;
  final List<ResolvedLayerEffect> effects;

  /// The key run its stored pixels are walked by before its [effects] —
  /// how a screen shows them (🗣️I-213: a pixel check's mark, ④⑥
  /// `PixelMark`; the colours picked alone, ⑦): tables of a run of their
  /// own, which no key of its chain gives back from.
  final List<KeyRgbaTables> keyedBy;

  final int? tint;

  /// What a hand holds over the row, bottom to top: laid over its tiles in
  /// its own space before its chain and its pose, as they are once they
  /// land — a float at its layer's depth, through its filters (TS1 ·
  /// F-240).
  final List<EngineHeld> held;

  /// The range a fill held down will cover, marked over the row — after
  /// it, outside its opacity and its chain, under its pose — none where no
  /// fill is held on it (`FillRangeMark`, I-160).
  final EngineMark? mark;
}

/// A fill range's mark ([EngineTiles.mark]): its checker laid under [mask]
/// — the range's cover, in its row's pixels — and whole past that mask's box
/// over [past] of them, where it goes farther, inside [bounds] there, its
/// cells pushed [shift] of them.
final class EngineMark {
  const EngineMark({
    required this.mask,
    required this.bounds,
    this.past,
    this.shift = ui.Offset.zero,
  });

  final GpuMask mask;
  final DirtyRegion? past;
  final ui.Rect bounds;
  final ui.Offset shift;
}

/// Pixels a hand holds over a row ([EngineTiles.held]) — a float, a text
/// in hand, a landing shown before it lands — as [tiles] kept as
/// [lineage]'s, read where [toHeld] takes a pixel of the row to one of
/// theirs (none where the two are one), laid as [laying] says, its region
/// in the row's pixels.
final class EngineHeld {
  const EngineHeld({
    required this.lineage,
    required this.tiles,
    this.toHeld,
    this.laying = const LaidOver(),
  });

  final Object lineage;
  final Map<TileCoord, BitmapTile> tiles;
  final GuideTransform? toHeld;
  final HeldLaying laying;
}

/// [argb] laid over [rect] in normal: the paper under a cut's rows, a
/// camera's ground.
final class EngineSolid extends EngineRow {
  const EngineSolid({required this.argb, required this.rect});

  final int argb;
  final DirtyRegion rect;
}

/// Lays [nodes] on [plan] bottom to top, over the canvas [paper] lies on —
/// their rows' tiles held by [hold] ([EngineTileLedger.held]), inside which
/// the plan runs; a cel number's letters set by [letters].
///
/// Each node takes the steps that are its picture: a row a `Row` and a
/// solid a `Solid`; a folder, an adjustment and a clip a buffer of their
/// own, opened and closed onto the one under them — a folder that passes its
/// rows through one that holds what lies there ([_TreePlan._passing]). A
/// blend over a backdrop
/// lays the backdrop where it stands and the row over it in its blend — a
/// row reads what it is laid on, so the backdrop needs no picture of its
/// own ([CompositeBackdropBlend]).
///
/// 🗣️a-blurred-folder-cut-by-the-view-moves-on-vulkan (유저 2026-10-22
/// 「골은 b」): the backdrop is read where the frame is drawn, the way the
/// GPU's own blend reads its target. 🔬On the Windows app (10-22, r12) a
/// stroke under a multiply row came to the screen 21.3ms after its input,
/// against 30.0 with the backdrop rasterised and 22.5 with the GPU's own
/// multiply; the whole canvas composed both ways was the same bytes. An
/// off-screen raster cost about 6.5ms of the raster thread whatever its
/// size (r10), which is what the backdrop's route paid three times a step.
/// (Moved here from the walk's `_composeInTheFrame` when the exports went
/// on the engine — 7′.)
///
/// Of what is laid, the canvas pixels [shows] is all that may be seen: what
/// a chain makes past them it need not make ([_TreePlan._shows]).
///
/// Under [holding], a node's chain is held by the number it gives the node
/// ([ChainHolding]).
///
/// What each tile set of the plan was asked of [hold] by, in the plan's
/// order: what a plan laid again asks again ([GpuPlan.again]).
List<SetLaid> planCompositeTree(
  GpuPlan plan,
  List<CompositeNode<EngineRow>> nodes, {
  required TileHold hold,
  required ui.Rect paper,
  required ui.Rect shows,
  required EngineLetters letters,
  ChainHolding? holding,
  PlanPlugins? plugins,
}) {
  final tiles = _TileLaying(plan, hold, paper);
  _TreePlan(tiles, letters, holding, plugins, shows)._lay(nodes);
  return tiles.laid;
}

/// What a tile set of a plan was asked by ([planCompositeTree]): [tiles],
/// held as [lineage]'s — and the [row] whose own they are, if they are one's.
typedef SetLaid = ({
  Object lineage,
  Map<TileCoord, BitmapTile> tiles,
  EngineTiles? row,
});

/// What a plan reads of a row's pixels but the tiles it names: whether it
/// has any, and how far they reach — a chain over them runs as far. A tree
/// is planned with one row for another as it was with that, its tiles
/// aside, where the two are the same row but for their pixels and these are
/// equal ([GpuPlan.again]).
typedef PixelsPlanned = ({bool none, Covered reach});

/// [PixelsPlanned] of [row] — null where a hand holds something over it
/// ([EngineTiles.held]) or a range is marked on it ([EngineTiles.mark]):
/// those are laid by steps of their own.
PixelsPlanned? pixelsPlannedOf(EngineTiles row) =>
    row.held.isEmpty && row.mark == null
    ? (none: row.surface.tiles.isEmpty, reach: _heldBy(row))
    : null;

/// Where the chains a plan runs are held past it ([GpuHeldChains]): what
/// [shownBy] says a node shows — compared whole, null for one that runs
/// each time — and the hold and number that is [under].
///
/// ⛔NO SPACE IN THE NUMBER: a chain puts its node's own pixels wherever
/// the node is laid, and the one op that reads the space it runs in — a
/// lens drawing its map there — is refused in a map (the engine's 「a
/// chain reads a map whose rows read a map」), and a buffer's chain runs
/// where the canvas lays it, whoever reads it ([_TreePlan._asOnTheCanvas]).
/// So a row a posed lens reads as its map lays what its chain put on the
/// canvas, and runs it once. 🔜Where a map's rows may read maps, the space
/// a chain runs in joins the number.
///
/// A mask's picture with its edge faded ([_TreePlan._plate]) is held so too,
/// by whose outline it is, moved how far, its feather and over which tiles:
/// it is no node's, and one round a row drawn live stands still as the pen
/// goes.
///
/// [keeps] says whether the hold keeps what the chain that shows it put —
/// the engine lays that and runs none of it ([_TreePlan._underAHold]).
typedef ChainHolding = ({
  Object? Function(CompositeNode<EngineRow> node) shownBy,
  ChainHold Function(Object shown) under,
  bool Function(Object shown) keeps,
});

class _TreePlan {
  _TreePlan(
    this._tiles,
    this.letters,
    this.holding,
    this.plugins,
    this._shows,
  );

  final _TileLaying _tiles;
  final EngineLetters letters;
  final ChainHolding? holding;

  /// What the plug-ins' steps are run through — none where no route waits
  /// for them, each drawn as if off.
  final PlanPlugins? plugins;

  /// How many steps run apart were drawn as if off so far — still to be
  /// run, or failed ([_stepApart]): a node whose laying drew one has no
  /// picture to hold ([_within]).
  ///
  /// 🚨COUNTED OVER ALL A NODE LAYS (캔버스 베이스 2026-12-18): its
  /// children, the rows its blur map reads and their chains too — what it
  /// holds is made of them. ↩️A flag the chain last asked for set till
  /// then: a map row's chain asked for inside a lens's cleared it, and the
  /// row was held as its chain ran with a plug-in of the map off — and laid
  /// from that hold once the plug-in had run
  /// (lens-blur-sends-every-band-in-one-submit).
  int _stepsOff = 0;

  /// Whether what is being laid lies under a hold that keeps what a node
  /// over it put ([ChainHolding.keeps]): the engine lays that, and runs
  /// none of what is under it — so no step run apart there is met
  /// ([_stepApart]).
  ///
  /// 🚨★A HELD PICTURE MEETS NONE OF ITS STEPS (lens-blur-sends-every-
  /// band-in-one-submit, 캔버스 베이스 2026-12-18): a step met is run, and
  /// one under a hold, whose chain the engine does not run, ran for no one
  /// — a folder's step at every recording, its source no row's
  /// ([PluginStepSource]). 🔬S5_BA cut 353's folder under a lens, its
  /// frames made ahead: 29.9–30.8 s with the folder's chain run at each,
  /// 8.0–8.5 s held (Surface Pro 11, `FramePictures.aheadNodes`).
  bool _underAHold = false;

  /// What the node being laid shows ([ChainHolding.shownBy]): what a step
  /// run apart met in it is told apart by ([PluginSteps.stepOf]) — null in
  /// one that shows a row drawn live, and where nothing is held.
  Object? _shown;

  /// [lay] — what lays [shows], or what is under it, and the chain, if
  /// any, [shows]'s picture is laid through — under the hold that keeps
  /// what it put, where one does ([_underAHold]); that chain held as what
  /// [shows] is where each step run apart [lay] met drew ([_stepsOff]).
  ///
  /// Where that chain makes no more than what is [asked] of all it would, it
  /// is held as that much of it: another picture than the whole.
  void _within(
    CompositeNode<EngineRow>? shows,
    _Handed handed,
    int? Function() lay,
  ) {
    final holding = this.holding;
    final shown = switch (shows == null ? null : holding?.shownBy(shows)) {
      null => null,
      final all => switch (handed.asked) {
        (whole: true, shows: _) => all,
        (whole: false, shows: final within) => (shown: all, within: within),
      },
    };
    final outer = (held: _underAHold, shown: _shown);
    _underAHold = outer.held || (shown != null && holding!.keeps(shown));
    _shown = shows == null ? outer.shown : shown;
    final off = _stepsOff;
    final int? chain;
    try {
      chain = lay();
    } finally {
      _underAHold = outer.held;
      _shown = outer.shown;
    }
    if (_stepsOff == off && chain != null && shown != null) {
      _heldUnder(chain, shown);
    }
  }

  GpuPlan get plan => _tiles.plan;
  ui.Rect get paper => _tiles.paper;

  /// Where the steps being laid lie: the canvas, or — while a blur map a
  /// posed row's chain reads is drawn — that row's own space, canvas to it
  /// ([_mapDrawn]).
  LayerPlacement? _space;

  /// Where the cel lies whose layers are being laid in its own space — null
  /// but there ([_inItsOwn]).
  LayerPlacement? _celLies;

  /// What of the steps being laid may be seen, in the space they are laid in
  /// ([_space]): what the plan is asked of the canvas; in a buffer, what the
  /// chain it is closed through reads of that to make it
  /// ([CompositeEffectPlan.takes]); and of a map's rows, all the picture the
  /// chain that reads it runs over.
  ui.Rect _shows;

  /// [lay] with [shows] what may be seen of what it lays.
  void _showing(ui.Rect shows, void Function() lay) {
    final outer = _shows;
    _shows = shows;
    try {
      lay();
    } finally {
      _shows = outer;
    }
  }

  /// [rect] on whole squares: what lies in a buffer under a chain whose reach
  /// is keyed, and a row that moves, keep what their chains put till they are
  /// a square on.
  static ui.Rect _onSquares(ui.Rect rect) =>
      squaresMet(rect, 4.0 * gpuTileSide);

  /// [_shows] in the space [toOwn] takes a pixel of the steps' to, and as
  /// far round it as a row is read of where it is laid ([GpuSampling.reach]:
  /// none, by its nearest pixel).
  ui.Rect _showsIn(LayerPlacement toOwn) => placedRectBounds(
    toOwn,
    _shows,
  ).inflate(_tiles.sampling.reach.toDouble());

  /// What [effects] are handed — what of it [holds] covers, and the rows
  /// they read ([reads]) — in [space], a posed row's own.
  _Handed _handing(
    List<ResolvedLayerEffect> effects, {
    required Covered Function() holds,
    required _Reads reads,
    LayerPlacement? space,
  }) => _Handed(
    effects,
    paper: paper,
    reads: reads,
    space: space,
    covers: holds,
    asks: (steps, held) {
      final shows = space == null ? _shows : _onSquares(_showsIn(space));
      return steps.draws
          ? _askedOf(steps, held(), shows, moves: space != null)
          : (shows: shows, whole: true);
    },
  );

  /// What is asked of all that [steps] make of a picture that covers [held],
  /// of which [shows] may be seen.
  ///
  /// All of it where all of it may be seen; and where what may be [moves] on
  /// it or a step of it runs apart, wherever it is no more than the widest
  /// pasteboard holds: one picture, wherever the row moves. Past that what
  /// may be seen — by a step run apart, all it draws on that pasteboard too.
  _Asked _askedOf(
    CompositeEffectPlan steps,
    Covered held,
    ui.Rect shows, {
    required bool moves,
  }) {
    final all = steps.inkPast(held.ink, stands: steps.grown(held.stands));
    bool holdsAll(ui.Rect rect) =>
        all.isEmpty || rect.expandToInclude(all) == rect;
    if (holdsAll(shows) || (!moves && !steps.runsApart)) {
      return (shows: shows, whole: holdsAll(shows));
    }
    final kept = steps.apartPast(_wholeBoard);
    final whole = holdsAll(kept);
    return (
      shows: whole || steps.runsApart ? shows.expandToInclude(kept) : shows,
      whole: whole,
    );
  }

  /// The widest pasteboard [paper] may have.
  late final ui.Rect _wholeBoard = PasteboardWall(
    CanvasSize(width: paper.width.ceil(), height: paper.height.ceil()),
    PasteboardReach.whole,
  ).rect;

  void _lay(List<CompositeNode<EngineRow>> nodes) {
    for (final node in nodes) {
      _node(node);
    }
  }

  /// [node]'s steps, its picture laid in [mode] where one is named — the
  /// blend a [CompositeBackdropBlend] lays its source in, which paints
  /// normal itself — else in its own; its chain reading the rows [reads]
  /// draw ([CompositeReadsRows]), none of its children's, and held as what
  /// [heldAs] shows — itself where null — is ([ChainHolding]): the rows it
  /// reads are of the node it is read by.
  void _node(
    CompositeNode<EngineRow> node, {
    int? mode,
    _Reads reads = const {},
    CompositeNode<EngineRow>? heldAs,
  }) {
    final shows = heldAs ?? node;
    switch (node) {
      case CompositeLeaf(payload: final EngineTiles row):
        _row(row, mode ?? _blendOf(row.blendMode), reads, shows);
      case CompositeLeaf(payload: EngineSolid(:final argb, :final rect)):
        plan.solid(
          gpuColourOf(argb),
          rect.left,
          rect.top,
          rect.rightExclusive,
          rect.bottomExclusive,
        );
      case CompositeGroup<EngineRow>(placement: final _?) && final cel:
        _celOfSeveral(cel, mode ?? _blendOf(cel.blendMode), reads, shows);
      case final CompositeGroup<EngineRow> group:
        _asOnTheCanvas(
          group,
          group.effects,
          mode ?? _blendOf(group.blendMode),
          (mode) => _group(group, mode, reads, shows),
        );
      case final CompositePassing<EngineRow> passing:
        _passing(passing);
      case final CompositeAdjustment<EngineRow> adjustment:
        _asOnTheCanvas(
          adjustment,
          adjustment.effects,
          GpuBlend.normal,
          (_) => _adjustment(adjustment, reads, shows),
        );
      case CompositeBackdropBlend(
        :final backdrop,
        :final source,
        :final blendMode,
      ):
        _lay(backdrop);
        _node(source, mode: _blendOf(blendMode));
      case final CompositeClip<EngineRow> clip:
        _clip(clip, mode ?? _blendOf(clip.blendMode));
      case final CompositeMatte<EngineRow> matted:
        _matted(matted, mode ?? _blendOf(matted.blendMode));
      case CompositeOpaque():
        throw StateError(
          'a base made opaque lies at the bottom of its clip\'s scope, where '
          'the scope is opened on it — not $node',
        );
      // A row's letters lie where the row does (I-65), a plate on its paper
      // laid as the row's picture is — the engine's own raster of them
      // ([EngineLetters]).
      case CompositeCelNumber(
        on: CompositeLeaf(payload: final EngineTiles row),
        letters: final number,
      ):
        final plate = letters.celNumberPlate(number, row.surface);
        _row(
          EngineTiles(
            lineage: plate,
            surface: plate,
            placement: row.placement,
          ),
          GpuBlend.normal,
          const {},
          null,
        );
      case CompositeCelNumber():
        throw StateError('a cel number on a row of no tiles: $node');
      case CompositeReadsRows(node: final reader, :final rows):
        _node(reader, mode: mode, reads: rows, heldAs: shows);
    }
  }

  /// [lay] — what lays [buffer], which wears [effects], in the mode it is
  /// handed — with its rows where the canvas has them, and what that puts
  /// laid in [mode] in the space the steps are laid in, as a row is
  /// (`GpuPlan.closeRow`) — where that is another ([_space]), and [buffer]
  /// wears any.
  ///
  /// A folder's blur spreads in the canvas's pixels, and its masks and its
  /// own map lie there: in the space of a posed row that reads the folder
  /// as its map they would spread, and lie, by that row's pose. ↩️A chain
  /// there was refused, and no frame shown
  /// (a-moved-row-cannot-read-a-folder-wearing-an-fx-as-its-map).
  void _asOnTheCanvas(
    CompositeNode<EngineRow> buffer,
    List<ResolvedLayerEffect> effects,
    int mode,
    void Function(int mode) lay,
  ) {
    final space = _space;
    if (space == null || effects.isEmpty) {
      return lay(mode);
    }
    // The row that reads it is laid, so its pose has an inverse ([_row]).
    final toCanvas = canvasToArtwork(space)!;
    plan.open();
    _space = null;
    try {
      _showing(_showsIn(toCanvas), () {
        lay(GpuBlend.normal);
        plan.closeRow(
          tiles: _tilesOf(_pixelsOf(_covers(buffer).ink)),
          inverse: gpuRowInverse(toCanvas),
          sampling: _tiles.sampling,
          columns: _tiles.columns,
          rows: _tiles.rows,
          mode: mode,
        );
      });
    } finally {
      _space = space;
    }
  }

  /// [group]'s buffer, closed at its strength in [mode] through its chain
  /// and its colour — a ghost's tint last ([CompositeGroup.tint]) — held as
  /// what [shows] is.
  void _group(
    CompositeGroup<EngineRow> group,
    int mode,
    _Reads reads,
    CompositeNode<EngineRow> shows,
  ) {
    final handed = _handing(
      group.effects,
      holds: () => _coveredBy(group.children),
      reads: reads,
    );
    _within(shows, handed, () {
      plan.open();
      _under(handed, () {
        _lay(group.children);
        _cutBy(
          masksOf(group.effects, paper: paper),
          over: () => handed.covers.ink,
        );
      });
      final (:chain, keys: _, :colour) = _chainOf(handed);
      plan.close(
        opacity: strengthOf(group.opacity),
        mode: mode,
        chain: chain,
        matrix: _matrixOf(_tinted(colour, group.tint)),
      );
      return chain;
    });
  }

  /// What [passing] holds, laid over what lies below it and mixed with that
  /// at its strength: in a buffer that starts as what is there — or, where
  /// its members hold what lies below, on nothing, over that laid by itself
  /// ([CompositePassing.without]).
  void _passing(CompositePassing<EngineRow> passing) {
    if (passing.without case final below?) {
      _lay(below);
      plan.open();
    } else {
      plan.openCopy();
    }
    _lay(passing.members);
    plan.closeMixed(strengthOf(passing.opacity));
  }

  /// [cel]'s layers — a cel of several ([CompositeGroup.placement]) — laid
  /// in [mode] as a row's picture is ([_picture]): one picture in the cel's
  /// own space, its masks and its chain there, then its pose. None where
  /// that collapses it.
  void _celOfSeveral(
    CompositeGroup<EngineRow> cel,
    int mode,
    _Reads reads,
    CompositeNode<EngineRow> shows,
  ) {
    final pose = _poseOf(cel.placement);
    if (pose == null) {
      return;
    }
    final handed = _handing(
      cel.effects,
      holds: () => _inItsOwn(cel, () => _coveredBy(cel.children)),
      reads: reads,
      space: pose.space,
    );
    _within(shows, handed, () {
      final (:chain, keys: _, :colour) = _chainOf(handed);
      _under(handed, () {
        plan.open();
        _inItsOwn(cel, () => _lay(cel.children));
        _cutBy(
          masksOf(cel.effects, paper: paper),
          over: () => handed.covers.ink,
        );
      });
      _closedAsARow(handed, pose, mode, (
        chain: chain,
        matrix: _matrixOf(_tinted(colour, cel.tint)),
        opacity: strengthOf(cel.opacity),
      ));
      return chain;
    });
  }

  /// [lay] in [cel]'s own space, where what lies on the canvas as the cel
  /// does is not moved at all ([_inSpace]).
  T _inItsOwn<T>(CompositeGroup<EngineRow> cel, T Function() lay) {
    final outer = (space: _space, lies: _celLies);
    _space = null;
    _celLies = cel.placement;
    try {
      return lay();
    } finally {
      _space = outer.space;
      _celLies = outer.lies;
    }
  }

  /// The open buffer, the row's picture its chain was [handed], closed as
  /// the row lies ([pose]) through what lays it.
  void _closedAsARow(
    _Handed handed,
    _RowPose pose,
    int mode,
    ({int? chain, int? matrix, int opacity}) through,
  ) => plan.closeRow(
    chain: through.chain,
    tiles: through.chain == null
        ? _tilesOf(_pixelsOf(handed.covers.ink))
        : null,
    inverse: pose.posed,
    sampling: _tiles.sampling,
    columns: _tiles.columns,
    rows: _tiles.rows,
    mode: mode,
    matrix: through.matrix,
    opacity: through.opacity,
  );

  /// [lay] — what lays the picture [handed] — where what its chain reads of
  /// that to make what is asked of it may be seen.
  void _under(_Handed handed, void Function() lay) => _showing(
    handed.steps.draws
        ? _onSquares(handed.steps.takes(handed.asked.shows))
        : handed.asked.shows,
    lay,
  );

  /// [colour] — what a chain's colour folds to — with an onion ghost's
  /// [tint] LAST, over the finished pixel: the ghost is the row as the
  /// screen shows it, in the peg's colour (onionTintColorMatrix). A row's
  /// and a numbered ghost's group's alike.
  static List<double>? _tinted(List<double>? colour, int? tint) =>
      switch ((colour, tint)) {
        (_, null) => colour,
        (null, final tint?) => onionTintColorMatrix(tint),
        (final colour?, final tint?) => composeColorMatrices(
          onionTintColorMatrix(tint),
          colour,
        ),
      };

  /// [adjustment]'s scope, closed through its grade at its mix, held as
  /// what [shows] is.
  void _adjustment(
    CompositeAdjustment<EngineRow> adjustment,
    _Reads reads,
    CompositeNode<EngineRow> shows,
  ) {
    final handed = _handing(
      adjustment.effects,
      holds: () => _coveredBy(adjustment.children),
      reads: reads,
    );
    _within(shows, handed, () => _graded(adjustment, handed));
  }

  /// [adjustment]'s scope, laid and closed through its grade, [handed] it:
  /// the chain it is closed through, if any.
  int? _graded(CompositeAdjustment<EngineRow> adjustment, _Handed handed) {
    final CompositeAdjustment(:children, :effects, :mix) = adjustment;
    plan.open();
    _under(handed, () => _lay(children));
    if (masksOf(effects, paper: paper) case final masks when masks.isNotEmpty) {
      return _gradedInside(masks, mix, handed);
    }
    // A mix is no fade (R6b): half strength is half a grade, never a
    // half-transparent stack. A colour's is folded into its matrix, a grade
    // of that strength, and a chain's is its last op: what it put laid
    // against the scope it ran on (chainMix). ↩️The Flutter routes
    // crossfaded it in a buffer, a `1 − mix` pass with the graded one
    // ADDED — src-over had compounded a translucent scope's alpha (a 50 %
    // layer under a 50 % mix came out at 62.5 %) — till the Flutter chain
    // went (the-flutter-fx-chain-is-a-second-chain). ↩️The engine's close
    // then crossfaded it so, two passes of bytes, till the mix became the
    // chain's, on the 16-bit scale and rounded once (I-226 ②: the effect
    // opacity every effect is to have mixes by the same law).
    if (resolveColorOnlyMatrix(effects) case final colour? when mix < 1) {
      plan.close(
        mode: GpuBlend.normal,
        matrix: _matrixOf(lerpColorMatrixFromIdentity(colour, mix)),
      );
      return null;
    }
    final (:chain, keys: _, :colour) = _chainOf(handed);
    if (chain != null && mix < 1) {
      plan.chainMix(chain, strengthOf(mix), head: true);
    }
    plan.close(mode: GpuBlend.normal, chain: chain, matrix: _matrixOf(colour));
    return chain;
  }

  /// The scope just laid, closed through the grade [handed] it at as much
  /// of its [mix] as [masks] leave of each pixel: what they leave out is the
  /// scope as it is — After Effects' adjustment layer with a mask. The mix
  /// is its chain's last op, by the picture the masks draw (`chainMix`'s
  /// `by`), so its colour is the chain's too.
  int? _gradedInside(List<MaskCut> masks, double mix, _Handed handed) {
    final (chain: ran, keys: _, :colour) = _chainOf(handed);
    final graded = handed.runsOver;
    final chain =
        ran ??
        (colour == null || colorMatrixIsIdentity(colour) || graded.isEmpty
            ? null
            : _chainLaid([
                (chain) => plan.chainMatrix(chain, colour),
              ], _pixelsOf(graded)));
    if (chain != null) {
      final first = plan.steps;
      plan.open();
      _cover(masks, over: _pixelsOf(graded));
      plan
        ..close(mode: GpuBlend.normal)
        ..chainMix(
          chain,
          strengthOf(mix),
          head: true,
          by: plan.mapDrawn(first, channel: GpuMapChannel.alpha, focal: 0),
        );
    }
    plan.close(mode: GpuBlend.normal, chain: chain);
    return chain;
  }

  /// What the open buffer holds, which [over] answers the rect of, cut by
  /// [masks] ([_cover]) — by nothing where there are none.
  void _cutBy(List<MaskCut> masks, {required ui.Rect Function() over}) {
    if (masks.isEmpty) {
      return;
    }
    plan.open();
    _cover(masks, over: _pixelsOf(over()));
    plan.closeMatte(luminance: false, inverted: false);
  }

  /// [masks] laid in the open buffer, how much they leave of each pixel the
  /// alpha of white, over the pixels [over] of what they cut: each joined
  /// to those before it by its mode, the first to the whole where it does
  /// not add — After Effects' order.
  void _cover(List<MaskCut> masks, {required (int, int, int, int) over}) {
    if (masks.first.mode != MaskMode.add) {
      _whole(over);
    }
    for (final mask in masks) {
      switch (mask.mode) {
        case MaskMode.add:
          _masked(mask, over: over);
        case MaskMode.subtract || MaskMode.intersect:
          plan.open();
          _masked(mask, over: over);
          plan.closeMatte(
            luminance: false,
            inverted: mask.mode == MaskMode.subtract,
          );
      }
    }
  }

  /// Opaque white over the pixels [over].
  void _whole((int, int, int, int) over) {
    final (left, top, right, bottom) = over;
    if (left < right && top < bottom) {
      plan.solid(_TileLaying._opaque, left, top, right, bottom);
    }
  }

  /// What [mask] covers alone, at its opacity: its picture, or what that
  /// leaves of the whole where it is inverted ([_cover] has the rest).
  void _masked(MaskCut mask, {required (int, int, int, int) over}) {
    final opacity = strengthOf(mask.opacity);
    if (!mask.inverted) {
      _plate(mask, opacity: opacity);
      return;
    }
    plan.open();
    _whole(over);
    plan.open();
    _plate(mask);
    plan
      ..closeMatte(luminance: false, inverted: true)
      ..close(mode: GpuBlend.normal, opacity: opacity);
  }

  /// [mask]'s picture ([EngineMaskPlates]) laid at [opacity], its edge
  /// faded by the app's one softness ([GaussianBlur.soft]), as far as its
  /// feather goes and may be seen.
  void _plate(MaskCut mask, {int opacity = 65535}) {
    final reach = mask.feather;
    final within = _boardOf(reach.ceil());
    final tiles = EngineMaskPlates.of(mask, within: within);
    if (tiles.isEmpty) {
      return;
    }
    final feather = GaussianBlur.soft(reach);
    final laid = tileCoordsWorldRect(tiles.keys, gpuTileSide)!;
    int? chain;
    if (reach > 0) {
      final fades = CompositeEffectPlan.of(feather);
      final covers = (stands: laid, ink: laid);
      final asked = _askedOf(fades, covers, _shows, moves: true);
      final over = fades.runsOver(laid, stands: laid, shows: asked.shows);
      if (over.isEmpty) {
        return;
      }
      final picture = _pixelsOf(over);
      final drawn = _cutTo(picture, _pixelsOf(laid));
      chain = _chainLaid([
        _paintedOp(
          feather,
          reads: drawn,
          puts: _drawnBy(feather, drawn, picture),
        ),
      ], picture);
      // Under a node whose own put is kept it is not run, and a hold named
      // there would stand beside that one with nothing to lay it.
      if (!_underAHold) {
        _heldUnder(chain!, (
          outline: mask.outline,
          expansion: mask.expansion,
          feather: mask.feather,
          within: within,
          asked: asked.whole ? null : asked.shows,
        ));
      }
    }
    _tiles.lay(
      _tiles.setOf(tiles, tiles),
      null,
      GpuBlend.normal,
      chain: chain,
      opacity: opacity,
    );
  }

  /// The tiles the widest pasteboard of [paper] lies on, grown by [reach]
  /// pixels: as far as a mask is drawn — one box for every frame and every
  /// row, so a plate is kept whatever is drawn under it.
  TileBox _boardOf(int reach) {
    final board = PasteboardWall(
      CanvasSize(width: paper.width.ceil(), height: paper.height.ceil()),
      PasteboardReach.whole,
    ).rect;
    final (x0, y0, columns, rows) = _tilesOf(
      _pixelsOf(board.inflate(reach.toDouble())),
    );
    return (x0: x0, y0: y0, columns: columns, rows: rows);
  }

  /// What [node] covers, its chain run, in the space the steps are laid in
  /// ([_space]).
  // ⏳Uncut by what reads it, as the walk cut it to the view (screen-on-
  // the-engine c6): what of it lies past the view changes no pixel a run
  // puts there, only how much the chain runs over.
  Covered _covers(CompositeNode<EngineRow> node) => subtreeCovered(
    node,
    rowOf: (row) => _rowCovered(row, paper),
    inSpace: _inSpace,
    paper: paper,
  );

  /// What the buffer [children] are laid in holds, before its own chain, in
  /// the space the steps are laid in ([_space]).
  Covered _coveredBy(List<CompositeNode<EngineRow>> children) => _covers(
    CompositeGroup(
      children: children,
      opacity: 1,
      blendMode: LayerBlendMode.normal,
    ),
  );

  /// [clip]'s base and its scope opened on it, closed atop it, the two
  /// closed at the base's strength in [mode].
  void _clip(CompositeClip<EngineRow> clip, int mode) {
    plan.open();
    _node(clip.base);
    final (:opaque, :rows) = _onTheBase(clip.scope);
    plan.open(opaque: opaque);
    _lay(rows);
    plan.closeAtop();
    plan.close(opacity: strengthOf(clip.opacity), mode: mode);
  }

  /// [matted]'s row and its matte's picture drawn over it apart, closed as
  /// what cuts it, what is left closed at the row's strength in [mode].
  void _matted(CompositeMatte<EngineRow> matted, int mode) {
    plan.open();
    _node(matted.node);
    plan.open();
    _lay(matted.matte);
    plan
      ..closeMatte(
        luminance: matted.by.byLuminance,
        inverted: matted.by.inverted,
      )
      ..close(opacity: strengthOf(matted.opacity), mode: mode);
  }

  /// [row] laid in [mode] — none where its pose collapses it: its tiles,
  /// and what a hand holds over them ([EngineTiles.held]) laid there first,
  /// in its own space, as one picture — what they are once they land —,
  /// then the range a fill holds on it ([EngineTiles.mark]). Its chain is
  /// held as what [shows] is, where it names one.
  void _row(
    EngineTiles row,
    int mode,
    _Reads reads,
    CompositeNode<EngineRow>? shows,
  ) {
    final pose = _poseOf(row.placement);
    if (pose == null) {
      return;
    }
    if (row.surface.tiles.isNotEmpty || row.held.isNotEmpty) {
      final handed = _handing(
        row.effects,
        holds: () => _heldBy(row),
        reads: reads,
        space: pose.space,
      );
      _within(shows, handed, () => _picture(row, handed, mode, pose));
    }
    if (row.mark case final mark?) {
      _mark(mark, pose.posed);
    }
  }

  /// How a row that lies at [lies] is laid ([_RowPose]) — none where its
  /// pose has no inverse.
  _RowPose? _poseOf(LayerPlacement? lies) {
    final placement = _inSpace(lies);
    final inverse = switch (placement) {
      null => const GuideTransform.identity(),
      final placement => canvasToArtwork(placement),
    };
    if (inverse == null) {
      return null;
    }
    return (
      posed: gpuRowInverse(inverse),
      space: placement == null ? null : inverse,
    );
  }

  /// [mark] over the row just laid, posed by [posed] as the row is, under
  /// its mask — the plan's one ([GpuPlan.mask]): a range is held on the
  /// pen's row alone, the one row a hand's overlay is drawn over.
  void _mark(EngineMark mark, List<double> posed) {
    plan
      ..mask(mark.mask)
      ..mark(
        inverse: posed,
        sampling: _tiles.sampling,
        columns: _tiles.columns,
        rows: _tiles.rows,
        shift: (mark.shift.dx, mark.shift.dy),
        past: switch (mark.past) {
          null => null,
          DirtyRegion(
            :final left,
            :final top,
            :final rightExclusive,
            :final bottomExclusive,
          ) =>
            (left, top, rightExclusive, bottomExclusive),
        },
      );
  }

  /// [row]'s picture — its tiles and what a hand holds over them, cut by
  /// its masks — laid as the row is, by [pose], through the chain [handed]
  /// it, in [mode]: that chain, if any.
  int? _picture(
    EngineTiles row,
    _Handed handed,
    int mode,
    _RowPose pose,
  ) {
    final masks = masksOf(row.effects, paper: paper);
    // Its tiles alone, laid as they are stored.
    final alone = row.held.isEmpty && masks.isEmpty;
    // Its chain runs on its own picture, as far as it paints past what is
    // drawn there, and is cut there, before its pose; the rows it reads
    // drawn there too, under its pose undone. ↩️As the Flutter chain ran it
    // (`steppedForChain`, `rowsUnderPlacement`) till it went
    // (the-flutter-fx-chain-is-a-second-chain).
    final (:chain, :keys, :colour) = _chainOf(
      handed,
      keysOnTheRow: alone,
      keyedBy: row.keyedBy,
      // The range a fill holds is laid after the row, never into its
      // picture ([_row]): only what a hand holds goes in with the cel — and
      // its masks, which are of its effects a step's source names
      // ([_stepSourceOf]).
      source: row.held.isEmpty ? row.surface : null,
    );
    final matrix = _matrixOf(_tinted(colour, row.tint));
    final opacity = strengthOf(row.opacity);
    if (alone) {
      plan.row(
        set: _tiles.setOf(row.lineage, row.surface.tiles, row: row),
        keys: keys,
        chain: chain,
        inverse: pose.posed,
        sampling: _tiles.sampling,
        columns: _tiles.columns,
        rows: _tiles.rows,
        mode: mode,
        matrix: matrix,
        opacity: opacity,
      );
      return chain;
    }
    final ink = handed.covers.ink;
    _under(handed, () => _openPicture(row, masks, over: ink));
    _closedAsARow(
      handed,
      pose,
      mode,
      (chain: chain, matrix: matrix, opacity: opacity),
    );
    return chain;
  }

  /// [row]'s picture laid in a buffer of its own, which is left open — its
  /// tiles, what a hand holds over them, and [masks] cutting both over the
  /// pixels [over] of it.
  void _openPicture(
    EngineTiles row,
    List<MaskCut> masks, {
    required ui.Rect over,
  }) {
    plan.open();
    final tiles = row.surface.tiles;
    if (tiles.isNotEmpty) {
      _tiles.lay(
        _tiles.setOf(row.lineage, tiles, row: row),
        null,
        GpuBlend.normal,
      );
    }
    for (final held in row.held) {
      _tiles.layHeld(held, row.surface.pasteboard);
    }
    _cutBy(masks, over: () => over);
  }

  /// [matrix] added to the plan, or none.
  int? _matrixOf(List<double>? matrix) =>
      matrix == null || colorMatrixIsIdentity(matrix)
      ? null
      : plan.matrix(matrix);

  /// What [handed]'s effects lay where a draw takes them over what they are
  /// handed, in its space: the chain their steps run on its picture, reading
  /// the rows they are handed, then the Gaussians the draw carries — none
  /// where nothing past colour changes a pixel — and the colour after them:
  /// their last op, or where nothing runs, the colour the draw lays it
  /// through.
  ///
  /// Its picture is what of all it stands for the chain draws on, of what is
  /// asked of it ([CompositeEffectPlan.runsOver]): past it all is clear, or
  /// is seen by no one, and no op runs there.
  /// ↩️It was all it stands for, the canvas and every tile past it,
  /// however little of it was drawn on — 🔬a blur of 60 at half its opacity
  /// over a cel drawn on 6 × 9 tiles of 2340 × 1654, 27.4 ms a frame, 11.5
  /// once its Gaussian read what was drawn alone, 8.6 with its picture no
  /// larger (Surface Pro 11, 2026-12-23).
  ///
  /// A step rasters on the picture, so what it makes is cut there. A
  /// Gaussian reads what is drawn so far and puts as far past it as it
  /// reaches ([_drawnBy]), the last as far as the picture goes: what is
  /// clear round the ink is run over by none that does not reach it.
  /// ↩️Each read and put from the picture's end, from when a folder's was
  /// what its rows stood for alone and only what drew it grew it: the
  /// reach counted twice.
  ///
  /// A chain that is one run of keys, [keysOnTheRow], is the row's own
  /// keys instead — keyed on its stored bytes as the chain's op keys them,
  /// with no chain's picture between (kernels/chain): a row's leading keys,
  /// its whole chain or before its colour (`celSourceKeys`).
  ///
  /// [keyedBy] is a run of keys before them all ([EngineTiles.keyedBy]):
  /// the row's own keys where nothing else keys it, else the chain's first
  /// op — never one run with the chain's keys, whose restores would give
  /// back what it took.
  ///
  /// [source] is what the picture is made of where nothing else goes into
  /// it — a row's surface, nothing held over it — and so what its first
  /// plug-in's step reads is made of ([PluginStepSource]).
  ({int? chain, int? keys, List<double>? colour}) _chainOf(
    _Handed handed, {
    bool keysOnTheRow = false,
    List<KeyRgbaTables> keyedBy = const [],
    Object? source,
  }) {
    final steps = handed.steps;
    final carried = paintedEffectsOf(steps.finalEffects, paper: paper);
    final colour = _laidThrough(carried);
    final pastColour = carried.length - (colour == null ? 0 : 1);
    if (_withoutAChain(
      steps,
      pastColour: pastColour,
      keysOnTheRow: keysOnTheRow,
      keyedBy: keyedBy,
    ) case (:final keys)) {
      return (chain: null, keys: keys, colour: colour);
    }
    final over = handed.runsOver;
    // A folder's whose rows their poses all scale to nothing, or one that
    // shows nowhere.
    if (over.isEmpty) {
      return (chain: null, keys: null, colour: colour);
    }
    final keyedFirst = keyedBy.isNotEmpty;
    final chain = _chainLaid([
      if (keyedFirst) (chain) => plan.chainKeys(chain, _keyRunOf(keyedBy)),
      ..._opsOfAll(
        handed,
        // A picture keyed first is no longer what the source holds.
        source: keyedFirst ? null : source,
        carried: carried.take(pastColour),
      ),
    ], _pixelsOf(over));
    return (chain: chain, keys: null, colour: _colourAfter(chain, colour));
  }

  /// The ops of [handed]'s steps over the picture its chain runs over, and
  /// of [carried] after them, each reading what is drawn by the one before
  /// it; [source] what the picture is made of, where it says ([_chainOf]).
  List<void Function(int chain)> _opsOfAll(
    _Handed handed, {
    required Object? source,
    required Iterable<PaintedEffect> carried,
  }) {
    final _Handed(:steps, :effects, :space, :reads, runsOver: over) = handed;
    final picture = _pixelsOf(over);
    final madeOf = _MadeOf(effects, source);
    // Where what is drawn so far lies: all the picture where none of it does,
    // which a draw that shows what is clear draws on.
    var drawn = switch (over.intersect(handed.covers.ink)) {
      final ink when ink.isEmpty => picture,
      final ink => _pixelsOf(ink),
    };
    final ops = <void Function(int chain)>[];
    void paint(Iterable<PaintedEffect> painted) {
      for (final each in painted) {
        final read = drawn;
        drawn = _drawnBy(each, read, picture);
        ops.add(_paintedOp(each, reads: read, puts: drawn));
      }
    }

    for (final step in steps.preSteps) {
      final lead = step.lead;
      if (lead case ShadedEffect(:final effect) || ToldEffect(:final effect)
          when effectReadsRow(effect) != null) {
        madeOf.last = null;
      }
      if (lead != null) {
        drawn = _drawnBy(lead, drawn, picture);
      }
      switch (_apartOf(lead, picture, space: space, reads: reads)) {
        case (:final effect, :final run):
          final ran = run(madeOf.readBy(effect, _stepSourceOf));
          ops.addAll(ran.ops);
          madeOf.last = ran.made;
        case null:
          final row = switch (lead) {
            ToldEffect(:final effect) => _drawnOf(effect, reads, space),
            _ => null,
          };
          ops.addAll(
            _opsOf(
              lead,
              drawn,
              // Its rows laid as it is met, over all it puts.
              row: row == null ? null : _mapDrawn(row, drawn),
            ),
          );
      }
      paint(paintedEffectsOf(step.then, paper: paper));
    }
    paint(carried);
    return ops;
  }

  /// The colour the draw lays what it carries through: [carried]'s last
  /// alone. One before it stands apart because it is cut to what shows first
  /// (a layer colour's, `_ColourPart.ofWhatShows`), and an op of the chain
  /// cuts it.
  static List<double>? _laidThrough(List<PaintedEffect> carried) =>
      switch (carried.lastOrNull) {
        PaintedColour(:final matrix) => matrix,
        _ => null,
      };

  /// [colour] after [chain] run as its last op where it runs one, and so
  /// none left for the row; else the row's own.
  ///
  /// 🗣️I-226-Q1 (유저 2026-12-16): 「공통 바닥부터」 — fx 사이 16bit 이상:
  /// so a blur before it hands it the pixels unrounded (kernels/chain) —
  /// between tiles the same bytes the row's matrix lays. ↩️It was the row's
  /// matrix, as the walk's draw took its colour filter after its image
  /// filter (36b200879).
  List<double>? _colourAfter(int? chain, List<double>? colour) {
    if (chain == null || colour == null || colorMatrixIsIdentity(colour)) {
      return colour;
    }
    plan.chainMatrix(chain, colour);
    return null;
  }

  /// What [steps] — [pastColour] of them carried by the draw before its
  /// last colour, its Gaussians and their mixes — lay with no chain's picture
  /// between: nothing, or a run of keys the row takes as its own where
  /// [keysOnTheRow] — [keyedBy] where nothing past colour follows, the
  /// chain's keys where they are all of it and nothing keys
  /// the row first. Null where they need a chain.
  ({int? keys})? _withoutAChain(
    CompositeEffectPlan steps, {
    required int pastColour,
    required bool keysOnTheRow,
    required List<KeyRgbaTables> keyedBy,
  }) {
    final keyedFirst = keyedBy.isNotEmpty;
    if (pastColour > 0) {
      return null;
    }
    if (steps.preSteps.isEmpty && (!keyedFirst || keysOnTheRow)) {
      return (keys: keyedFirst ? _keyRunOf(keyedBy) : null);
    }
    if (steps.preSteps case [
      CompositeEffectStep(lead: KeyRun(:final keys), then: []),
    ] when keysOnTheRow && !keyedFirst) {
      return (keys: _keysOf(keys));
    }
    return null;
  }

  /// [ops] on a chain of the plan over [picture] — none where there is
  /// nothing to lay.
  int? _chainLaid(
    List<void Function(int chain)> ops,
    (int, int, int, int) picture,
  ) {
    if (ops.isEmpty) {
      return null;
    }
    final (x0, y0, columns, rows) = _tilesOf(picture);
    final chain = plan.chain(x0, y0, columns, rows);
    for (final op in ops) {
      op(chain);
    }
    return chain;
  }

  /// [chain] held as what puts [shown] ([ChainHolding]), where anything is
  /// held.
  void _heldUnder(int chain, Object shown) {
    if (holding case (:final under, shownBy: _, keeps: _)) {
      final (:held, :id) = under(shown);
      plan.chainHeld(chain, held, id);
    }
  }

  /// The op [painted] lays on a chain: a colour, or a law of one pixel over
  /// its tiles — what is clear showing as it makes it on the paper alone —,
  /// a Gaussian reading [reads] and putting [puts], or what the one before
  /// made laid with an earlier picture — a glow, a mix.
  void Function(int chain) _paintedOp(
    PaintedEffect painted, {
    required (int, int, int, int) reads,
    required (int, int, int, int) puts,
  }) => switch (painted) {
    PaintedColour(:final matrix) => (chain) => plan.chainMatrix(chain, matrix),
    PaintedByPixel() => (chain) {
      final (law, words) = _lawOf(painted);
      plan.chainColour(chain, law, words);
    },
    WayBlur() => (chain) => _blurred(
      chain,
      painted,
      reads: reads,
      puts: puts,
    ),
    PaintedBright(:final words) => (chain) =>
        plan.chainColour(chain, GpuColourLaw.bright, words),
    PaintedCast(:final cast) => (chain) =>
        plan.chainColour(chain, GpuColourLaw.cast, cast.words),
    PaintedPlaced(:final law) => (chain) =>
        plan.chainColour(chain, GpuColourLaw.placed, law.words),
    PaintedInLab() => (chain) =>
        plan.chainColour(chain, GpuColourLaw.inLab, oklabWords),
    PaintedHeight() => (chain) =>
        plan.chainColour(chain, GpuColourLaw.height, _paperWords),
    PaintedRound(:final law) => (chain) => plan.chainColour(
      chain,
      _roundLaw(law.kind),
      [if (law.holdsThePaper) ..._paperWords, ...law.words],
    ),
    PaintedMatteAlone(:final matte) => (chain) {
      final (law, words) = _lawOf(matte, alone: true);
      plan.chainColour(chain, law, words);
    },
    PaintedOnEarlier(:final back) => (chain) {
      final (law, words) = _laysOf(painted);
      plan.chainLays(chain, law, words, back: back);
    },
    PaintedMix(:final share, :final back) => _mixed(share, back: back),
  };

  /// The engine's law [painted] lays the two pictures by, and what it reads
  /// of it.
  (GpuLaysLaw, List<int>) _laysOf(PaintedOnEarlier painted) =>
      switch (painted) {
        PaintedAsOpaque() => (GpuLaysLaw.matte, const [0]),
        PaintedCut() => (GpuLaysLaw.matte, const [1]),
        PaintedBevel(:final words) => (GpuLaysLaw.bevel, words),
        PaintedRelief(:final words) => (
          GpuLaysLaw.relief,
          [...words, ..._paperWords],
        ),
        PaintedRough() => (
          GpuLaysLaw.rough,
          painted.on(paper).words(alone: _operationOf(null)),
        ),
        PaintedApart(:final words) => (GpuLaysLaw.apart, words),
        PaintedTaken(:final colours, :final onThePaper) => (
          GpuLaysLaw.taken,
          [colours, ...onThePaper ? _paperWords : _everywhere],
        ),
        PaintedGlow(:final operation, :final light) => (
          GpuLaysLaw.glow,
          [_operationOf(operation), ...light],
        ),
        PaintedOver() => (GpuLaysLaw.over, const []),
      };

  /// The engine's law [painted] is, and what it reads of it — of a matte,
  /// put on its picture or [alone].
  (GpuColourLaw, List<int>) _lawOf(
    PaintedByPixel painted, {
    bool alone = false,
  }) =>
      switch (painted) {
        PaintedLaw(:final law) => (_engineLaw(law.kind), law.words),
        PaintedTables(:final tables) => (
          GpuColourLaw.tables,
          [...tables.words, ..._paperWords, if (tables.inWholeBytes) 1 else 0],
        ),
        PaintedShift(:final shift) => (
          GpuColourLaw.shift,
          [...shift.words, ..._paperWords],
        ),
        PaintedGradient() => (GpuColourLaw.gradient, painted.on(paper).words),
        PaintedPattern(:final laying, :final colour) => (
          GpuColourLaw.pattern,
          painted.on(paper).words(
            blend: _operationOf(laying.over),
            colour: colour,
            share: laying.share,
            paper: _paperWords,
          ),
        ),
        PaintedLines(:final laying, :final colour) => (
          GpuColourLaw.streaks,
          painted.on(paper).words(
            blend: _operationOf(laying.over),
            colour: colour,
            share: laying.share,
            paper: _paperWords,
          ),
        ),
        PaintedBeam(:final over) => (
          GpuColourLaw.beam,
          painted.on(paper).words(blend: _operationOf(over), paper: _paperWords),
        ),
        PaintedWithin() => _withinLaw(painted),
        PaintedSolid(:final over, :final colour, :final shares) => (
          GpuColourLaw.solid,
          [_blendOf(over), colour, shares.solid, shares.source, ..._paperWords],
        ),
        PaintedNoise(:final noise) => (GpuColourLaw.noise, noise.words),
        PaintedHalftone() => (GpuColourLaw.screened, painted.on(paper).words),
        PaintedUnmult(:final unmult) => (GpuColourLaw.unmult, unmult.words),
        PaintedRim() => (GpuColourLaw.rim, painted.on(paper).words),
        PaintedWipe() => (
          GpuColourLaw.wipe,
          painted.on(paper).words(alone: alone),
        ),
        PaintedBand(:final band) => (
          GpuColourLaw.band,
          [..._paperWords, if (alone) 1 else 0, ...band.words],
        ),
      };

  /// [_lawOf] of a picture of [painted]'s own within the one it is on.
  (GpuColourLaw, List<int>) _withinLaw(PaintedWithin painted) {
    final (:over, :share) = painted.laying;
    final blend = _operationOf(over);
    return switch (painted) {
      PaintedCells() => (
        GpuColourLaw.cells,
        painted.on(paper).words(blend: blend, share: share),
      ),
      PaintedClouds() => (
        GpuColourLaw.clouds,
        painted.on(paper).words(blend: blend, share: share),
      ),
      PaintedFourColors() => (
        GpuColourLaw.four,
        painted.on(paper).words(blend: blend, share: share),
      ),
    };
  }

  /// The engine's blend an effect lays its own picture by: [over] the
  /// picture, or by itself where it is none.
  int _operationOf(LayerBlendMode? over) =>
      over == null ? GpuBlend.alone : _blendOf(over);

  static GpuColourLaw _engineLaw(PixelLawKind kind) => switch (kind) {
    PixelLawKind.change => GpuColourLaw.change,
    PixelLawKind.hls => GpuColourLaw.hls,
    PixelLawKind.steps => GpuColourLaw.steps,
    PixelLawKind.greys => GpuColourLaw.greys,
    PixelLawKind.glass => GpuColourLaw.glass,
    PixelLawKind.vibrance => GpuColourLaw.vibrance,
    PixelLawKind.selective => GpuColourLaw.selective,
  };

  static GpuColourLaw _roundLaw(RoundLawKind kind) => switch (kind) {
    RoundLawKind.sharpen => GpuColourLaw.sharpen,
    RoundLawKind.edges => GpuColourLaw.edges,
    RoundLawKind.disc => GpuColourLaw.disc,
    RoundLawKind.depth => GpuColourLaw.depth,
    RoundLawKind.covered => GpuColourLaw.covered,
  };

  /// The paper's left, top, right and bottom, as a law takes them: after its
  /// own words one that shows what is clear, on the paper alone; before them
  /// one that holds the paper's edge past it.
  List<int> get _paperWords {
    final (left, top, right, bottom) = _pixelsOf(paperOnWholePixels(paper));
    return [left, top, right, bottom];
  }

  /// A rectangle that holds every pixel, as [_paperWords] says one.
  static const _everywhere = [
    -0x80000000,
    -0x80000000,
    0x7fffffff,
    0x7fffffff,
  ];

  /// [blur] on [chain] — the Gaussian itself over the whole pixels each way
  /// reaches, its boxes, or the most or the least of its square — reading
  /// [reads] and putting [puts].
  void _blurred(
    int chain,
    WayBlur blur, {
    required (int, int, int, int) reads,
    required (int, int, int, int) puts,
  }) {
    final (x, y) = blur.wholeReach;
    final edge = _edgeOf(blur.edge);
    switch (blur) {
      case GaussianBlur(:final sigmaX, :final sigmaY):
        plan.chainGaussian(
          chain,
          across: (sigma: sigmaX, reach: x),
          down: (sigma: sigmaY, reach: y),

          picture: reads,
          edge: edge,
          puts: puts,
        );
      case BoxBlur(:final radii, :final times):
        plan.chainBoxes(
          chain,
          radii: radii,
          times: times,
          picture: reads,
          edge: edge,
          puts: puts,
        );
      case ExtremeSquare(
        :final reach,
        :final most,
        :final andBack,
        :final channels,
      ):
        plan.chainExtremes(
          chain,
          reaches: reach,
          what: channels.word | (most ? 1 : 0) | (andBack ? 32 : 0),
          picture: reads,
          edge: edge,
          puts: puts,
        );
    }
  }

  /// The ops [lead] lays over the [picture] it draws in of its chain's
  /// ([_leadOpsOf]) — and what they made laid over what they were handed
  /// where its effect lays less than all of it
  /// ([ResolvedLayerEffect.effectOpacity]): one op each. [row] is the plan's
  /// map of the row that tells it, where one does ([ToldEffect]).
  List<void Function(int chain)> _opsOf(
    EffectStepLead? lead,
    (int, int, int, int) picture, {
    int? row,
  }) {
    final ops = _leadOpsOf(lead, picture, row: row);
    final share = switch (lead) {
      ShadedEffect(:final effect) ||
      PaperEdgeEffect(:final effect) ||
      MosaicEffect(:final effect) ||
      MedianEffect(:final effect) ||
      ToldEffect(:final effect) => effect.effectOpacity,
      MovedEffect(:final share) => share,
      _ => 1.0,
    };
    return ops.isEmpty || share >= 1
        ? ops
        : [...ops, _mixed(share, back: ops.length)];
  }

  /// What the op before it made laid over what the op [back] before was
  /// handed at [share] of it ([PaintedMix]).
  void Function(int chain) _mixed(double share, {int back = 1}) =>
      (chain) => plan.chainMix(chain, strengthOf(share), back: back);

  /// The ops [lead] lays — none for none, nor where it changes no pixel
  /// there. A step run apart lays none here: it is met before, and mixes
  /// what it made itself ([_apartOf]).
  List<void Function(int chain)> _leadOpsOf(
    EffectStepLead? lead,
    (int, int, int, int) picture, {
    required int? row,
  }) => switch (lead) {
    null => const [],
    KeyRun(:final keys) => [(chain) => plan.chainKeys(chain, _keysOf(keys))],
    // In the chain's own pixels, as its plate and its paper are.
    ShadedEffect(:final effect, :final passes) => switch (passes) {
      [] => const [],
      [IrisGatherPass()] => throw StateError('a camera lens blur runs apart'),
      _ => [
        (chain) => _line(
          chain,
          passes.cast<LineBoxPass>(),
          BlurEdge.of(effect),
          picture,
        ),
      ],
    },
    PaperEdgeEffect(:final made) => [
      for (final each in made)
        if (each is WayBlur)
          (chain) => _onThePaper(chain, each, picture)
        else
          _paintedOp(each, reads: picture, puts: picture),
    ],
    MosaicEffect(:final across, :final down, :final sharp) => [
      (chain) => plan.chainMosaic(
        chain,
        _pixelsOf(paperOnWholePixels(paper)),
        blocks: (across, down),
        sharp: sharp,
      ),
    ],
    MedianEffect(:final reach, :final onAlpha) => [
      (chain) => plan.chainMedian(
        chain,
        _pixelsOf(paperOnWholePixels(paper)),
        reach: reach,
        onAlpha: onAlpha,
      ),
    ],
    final MovedEffect moved => [(chain) => _moved(chain, moved)],
    ToldEffect(:final law) => [
      if (row != null) (chain) => _told(chain, law, by: row),
    ],
    PluginEffect() => throw StateError('a plug-in runs apart'),
  };

  /// What a step's input is made of: [source], the [before] effects run
  /// over it since, and where they take a change of it.
  PluginStepSource _stepSourceOf(
    Object source,
    List<ResolvedLayerEffect> before,
  ) => (
    source: source,
    before: before,
    past: resolveCompositeEffectPlan(before, paper: paper).past,
  );

  /// [effect]'s step run apart — a plug-in's, a lens blur's — over
  /// [picture] as the chain has come to it, a round of the plan each
  /// ([plugins], 🗣️I-132-Q34 a): what it made laid in place of what came
  /// before it once it has, the chain read there till then through the op
  /// [meets] gives — its step's input what it makes of that read. As if
  /// off where no route waits for it; met by none under a hold
  /// ([_underAHold]). [from] says what the picture is made of, where the
  /// plan can say; `made` is what it made, once it has, put where it is
  /// ([StepMade]): a plug-in's tiles where they lie in the pool, a lens
  /// blur's picture as the engine holds it.
  ///
  /// 🚨WHAT IT READS IS MET BEFORE IT (캔버스 베이스 2026-12-18): its step's
  /// input is what [meets] gives with the read — a blur map's rows laid
  /// then, their own steps met ahead of the step that reads them, as a step
  /// met later in a chain is run over what the one before made
  /// (`FxPluginStages`). ↩️Laid with the chain's ops till then, after it: a
  /// lens over a map whose row runs a plug-in ran first, over the map with
  /// the plug-in off, and what it made so was kept.
  _Apart _stepApart(
    ResolvedLayerEffect effect,
    (int, int, int, int) picture, {
    required _Meets meets,
    PluginStepSource? from,
  }) {
    final plugins = this.plugins;
    if (plugins == null) {
      _stepsOff += 1;
      return (ops: const [], made: null);
    }
    if (_underAHold) {
      plugins.steps.held(effect);
      return (ops: [plan.chainStepHeld], made: null);
    }
    final (left, top, right, bottom) = picture;
    final (:reads, :input) = meets(
      GpuChainRead(plugins.composite.engine),
      plugins,
    );
    final step = plugins.steps.stepOf(
      effect,
      input,
      width: right - left,
      height: bottom - top,
      paper: paper.shift(ui.Offset(-left.toDouble(), -top.toDouble())),
      ofThePensFrame: plugins.ofThePensFrame,
      shown: _shown,
      from: from,
    );
    final made = step.made;
    if (!step.ran || made == null) {
      // Drawn as if off: a picture to hold is one each of whose steps drew
      // — what a step under a hold is told ([PluginSteps.held]).
      _stepsOff += 1;
      return (ops: [if (!step.ran) reads], made: null);
    }
    return (
      ops: [
        switch (made) {
          LandedStep(:final tiles) => (chain) => plan.chainPut(
            chain,
            _tiles.setOrNone(EngineTileLedger.landedCel, tiles),
          ),
          HeldStep(made: final held) => (chain) => plan.chainMade(chain, held),
        },
      ],
      made: made,
    );
  }

  /// [effect]'s plug-in's step ([_stepApart]): the host's, over the chain's
  /// picture straight and rounded as its SDK reads it, and the rows its
  /// layer values name.
  _StepRun _pluginStep(
    ResolvedLayerEffect effect,
    (int, int, int, int) picture,
  ) {
    final (left, top, right, bottom) = picture;
    // Its first pixel from the paper's, on whole pixels as the plug-in
    // runs over them.
    final fromThePaper = (
      left: (left - paper.left).round(),
      top: (top - paper.top).round(),
    );
    return (from) => _stepApart(
      effect,
      picture,
      from: from,
      meets: (read, plugins) => (
        // Its rows are their own pixels, no step's (🗣️I-132-Q32 b): laid
        // with the op, only where the step is still to run.
        reads: (chain) => plan.chainRead(
          chain,
          read,
          rows: [
            for (final (:lineage, :tiles) in plugins.steps.rowsOf(effect))
              _tiles.setOrNone(lineage, tiles),
          ],
        ),
        input: EngineFxPluginInput(
          read,
          picture: (
            left: fromThePaper.left,
            top: fromThePaper.top,
            width: right - left,
            height: bottom - top,
          ),
          paperOnTheGrid: (left - fromThePaper.left, top - fromThePaper.top),
          paper: CanvasSize(
            width: paper.width.round(),
            height: paper.height.round(),
          ),
        ),
      ),
    );
  }

  /// [effect]'s camera lens blur — [gather], its iris gathered out of its
  /// row sums, the engine lens blur's own — run apart ([_stepApart]) over
  /// [picture], the paper it repeats past it cut to the picture, laid
  /// against what it read at its effect's opacity ([LensStepInput]): its
  /// read keeps the picture unrounded and the blur map the row [drawn]
  /// draw. Where none draw it, the row it names is none of the cut's, and
  /// it blurs at its whole radius ([IrisGatherPass.unmapped]).
  ///
  /// 🗣️lens-blur-sends-every-band-in-one-submit-Q1 a (유저 2026-12-18):
  /// 「렌즈도 플러그인처럼 따로 돈다(항상)」 — 🔬Galaxy Tab, a lens of radius
  /// 497.7 laid in the chain held the engine 16 s, past 30 with a fringe:
  /// an ANR, and the device dropped (검증/메인PC 12-18). ↩️Laid in the chain
  /// (`GpuPlan.chainLens`) till then.
  _StepRun _lensStep(
    ResolvedLayerEffect effect,
    IrisGatherPass gather,
    (int, int, int, int) picture, {
    required _Drawn? drawn,
  }) {
    final paper = gather.paper;
    final cut = paper == null ? null : _cutOf(paper.rect, picture);
    if (paper != null && cut == null) {
      return (_) => (ops: [_nothingLeft], made: null);
    }
    final IrisGatherPass(:iris, :light, :map) = drawn == null
        ? gather.unmapped
        : gather;
    final (:rotation, :halfSide, :side) = irisTurnsOf(
      sides: iris.sides,
      rotation: iris.rotation,
    );
    final lens = (
      sides: iris.sides,
      roundness: iris.roundness,
      aspect: iris.aspect,
      turn: rotation,
      halfSide: halfSide,
      side: side,
      radius: gather.radius,
      fringe: iris.fringe,
      softness: iris.softness,
      colours: iris.colours,
      // Read as the picture is stored, nothing boosted, where it reads no
      // light of its own (cameraLensBlurPasses).
      gain: light?.gain ?? 0,
      threshold: light?.threshold ?? 1,
      saturation: light?.saturation ?? 0,
      linear: light?.linear ?? false,
      preserves: light?.preserves ?? 0,
      paper: switch ((paper, cut)) {
        (final paper?, final cut?) => (rect: cut, edge: _edgeOf(paper.edge)),
        _ => null,
      },
    );
    return (from) => _stepApart(
      effect,
      picture,
      from: from,
      meets: (read, plugins) {
        // Its map's rows laid as it is met, their steps ahead of it.
        final drawnMap = switch ((map, drawn)) {
          (final map?, final drawn?) => _mapDrawn(drawn, picture, as: map),
          _ => null,
        };
        return (
          reads: (chain) =>
              plan.chainRead(chain, read, map: drawnMap, unrounded: true),
          input: LensStepInput(
            read,
            composite: plugins.composite,
            picture: picture,
            lens: lens,
            mix: strengthOf(effect.effectOpacity),
          ),
        );
      },
    );
  }

  /// [lead]'s step run apart, where it is one — a plug-in's, a camera lens
  /// blur's, its iris gathered out of its row sums: its effect, and its run
  /// over what its picture is made of ([_stepApart]).
  ({ResolvedLayerEffect effect, _StepRun run})? _apartOf(
    EffectStepLead? lead,
    (int, int, int, int) picture, {
    required LayerPlacement? space,
    required _Reads reads,
  }) => switch (lead) {
    PluginEffect(:final effect) => (
      effect: effect,
      run: _pluginStep(effect, picture),
    ),
    ShadedEffect(:final effect, passes: [final IrisGatherPass gather]) => (
      effect: effect,
      run: _lensStep(
        effect,
        gather,
        picture,
        drawn: _drawnOf(effect, reads, space),
      ),
    ),
    _ => null,
  };

  /// The row [effect] reads as [reads] draw it, in [space] — none where it
  /// reads none of them.
  static _Drawn? _drawnOf(
    ResolvedLayerEffect effect,
    _Reads reads,
    LayerPlacement? space,
  ) => switch (reads[effectReadsRow(effect)]) {
    null => null,
    final nodes => (nodes: nodes, space: space),
  };

  /// A key chain of [keys], one run of them: the tables the CPU walks
  /// them by, a set at a time ([keyRgbaTablesOf]).
  int _keysOf(List<CelColorKey> keys) => _keyRunOf(keyRgbaTablesOf(keys));

  /// One run of [tables], walked a set at a time in their order.
  int _keyRunOf(List<KeyRgbaTables> tables) {
    final run = plan.keys();
    for (final (:red, :green, :blue, :restores, :alphaMaps) in tables) {
      plan.keyRun(
        run,
        red: red,
        green: green,
        blue: blue,
        restores: restores,
        maps: alphaMaps,
      );
    }
    return run;
  }

  /// [rect], a paper on whole pixels, cut out of [picture] — or null where
  /// none of it is there, [chain] then left with nothing: the cut leaves
  /// nothing.
  (int, int, int, int)? _cutOrNothing(
    int chain,
    ui.Rect rect,
    (int, int, int, int) picture,
  ) {
    final cut = _cutOf(rect, picture);
    if (cut == null) {
      _nothingLeft(chain);
    }
    return cut;
  }

  /// [rect], a paper on whole pixels, cut out of [picture] — or null where
  /// none of it is there: the cut leaves nothing ([_nothingLeft]).
  // The one cut of the paper out of a chain's picture — a way blur's
  // ([_onThePaper]), a lens's ([_lensStep]) and a blur along a way's
  // ([_line]), made one at the third (rule of three, I-226 ④c).
  static (int, int, int, int)? _cutOf(
    ui.Rect rect,
    (int, int, int, int) picture,
  ) {
    final (left, top, right, bottom) = picture;
    final cut = (
      math.max(rect.left.toInt(), left),
      math.max(rect.top.toInt(), top),
      math.min(rect.right.toInt(), right),
      math.min(rect.bottom.toInt(), bottom),
    );
    if (cut case (final l, final t, final r, final b) when l >= r || t >= b) {
      return null;
    }
    return cut;
  }

  /// [chain] left with nothing: what a cut of none of its picture puts.
  void _nothingLeft(int chain) => plan.chainMatrix(chain, List.filled(20, 0));

  /// [blur] on [chain] over the paper on whole pixels cut out of
  /// [picture], its edge repeated past it and nothing put outside it, as
  /// the walk draws it over the paper cut out alone (`cutAndBlurred`).
  void _onThePaper(
    int chain,
    WayBlur blur,
    (int, int, int, int) picture,
  ) {
    final cut = _cutOrNothing(chain, paperOnWholePixels(paper), picture);
    if (cut != null) {
      _blurred(chain, blur, reads: cut, puts: cut);
    }
  }

  /// [passes] — a directional or a radial blur's — on [chain] over
  /// [picture]; where they read past the paper as [edge] has it, over the
  /// paper on whole pixels cut out of it, nothing put outside it.
  void _line(
    int chain,
    List<LineBoxPass> passes,
    BlurEdge edge,
    (int, int, int, int) picture,
  ) {
    final plate = edge.keepsToThePaper
        ? _cutOrNothing(chain, paperOnWholePixels(paper), picture)
        : picture;
    if (plate != null) {
      plan.chainLine(chain, plate, [
        for (final pass in passes) _lineOf(pass),
      ], edge: _edgeOf(edge));
    }
  }

  /// [lead]'s law on [chain].
  void _moved(int chain, MovedEffect lead) => plan.chainColour(
    chain,
    switch (lead.law.kind) {
      PlaceLawKind.moved => GpuColourLaw.moved,
      PlaceLawKind.placed => GpuColourLaw.placed,
      PlaceLawKind.tiled => GpuColourLaw.tiled,
      PlaceLawKind.polar => GpuColourLaw.polar,
      PlaceLawKind.rows => GpuColourLaw.rows,
      PlaceLawKind.stirred => GpuColourLaw.stirred,
      PlaceLawKind.warped => GpuColourLaw.warped,
    },
    switch ((lead.law, lead.over)) {
      (final PlacedPicture law, final over?) => law.laidBy(
        _operationOf(over.mode),
      ),
      (final law, _) => law.words,
    },
  );

  /// [law] on [chain], told [by] the plan's map of a row.
  void _told(int chain, ToldByARow law, {required int by}) => plan.chainTold(
    chain,
    switch (law) {
      DisplacedByARow() => GpuToldLaw.displaced,
      MattedByARow() => GpuToldLaw.matted,
      TexturedByARow() => GpuToldLaw.textured,
      BlurredByARow() => GpuToldLaw.blurred,
    },
    law.words,
    row: by,
  );

  /// The map a chain reads of the row [drawn] draw, all over the picture
  /// [over]: drawn alone, as it shows by itself, in their space — the steps
  /// laid for it taken from the plan as the map's (`GpuPlan.mapDrawn`). A
  /// lens reads it [as] its blur map; what tells an effect reads all of it.
  int _mapDrawn(_Drawn drawn, (int, int, int, int) over, {IrisMap? as}) {
    final (:nodes, :space) = drawn;
    final first = plan.steps;
    final outer = _space;
    _space = space;
    try {
      _showing(_rectOf(over), () => _lay(nodes));
    } finally {
      _space = outer;
    }
    return plan.mapDrawn(
      first,
      channel: _channelOf(as?.channel ?? IrisMapChannel.alpha),
      focal: as?.focal ?? 0,
      inverts: as?.inverts ?? false,
    );
  }

  /// [placement] as it lies in the space the steps are laid in ([_space]).
  LayerPlacement? _inSpace(LayerPlacement? placement) => switch (_space) {
    null => placement == _celLies ? null : placement,
    final space => space.compose(
      placement ?? const GuideTransform.identity(),
    ),
  };
}

/// What is asked of what a chain makes: all it makes within [shows] — the
/// [whole] of it where nothing lies past that.
typedef _Asked = ({ui.Rect shows, bool whole});

/// What a chain of [effects] is handed, in [space] — a posed row's own, null
/// for a buffer's and a row's that lies as it is stored —, and what is asked
/// of it: each worked out once, where it is first read.
final class _Handed {
  _Handed(
    this.effects, {
    required ui.Rect paper,
    required this.reads,
    required this.space,
    required Covered Function() covers,
    required _Asked Function(
      CompositeEffectPlan steps,
      Covered Function() covers,
    )
    asks,
  }) : _paper = paper,
       _covers = covers,
       _asks = asks;

  final List<ResolvedLayerEffect> effects;

  /// What draws each row they read ([CompositeReadsRows]).
  final _Reads reads;
  final LayerPlacement? space;
  final ui.Rect _paper;
  final Covered Function() _covers;
  final _Asked Function(CompositeEffectPlan steps, Covered Function() covers)
  _asks;

  late final CompositeEffectPlan steps = resolveCompositeEffectPlan(
    effects,
    paper: _paper,
  );

  late final Covered covers = _covers();

  late final _Asked asked = _asks(steps, () => covers);

  /// Where the chain runs: what of all it makes is asked of it, and what it
  /// reads to make that ([CompositeEffectPlan.runsOver]).
  late final ui.Rect runsOver = steps.runsOver(
    covers.ink,
    stands: covers.stands,
    shows: asked.shows,
  );
}

/// How a row is laid ([_TreePlan._poseOf]): [posed], the plan's inverse of
/// its pose — canvas pixel to the row's own, row-major —, and [space], the
/// guide's where the row is read in its own space under its pose undone —
/// none for a row in the space it is laid in.
typedef _RowPose = ({List<double> posed, GuideTransform? space});

/// What lays tile sets on [plan] — their tiles kept in the pool by [hold]
/// — at the canvas's own resolution over [paper]: a row's tiles, and what
/// a hand holds over them.
final class _TileLaying {
  _TileLaying(this.plan, this.hold, this.paper);

  final GpuPlan plan;
  final TileHold hold;
  final ui.Rect paper;

  /// The canvas's own: [canvasResolutionSampling].
  GpuSampling get sampling => canvasResolutionSampling;

  // A placement is affine: no corner of what the plan lays says how far a
  // pixel lies, as a homography's would.
  int get columns => paper.width.ceil();
  int get rows => paper.height.ceil();

  /// [held] in the open buffer of its row, as its laying says, and cut at
  /// [wall] — its row's pasteboard — where it reaches past it, as its
  /// landing is cut there.
  void layHeld(EngineHeld held, PasteboardWall wall) {
    final reach = _reachOf(held);
    if (reach == null) {
      return;
    }
    final set = setOf(held.lineage, held.tiles);
    final (left, top, right, bottom) = _pixelsOf(reach);
    final outside = [
      (left, top, right, wall.top),
      (left, wall.bottomExclusive, right, bottom),
      (left, wall.top, wall.left, wall.bottomExclusive),
      (wall.rightExclusive, wall.top, right, wall.bottomExclusive),
    ].where((band) => band.$1 < band.$3 && band.$2 < band.$4).toList();
    void laid(int mode) {
      if (outside.isEmpty) {
        lay(set, held.toHeld, mode);
        return;
      }
      plan.open();
      lay(set, held.toHeld, GpuBlend.normal);
      plan.open();
      for (final (l, t, r, b) in outside) {
        plan.solid(_opaque, l, t, r, b);
      }
      plan.close(mode: GpuBlend.erase);
      plan.close(mode: mode);
    }

    switch (held.laying) {
      case LaidOver():
        laid(GpuBlend.normal);
      case LaidErasing():
        laid(GpuBlend.erase);
      case LaidReplacing(:final region):
        final (l, t, r, b) = _pixelsOf(region);
        final cut = (
          math.max(l, wall.left),
          math.max(t, wall.top),
          math.min(r, wall.rightExclusive),
          math.min(b, wall.bottomExclusive),
        );
        if (cut case (final l, final t, final r, final b) when l < r && t < b) {
          plan.open();
          plan.solid(_opaque, l, t, r, b);
          plan.close(mode: GpuBlend.erase);
        }
        laid(GpuBlend.normal);
    }
  }

  /// Tile set [set] laid at [opacity] in [mode] where [toOwn] — a pixel of
  /// the space the steps are laid in to the set's own, none where they are
  /// one — reads it, through [chain] if one is named.
  void lay(
    int set,
    GuideTransform? toOwn,
    int mode, {
    int? chain,
    int opacity = 65535,
  }) {
    plan.row(
      set: set,
      chain: chain,
      opacity: opacity,
      inverse: gpuRowInverse(toOwn ?? const GuideTransform.identity()),
      sampling: sampling,
      columns: columns,
      rows: rows,
      mode: mode,
    );
  }

  /// Opaque white, as a solid takes it.
  static final int _opaque = gpuColourOf(0xFFFFFFFF);

  /// What each set of the plan was asked by, in its order
  /// ([planCompositeTree]).
  final List<SetLaid> laid = [];

  /// The tile set of [tiles], held as [lineage]'s — [row]'s own, where they
  /// are a row's: the box their coordinates span, row by row, an empty place
  /// where none is.
  int setOf(
    Object lineage,
    Map<TileCoord, BitmapTile> tiles, {
    EngineTiles? row,
  }) {
    laid.add((lineage: lineage, tiles: tiles, row: row));
    return plan.lays(hold.setOf(lineage, tiles));
  }

  /// [setOf], or a set with no tile where [tiles] has none: what a plug-in's
  /// step reads of a row with no cel, and puts where it drew nothing.
  int setOrNone(Object lineage, Map<TileCoord, BitmapTile> tiles) =>
      tiles.isEmpty
      ? plan.set(0, 0, 1, 1, const [null])
      : setOf(lineage, tiles);
}

/// Row id → the nodes that draw the row, as a node whose chain reads rows
/// holds them ([CompositeReadsRows.rows]).
typedef _Reads = Map<LayerId, List<CompositeNode<EngineRow>>>;

/// The nodes that draw a row a chain reads, and the space the chain runs
/// in, where they are drawn.
typedef _Drawn = ({
  List<CompositeNode<EngineRow>> nodes,
  LayerPlacement? space,
});

/// What a step run apart lays on its chain, and what it made, once it has
/// ([_TreePlan._stepApart]).
typedef _Apart = ({List<void Function(int chain)> ops, StepMade? made});

/// A step run apart over what its picture is made of, where the plan can
/// say ([_TreePlan._stepApart]).
typedef _StepRun = _Apart Function(PluginStepSource? from);

/// What a step run apart meets of [read], the chain read where it runs:
/// the op that reads it there, and its step's input of it.
typedef _Meets =
    ({void Function(int chain) reads, StepInput input}) Function(
      GpuChainRead read,
      PlanPlugins plugins,
    );

/// [channel] by the engine's id.
GpuMapChannel _channelOf(IrisMapChannel channel) => switch (channel) {
  IrisMapChannel.luminance => GpuMapChannel.luminance,
  IrisMapChannel.red => GpuMapChannel.red,
  IrisMapChannel.green => GpuMapChannel.green,
  IrisMapChannel.blue => GpuMapChannel.blue,
  IrisMapChannel.alpha => GpuMapChannel.alpha,
};

/// [edge] by the engine's id.
GpuEdge _edgeOf(BlurEdge edge) => switch (edge) {
  BlurEdge.black => GpuEdge.black,
  BlurEdge.replicate => GpuEdge.replicate,
  BlurEdge.reflect => GpuEdge.reflect,
  BlurEdge.wrapAround => GpuEdge.wrapAround,
};

/// The box all [nodes] draw on [paper] lies in, in the canvas's space: past
/// it all is clear ([subtreeCovered]'s ink) — an empty one where they draw
/// nothing.
ui.Rect treeInkOn(ui.Rect paper, List<CompositeNode<EngineRow>> nodes) =>
    subtreeCovered(
      CompositeGroup(
        children: nodes,
        opacity: 1,
        blendMode: LayerBlendMode.normal,
      ),
      rowOf: (row) => _rowCovered(row, paper),
      paper: paper,
    ).ink;

/// What [row] covers over [paper] once its own chain has run, in its own
/// space, the range marked over it with it.
Covered _rowCovers(EngineRow row, ui.Rect paper) {
  switch (row) {
    case EngineSolid(:final rect):
      return (stands: rect.rect, ink: rect.rect);
    case EngineTiles(:final effects):
      final (:stands, :ink) = coveredPastItsChain(
        _heldBy(row),
        effects,
        paper: paper,
      );
      return (stands: stands, ink: _withItsMark(row, ink));
  }
}

/// What [row]'s chain runs on, in its own space. It stands for the canvas
/// with every tile it holds, what is held over it and the range marked over
/// it, as the walk's slot draws them (`_SurfaceSlot.extent`); what is drawn
/// of that lies on its tiles and what is held over them — on all of its
/// canvas where it has none ([surfaceInkWorldRect]).
Covered _heldBy(EngineTiles row) => (
  stands: _withItsMark(
    row,
    _withWhatIsHeld(row, surfaceContentWorldRect(row.surface)),
  ),
  ink: _withWhatIsHeld(row, surfaceInkWorldRect(row.surface)),
);

ui.Rect _withWhatIsHeld(EngineTiles row, ui.Rect extent) => row.held.fold(
  extent,
  (extent, held) => switch (_reachOf(held)) {
    null => extent,
    final reach => extent.expandToInclude(reach),
  },
);

ui.Rect _withItsMark(EngineTiles row, ui.Rect extent) => switch (row.mark) {
  null => extent,
  final mark => extent.expandToInclude(mark.bounds),
};

/// The row's pixels [held] reaches, the tiles it holds where the row's
/// pixels read them — none for no tile, or a map that reads them from no
/// pixel of the row.
ui.Rect? _reachOf(EngineHeld held) {
  final tiles = tileCoordsWorldRect(held.tiles.keys, gpuTileSide);
  final back = canvasToArtwork(
    held.toHeld ?? const GuideTransform.identity(),
  );
  return tiles == null || back == null ? null : placedRectBounds(back, tiles);
}

/// The tiles [pixels] lie on, as the engine takes a box of them: (x0, y0,
/// columns, rows).
(int, int, int, int) _tilesOf((int, int, int, int) pixels) {
  final (left, top, right, bottom) = pixels;
  final x0 = (left / gpuTileSide).floor();
  final y0 = (top / gpuTileSide).floor();
  return (
    x0,
    y0,
    (right / gpuTileSide).ceil() - x0,
    (bottom / gpuTileSide).ceil() - y0,
  );
}

RowCovered _rowCovered(EngineRow row, ui.Rect paper) => (
  covered: _rowCovers(row, paper),
  placement: _placementOf(row),
);

LayerPlacement? _placementOf(EngineRow row) => switch (row) {
  EngineTiles(:final placement) => placement,
  EngineSolid() => null,
};

/// [rect] on whole pixels, grown out to them: a chain's picture.
(int, int, int, int) _pixelsOf(ui.Rect rect) => (
  rect.left.floor(),
  rect.top.floor(),
  rect.right.ceil(),
  rect.bottom.ceil(),
);

/// [pass] as the engine's line blur takes it.
GpuLinePass _lineOf(LineBoxPass pass) => (
  taps: pass.taps,
  step: (pass.stepX, pass.stepY),
  centre: (pass.centerX, pass.centerY),
  first: pass.firstMap,
  each: pass.eachMap,
);

/// Where of [picture] what is drawn lies, which lay in [drawn] before, once
/// [each] has drawn ([ChainDraw]).
(int, int, int, int) _drawnBy(
  ChainDraw each,
  (int, int, int, int) drawn,
  (int, int, int, int) picture,
) => each.drawsAnywhere
    ? picture
    : _cutTo(picture, _pixelsOf(each.past(_rectOf(drawn))));

ui.Rect _rectOf((int, int, int, int) pixels) {
  final (left, top, right, bottom) = pixels;
  return ui.Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    right.toDouble(),
    bottom.toDouble(),
  );
}

/// What the next step run apart in a chain of [effects] reads is made of,
/// while the plan can say: [last] — the source, then what the plug-in
/// before it made — under the effects of the chain since; none once a step
/// reads another row.
class _MadeOf {
  _MadeOf(this.effects, this.last);

  final List<ResolvedLayerEffect> effects;
  Object? last;
  int _since = 0;

  /// What [effect]'s step, met in the chain's order, reads: what [under]
  /// says of [last] under the effects since — null where nothing says.
  T? readBy<T>(
    ResolvedLayerEffect effect,
    T Function(Object last, List<ResolvedLayerEffect> since) under,
  ) {
    final from = _since;
    final at = effects.indexWhere((each) => identical(each, effect), from);
    _since = at + 1;
    return switch (last) {
      null => null,
      final last => under(last, effects.sublist(from, at)),
    };
  }
}

/// What of [extent] lies in [picture].
(int, int, int, int) _cutTo(
  (int, int, int, int) picture,
  (int, int, int, int) extent,
) => (
  math.max(picture.$1, extent.$1),
  math.max(picture.$2, extent.$2),
  math.min(picture.$3, extent.$3),
  math.min(picture.$4, extent.$4),
);

/// Whether [scope] is laid on its clip's base made opaque — its bottom node
/// that base ([CompositeOpaque]), at the bottom of a backdrop too, where a
/// blend gathered it ([composeOverTheirBackdrops]) — and the rows laid over
/// that.
({bool opaque, List<CompositeNode<EngineRow>> rows}) _onTheBase(
  List<CompositeNode<EngineRow>> scope,
) => switch (scope.firstOrNull) {
  CompositeOpaque() => (opaque: true, rows: scope.sublist(1)),
  CompositeBackdropBlend(:final backdrop, :final source, :final blendMode) =>
    switch (_onTheBase(backdrop)) {
      (opaque: true, :final rows) => (
        opaque: true,
        rows: [
          CompositeBackdropBlend(
            backdrop: rows,
            source: source,
            blendMode: blendMode,
          ),
          ...scope.skip(1),
        ],
      ),
      _ => (opaque: false, rows: scope),
    },
  _ => (opaque: false, rows: scope),
};

/// The engine's id for [mode]: the app's table where it has one, normal
/// beside it ([GpuBlend]). A pass-through folder is no node, and answers
/// normal where one is asked of it (`LayerBlendMode.paintBlendMode`).
int _blendOf(LayerBlendMode mode) => switch (mode) {
  LayerBlendMode.passThrough || LayerBlendMode.normal => GpuBlend.normal,
  _ => switch ((mode.separable, mode.nonSeparable)) {
    (final separable?, _) => separableBlendModeNativeId(separable),
    (_, final nonSeparable?) => nonSeparableBlendModeNativeId(nonSeparable),
    _ => throw StateError('$mode has no blend'),
  },
};

/// [opacity] as the engine lays it, 65535 whole: a plan's rows, and what
/// an export lays over a frame ([GpuExport.lay]).
int strengthOf(double opacity) => (opacity * 65535).round();
