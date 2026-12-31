import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../models/bitmap_tile.dart';
import '../models/canvas_size.dart';
import '../models/fx_plugin_run.dart';
import '../models/layer_effect.dart';
import '../models/tile_coord.dart';
import 'app_gpu_engine.dart' show isTheAppsEngine;
import 'engine_tile_ledger.dart';

/// What a step run apart reads, held until it is run: a plug-in's picture
/// ([PluginStepInput]), or what a camera lens blur's lens reads
/// ([LensStepInput]).
abstract class StepInput {
  /// The word on whether anyone waits for its run still, heard as it goes:
  /// given up, it ends where it is and made nothing ([GpuGivenUp]). Null
  /// where it is run to its end.
  GpuGivenUp? givenUp;

  void free();
}

/// The picture a plug-in's step runs over, held until it is run.
///
/// 🚨STRAIGHT, AS THE PLUG-IN READS AND DRAWS (float-warp-resamples-in-the-
/// c-engine (2) ⓐ, 관제 2026-11-11). ↩️It answered premultiplied and the
/// step's picture went back premultiplied: the engine's chain, which reads
/// and puts straight, was premultiplied for the plug-in and straightened
/// again each way, and a low alpha's colour was rounded away on the way —
/// the head of a cel's chain read the cel's own bytes, a plug-in past it
/// their round trip.
abstract interface class PluginStepInput implements StepInput, FxPluginInput {}

/// A camera lens blur's step where the engine holds what it reads: what
/// [read] keeps of the chain — its picture unrounded and the blur map its
/// lens reads (`GpuPlan.chainRead` `unrounded`) — once the plan that names
/// it has run through it, run apart by [lens] over [picture], the chain's,
/// on [composite]'s blurs, at [mix] of 65535, its effect's own
/// ([GpuComposite.lensRendered]).
///
/// 🗣️lens-blur-sends-every-band-in-one-submit-Q1 a (유저 2026-12-18):
/// 「렌즈도 플러그인처럼 따로 돈다(항상)」 — a step as a plug-in's is, met by
/// the same stages (`FxPluginStages`). -Q2 a (the same day): 「16비트로
/// 넘긴다(법 그대로 · 메모리 2배)」 — what it made is held as it made it
/// ([HeldStep]). ↩️Landed by a plug-in's door ([landedApart]) till then.
///
/// ⚠️Freed only once its run has ended, as a plug-in's input is.
final class LensStepInput extends StepInput {
  LensStepInput(
    this.read, {
    required this.composite,
    required this.picture,
    required this.lens,
    required this.mix,
  });

  final GpuChainRead read;
  final GpuComposite composite;
  final (int, int, int, int) picture;
  final GpuLens lens;
  final int mix;

  /// What the lens made of what [read] kept, held as it made it
  /// ([HeldStep]); null where the run was cut or failed. Run [since] one
  /// over the same picture, it puts again only what its iris reaches of the
  /// tiles changed under that, over what that held
  /// (`GpuComposite.lensRendered`).
  Future<HeldStep?> rendered({(HeldStep under, TileRange changed)? since}) async {
    debugRunSince?.call(since?.$2);
    final made = await _madeApart(
      () => composite.lensRendered(
        read,
        picture,
        lens,
        mix: mix,
        givenUp: givenUp,
        since: switch (since) {
          null => null,
          (final under, final changed) => (
            made: under.made,
            changed: engineTilesOf(changed),
          ),
        },
      ),
    );
    return made == null ? null : HeldStep(made);
  }

  @override
  void free() => read.free();

  /// Test seam: hears the tiles each lens blur run apart is told changed
  /// since the one before it — null where it is run whole ([rendered]):
  /// what it puts is the same either way.
  @visibleForTesting
  static void Function(TileRange? changed)? debugRunSince;
}

/// [range] as the engine names a run's tiles: the first's column and row,
/// and how many columns and rows from it — what a step run since another
/// is told changed, a plug-in's (`GpuPluginSince`) or a lens blur's
/// (`GpuLensSince`).
({int x0, int y0, int columns, int rows}) engineTilesOf(TileRange range) => (
  x0: range.firstX,
  y0: range.firstY,
  columns: range.lastX - range.firstX + 1,
  rows: range.lastY - range.firstY + 1,
);

