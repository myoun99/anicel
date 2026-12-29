part of '../canvas_layer_stack_view.dart';

/// What a frame is planned on ([_planned]): the composite that runs it, the
/// letters its plates are of, the mask a range is marked under, where its
/// chains' puts are held, if anywhere, and what is read of the canvas where
/// that is not of the world: a chain is run over as much of it.
typedef _PlannedOn = ({
  GpuComposite composite,
  EngineLetters letters,
  GpuMask Function(FloodFillRegion cover) maskOf,
  EngineChainHolds? holds,
  Rect? reads,
});

/// A frame's plan, and what it was made of — kept with the frame
/// ([_FrameRows.plan]) while something of it is drawn live, for a step of
/// that to lay it [again].
///
/// 🚨WHAT A STEP LAYS IS WHAT THE STEP BEFORE LAID, but for the pixels it
/// moved (card a-stroke-trails-three-times-tvpaints, 2026-12-24): a frame's
/// rows stay what they are for as long as the frame does ([StackedFrame]),
/// and a stroke's step is another set of tiles for one of them. ↩️Each step
/// told every row to the engine anew — its extent, its pose, its chain, its
/// hold's number —, of a cut of sixty rows for the one drawn on.
///
/// ⛔WHAT CHANGED IS ASKED OF WHO TOLD IT, AND TRACKED NOWHERE BESIDE (관제
/// 2026-12-24 04:32 ①: 「계획을 짜는 쪽이 이미 아는 것으로만 말하고, 두
/// 번째 추적을 만들지 않는다」): the rows drawn live are told again, each
/// chain asks its hold again, each row its tiles' slots. Where one answers
/// what the plan's steps were made by another way, the frame is planned
/// anew, by the one planning there is ([anew]).
///
/// ⛔Not one a plug-in's step is recorded in ([FxPluginStages]): what it
/// made is of that recording.
final class _FramePlan {
  _FramePlan._({
    required this.plan,
    required this.world,
    required _PlannedOn on,
    required List<(EngineTiles, _DrawnLive)> live,
    required _HoldsAsked holds,
    required List<SetLaid> sets,
  }) : _on = on,
       _live = [for (final (_, row) in live) row],
       _holds = holds,
       _sets = [
         for (final (:lineage, :tiles, :row) in sets)
           switch (live.indexWhere((each) => identical(each.$1, row))) {
             -1 => (lineage: lineage, tiles: tiles, live: null),
             // Its tiles are asked of it each time: those it had are no
             // step's to keep.
             final at => (lineage: lineage, tiles: const {}, live: at),
           },
       ];

  /// The frame [pass] reads, planned on [on] with its tiles held by [hold] —
  /// its plug-ins' steps recorded by [stages], if any.
  factory _FramePlan.anew(
    _FrameReading pass,
    _PlannedOn on,
    TileHold hold,
    FxPluginStages? stages,
  ) {
    // A frame of nothing keeps one pixel of nothing: shown through any
    // camera, it shows nothing.
    final world = switch (pass.frameExtent()) {
      final extent when extent.isEmpty => const Rect.fromLTWH(0, 0, 1, 1),
      final extent => extent,
    };
    final paper = pass._painter.page.canvasSize.canvasRect;
    final origins =
        Map<CompositeNode<EngineRow>, CompositeNode<_PaintRow>>.identity();
    final holds = on.holds;
    final asked = _HoldsAsked();
    final rows = _RowsTold(pass);
    final plan = GpuPlan(on.composite.engine);
    try {
      final sets = planCompositeTree(
        plan,
        rows.all(on, origins),
        hold: hold,
        paper: paper,
        // The world lies on the pasteboard in view, and moves on it as a hand
        // draws: a chain runs over what of it that holds.
        shows: switch (on.reads) {
          null => pass._visibleCanvasRect,
          final reads => pass._visibleCanvasRect.expandToInclude(reads),
        },
        letters: on.letters,
        holding: asked.of(
          _holding(holds, on.composite.engine, pass, origins, paper),
        ),
        plugins: stages == null
            ? null
            : (
                steps: stages,
                composite: on.composite,
                ofThePensFrame: holds?.ofThePensFrame ?? false,
              ),
      );
      return _FramePlan._(
        plan: plan,
        world: world,
        on: on,
        live: rows.live,
        holds: asked,
        sets: sets,
      );
    } catch (_) {
      plan.free();
      rethrow;
    }
  }

  final GpuPlan plan;

  /// The world the frame holds — its page and every row's content.
  final Rect world;

  /// How many of its chains a run of it alone runs and its hold keeps
  /// ([GpuComposite.runAChain]).
  int get chainsToRun => _holds.chainsToRun;

  final _PlannedOn _on;

  /// The rows drawn live, each place one is told in.
  final List<_DrawnLive> _live;

  final _HoldsAsked _holds;

  /// What each tile set of [plan] is asked by, in its order: [_live]'s row
  /// it is of, or tiles that stay what they are.
  final List<
    ({Object lineage, Map<TileCoord, BitmapTile> tiles, int? live})
  >
  _sets;

  /// Those of [_sets] that stay what they are, in its order.
  late final TilesAskedAtOnce _still = TilesAskedAtOnce([
    for (final (:lineage, :tiles, :live) in _sets)
      if (live == null) (cel: lineage, tiles: tiles),
  ]);