/// What a step run apart made, as the plans put it in its chain
/// (`GpuPlan.chainPut`, `GpuPlan.chainMade`) and the step after it reads
/// it made of ([PluginStepSource]): a plug-in's tiles landed in the pool,
/// or a lens blur's picture held on the engine. Whether the app's engine
/// still holds it is [stands].
sealed class StepMade {
  /// Whether the app's engine holds it: a picture held on an engine the
  /// app let go meanwhile is no one's to put, and its step runs again.
  bool get stands;
}

/// A plug-in's step's picture: its tiles landed in the engine's pool, by
/// where they lie on the canvas's grid ([landedApart]) — tiles the next
/// engine's pool has too (a-lost-gpu-device-keeps-the-unsaved-tiles (C3)
/// ④).
final class LandedStep implements StepMade {
  LandedStep(this.tiles);

  final FxPluginTiles tiles;

  @override
  bool get stands => true;
}

/// A lens blur's step's picture, held on [made]'s engine as the lens made
/// it — unrounded where a binding holds it — for the plans to put as it is
/// (`GpuPlan.chainMade`), for as long as this lives: it frees it with
/// itself ([GpuPluginMade]).
final class HeldStep implements StepMade {
  HeldStep(this.made);

  final GpuPluginMade made;

  @override
  bool get stands => isTheAppsEngine(made.engine);
}

/// What a step run apart made — a plug-in's ([GpuPlugin.rendered]) — each
/// tile in a slot of the engine's pool, by where it lies on the canvas's
/// grid ([EngineTileLedger.landWhole]), and how far it read: on the device,
/// with no wait for the GPU, as a stroke's lands. Null where the run was
/// cut or failed ([_madeApart]).
Future<FxPluginMade?> landedApart(Future<GpuPluginMade> Function() run) async {
  final made = await _madeApart(run);
  if (made == null) {
    return null;
  }
  try {
    return (
      tiles: EngineTileLedger.instance.landWhole(made.rect, by: made.land),
      far: made.far,
    );
  } finally {
    made.free();
  }
}

/// What [run] made, where the app's engine made it; null where the run was
/// cut or failed ([StateError]).
///
/// ⚠️What a run made on an engine the app let go meanwhile lands nowhere,
/// and no plan puts it — the next one's pool is not its
/// (a-lost-gpu-device-keeps-the-unsaved-tiles (C3) ④). Asked of the engine
/// that made it ([isTheAppsEngine]) — ⛔not of `appGpuEngineOpen`, which
/// says nothing of an engine opened without a word (`appGpuEngine`): none
/// before, none after, and so the same.
Future<GpuPluginMade?> _madeApart(Future<GpuPluginMade> Function() run) async {
  final GpuPluginMade made;
  try {
    made = await run();
  } on StateError {
    return null;
  }
  if (!isTheAppsEngine(made.engine)) {
    made.free();
    return null;
  }
  return made;
}

/// A step's input where the engine holds it: what [read] keeps of the
/// chain — its tiles at the step, and the tiles of the rows its plug-in
/// reads — once the plan that names it has run through it
/// (`GpuPlan.chainRead`), for a device's plug-in to run over where they
/// lie (`GpuFxPlugin.render`).
///
/// ↩️Till 2026-11-15 it was read back to the CPU for the plug-in — 🔬Surface
/// Pro 11, profile, S5_BA cut 352, a box dragged over a row under a device
/// plugin: 56–60 ms p50 a read, on the UI thread till it went on a worker
/// (관제 2026-11-12 08:5x, float-warp-resamples-in-the-c-engine) — and each
/// row it read was read there too (a-plugin-step-goes-through-the-cpu-and-
/// back).
///
/// ⚠️Freed only once its run has ended: a recording's stages are let go of
/// after their runs (`FxPluginStages._recordedOnce`).
final class EngineFxPluginInput extends StepInput implements PluginStepInput {
  EngineFxPluginInput(
    this.read, {
    required this.picture,
    required this.paperOnTheGrid,
    required this.paper,
  });