  /// The fonts its plates' letters were set in ([TextMeasure.fontsNow]).
  final int _fonts = TextMeasure.fontsNow;

  /// Whether a step may come to lay it again: something of the frame is
  /// drawn live, and nothing is held over any of that.
  bool get isWorthKeeping =>
      _live.isNotEmpty && _live.every((row) => row.pixels != null);

  /// The plan of the frame as [pass] reads it now, on [on], its tiles held
  /// by [hold]: this one over the live rows' tiles as they are — the
  /// caller's to free — or null where the frame is planned otherwise now.
  GpuPlan? again(_FrameReading pass, _PlannedOn on, TileHold hold) {
    if (!identical(on.composite, _on.composite) ||
        !identical(on.letters, _on.letters) ||
        !identical(on.holds, _on.holds) ||
        on.reads != _on.reads ||
        _fonts != TextMeasure.fontsNow) {
      return null;
    }
    final now = <Map<TileCoord, BitmapTile>>[];
    for (final (:tell, :pixels) in _live) {
      final told = tell(pass);
      if (pixels == null || pixelsPlannedOf(told) != pixels) {
        return null;
      }
      now.add(told.surface.tiles);
    }
    if (!_holds.answerAsTheyDid(on)) {
      return null;
    }
    final still = hold.setsOf(_still).iterator;
    return plan.again([
      for (final (:lineage, tiles: _, :live) in _sets)
        if (live != null)
          hold.setOf(lineage, now[live])
        else
          (still..moveNext()).current,
    ]);
  }
}

/// A row drawn live, in one place a frame's plan told it to the engine: how
/// to [tell] it again, and what the plan read of its [pixels].
///
/// The world the frame covers is measured by what its slot draws
/// ([_FrameReading.frameExtent]): of a row nothing is held over or marked
/// on, its tiles' box — the reach of those [pixels], and nothing where it
/// has none. ↩️Asked beside them until 2026-12-24, one question twice.
typedef _DrawnLive = ({
  EngineTiles Function(_FrameReading pass) tell,
  PixelsPlanned? pixels,
});

/// The rows a plan told the engine ([_FramePlan.anew]), those drawn live
/// remembered.
final class _RowsTold {
  _RowsTold(this._pass);

  final _FrameReading _pass;

  /// Each place a row drawn live was told in, by what it was told as.
  final List<(EngineTiles, _DrawnLive)> live = [];

  /// Every row of the frame, told to be planned on [on], and its marks over
  /// them — each node with the frame's own that it is of in [origins], where
  /// a chain asks for that.
  List<CompositeNode<EngineRow>> all(
    _PlannedOn on,
    Map<CompositeNode<EngineRow>, CompositeNode<_PaintRow>> origins,
  ) => [
    ...mapCompositeLeaves<_PaintRow, EngineRow>(
      _pass._rootNodes,
      (row) =>
          of(row, (pass) => pass._engineRowOf(row, on.maskOf, on.letters)),
      told: on.holds == null ? null : (node, to) => origins[to] = node,
    ),
    ..._pass._marks(of),
  ];

  /// What [tell] tells the engine of [row].
  EngineRow of(_PaintRow row, EngineRow Function(_FrameReading pass) tell) {
    final told = tell(_pass);
    if (told is EngineTiles && row is _SurfaceRow && row.isDrawnLive) {
      live.add((
        told,
        (
          tell: (pass) => tell(pass) as EngineTiles,
          pixels: pixelsPlannedOf(told),
        ),
      ));
    }
    return told;
  }
}

/// What a plan asked of where its chains are held ([ChainHolding]), and what
/// it was answered: the steps it laid are of those answers.
final class _HoldsAsked {
  /// Under what each asked: what a chain shows is a walk to hash — all a
  /// folder draws —, and is asked for again at every step.
  final Map<HashedOnce, ChainHold> _under = {};
  final Map<HashedOnce, bool> _kept = {};

  /// [holding], each ask of it remembered here.
  ChainHolding? of(ChainHolding? holding) {
    if (holding == null) {
      return null;
    }
    return (
      shownBy: holding.shownBy,
      under: (shown) {
        final key = HashedOnce(shown);
        return _under[key] = holding.under(key);
      },
      keeps: (shown) {
        final key = HashedOnce(shown);
        return _kept[key] = holding.keeps(key);
      },
    );
  }

  /// How many of the chains named here the hold they are under keeps
  /// nothing of: those under one it keeps are asked of no hold
  /// ([ChainHolding.keeps]), and run by none.
  int get chainsToRun =>
      _under.keys.where((shown) => _kept[shown] == false).length;

  /// Whether each ask is answered on [on] as it was — each hold asked for
  /// again, as the plan that names it asks ([EngineChainHolds.under]).
  bool answerAsTheyDid(_PlannedOn on) {
    final holds = on.holds;
    if (holds == null) {
      return true;
    }
    return _kept.entries.every((ask) => holds.keeps(ask.key) == ask.value) &&
        _under.entries.every(
          (ask) => holds.under(on.composite.engine, ask.key) == ask.value,
        );
  }
}