  final GpuChainRead read;

  @override
  final ({int left, int top, int width, int height}) picture;

  @override
  final (int, int) paperOnTheGrid;

  @override
  final CanvasSize paper;

  @override
  void free() => read.free();
}

/// A row a plug-in's step reads, as its cel holds it: its tiles — none
/// where no cel is — kept in the engine's pool as [lineage]'s, the row's.
typedef PluginStepRow = ({Object lineage, Map<TileCoord, BitmapTile> tiles});

/// What a step's input is made of, where a plan can say: [source] — the
/// row's own surface, or what the step before it made ([StepMade]) — and the
/// effects run over it since, [before], and where a change of the source
/// changes what they made of it, [past] (`CompositeEffectPlan.past`): where
/// the input changed (`FxPluginSince`).
///
/// 🚨★WHAT LETS A STEP BE KEPT PAST ITS RECORDING (float-warp-resamples-in-
/// the-c-engine (2) ⓒ, 관제 2026-11-11): a frame is recorded again at every
/// write a pen's step makes, and a plug-in met in it was run again each
/// time — on a row the pen was not on as well (🔬4 steps elsewhere, 4 runs
/// more, 11-11). The same source under the same effects is the same
/// input: the step it made is kept on the source (`FxPluginStages`).
typedef PluginStepSource = ({
  Object source,
  List<ResolvedLayerEffect> before,
  ui.Rect Function(ui.Rect changed) past,
});

/// The steps run apart a plan meets — a plug-in's, a camera lens blur's —,
/// in the order it meets them: run over the picture the chain had come
/// to, a round of the plan each (`FxPluginStages`, 🗣️I-132-Q34 a).
abstract interface class PluginSteps {
  /// What [effect]'s step made of [input] — its plug-in's, or its lens's
  /// ([LensStepInput]) —, [width] × [height] with [paper] where the paper
  /// lies in its pixels — over the canvas's grid where [input] lies
  /// ([StepMade]), on the engine: `ran` false where it is still to be run,
  /// [input] kept until it is; `made` null where it ran and failed — drawn
  /// as if off.
  ///
  /// [shown] is what the node whose chain the step is in shows
  /// ([ChainHolding.shownBy]), null where nothing holds it: which step of
  /// the round before it is, told by that and its place among the steps met
  /// in that. ⛔Not by its place among them all: those of a picture held
  /// since are met by none ([held]).
  ///
  /// [from] says what [input] is made of, where the plan can say — and
  /// what the step makes is kept on that past the plan where the plan is
  /// [ofThePensFrame] ([PlanPlugins]), by no other.
  ({bool ran, StepMade? made}) stepOf(
    ResolvedLayerEffect effect,
    StepInput input, {
    required int width,
    required int height,
    required ui.Rect paper,
    required bool ofThePensFrame,
    required Object? shown,
    PluginStepSource? from,
  });

  /// [effect]'s step under a hold that keeps the picture its chain put
  /// with it: the plan lays that in its place and runs none of the chain
  /// (`GpuPlan.chainStepHeld`), so it is met by none — and it drew there,
  /// a hold keeping no picture a step failed in: told so as a step run
  /// here is.
  void held(ResolvedLayerEffect effect);

  /// The rows [effect]'s plug-in reads, in the order its layer values name
  /// their slots, each as its cel holds it: what a step still to be run
  /// keeps of them with its input ([stepOf]).
  List<PluginStepRow> rowsOf(ResolvedLayerEffect effect);
}

/// The steps a plan's plug-ins and lens blurs are run through, the
/// executor whose engine what they read is kept on — a lens blur's run on
/// its blurs —, and whether the plan is of the frame a canvas stands on to
/// draw — its chains laid into that frame's holds
/// (`EngineChainHolds.ofThePensFrame`).
typedef PlanPlugins = ({
  PluginSteps steps,
  GpuComposite composite,
  bool ofThePensFrame,
});
