import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuGivenUp, gpuTileSide;

import '../../core/signed_memo.dart';
import '../../models/bitmap_surface.dart';
import '../../models/canvas_size.dart';
import '../../models/fx_plugin_run.dart';
import '../../models/layer_effect.dart';
import '../../models/tile_coord.dart';
import '../../native/app_gpu_engine.dart' show FrameKernelsToCome;
import '../../native/plan_plugins.dart';
import '../../services/fx_plugin_values.dart'
    show fxPluginRowsOf, fxPluginValuesOf;
import '../../services/cel_text_laying.dart';

/// 🗣️I-132-Q34 a (유저 2026-10-30): 「머문다 — 어디에 걸어도 돌고, 결과가
/// 올 때까지 그 프레임의 직전 완성 그림에 머문다」 — a plugin anywhere in a
/// chain runs over the picture the chain made before it, where the engine
/// holds it (`PluginEffect`). 🗣️lens-blur-sends-every-band-in-one-submit-
/// Q1 a (유저 2026-12-18): 「렌즈도 플러그인처럼 따로 돈다(항상)」 — a camera
/// lens blur is such a step too, met here as a plug-in's is
/// ([LensStepInput]).
///
/// 🚨THE RUN CANNOT BE WAITED FOR WHERE A PICTURE IS RECORDED: recording is
/// synchronous, and a plug-in's run is a worker's wait for the GPU
/// (`GpuFxPlugin.render`) — ↩️its input read back first till 2026-11-15,
/// the engine's one read a future too (`toByteData` — 🔬on the Surface Pro
/// 11, p50 24 ms at 1280×720, 45 at 1920×1080, 170 at 3840×2160,
/// 2026-10-30). So a recording that meets a plugin's step here leaves the
/// step's input with these stages and goes on as if the step were off; the
/// route that asked for the picture sees it [_missed], waits for the
/// plugin ([_resolve]), and records the same picture
/// again — each step met then draws what its plugin made, found by the
/// place it is met at ([_MetAt], [_recording]).
///
/// ⛔ONE STAGE A ROUND — AND EVERY STEP FED BY NONE WITH IT. A plugin
/// over another's picture meets its input only once the inner one has
/// run, and nothing here can tell which steps a missed one feeds: so the
/// first step missed in a round is run, and of the later ones only a
/// step whose input the plan says is made of a row's own surface
/// ([PluginStepSource] — no step's picture in it but one that has run)
/// runs with it; every other is met again in the next.
/// ↩️The first alone till 11-17: a plugin worn by several rows ran a
/// round a row, the frame recorded and composited again at each —
/// 🔬main PC, the measuring scene, a plugin on a row others wear: 36
/// of 85 pictures made ahead took 2–7 rounds, 264 composites for the
/// 85, the band filled in 10.6–12.2 s against 6.9–7.5 s with it off
/// (검증/서피스 saw the plug-in row cost +6.5 s of CPU, 11-17).
///
/// ⛔Only a route that can wait asks through these ([recordedThrough]); any
/// other that meets a plugin's step draws it as if off — so a screen that
/// would show such a frame stands on the picture it showed before.
///
/// 🚨STAGES LIVE FOR ONE RECORDING: [recordedThrough] makes them and lets
/// them go — what they hold is the working set of one picture, and no
/// route holds them to let go of. What a step made is KEPT past it where
/// the plan says what its input is made of ([PluginStepSource]) — on that
/// source, the newest only, and by a plan of the frame a pen is on alone
/// ([_keptSteps]).
final class FxPluginStages implements PluginSteps {
  FxPluginStages._();

  /// Every step these recordings met, by where they did.
  final Map<_MetAt, _Stage> _stages = {};

  /// The steps this round met, in the order it met them.
  final List<_Stage> _met = [];

  /// How many steps this round met in each thing shown ([_MetAt.nth]).
  final Map<Object?, int> _metIn = {};
  bool _missed = false;
  int _round = 0;

  /// The stages of the recording running here, if one is.
  static FxPluginStages? get recording {
    final stages = Zone.current[_zoneKey];
    return stages is FxPluginStages ? stages : null;
  }

  /// Whether this round met a step still to be run and another comes after
  /// it: what it draws is no picture.
  bool get aRoundComesAfter => _missed && _round < _rounds;

  static final Object _zoneKey = Object();

  /// 🚨★ONE STEP KEPT A SOURCE, the newest (float-warp-resamples-in-the-c-
  /// engine (2) ⓒ, 관제 2026-11-11 「비키는 장치는 필요 없다(수명이 셀 표면에
  /// 묶인다)」): what a plug-in made of a cel's surface — or of what the
  /// plug-in before it made — under the effects run since, as the head of
  /// a chain keeps its plug-in's picture on the surface
  /// (`celPluginSurfaces`). It goes when the source does, or when the
  /// pen's frame asks the same source under another sample — a value
  /// dragged makes a new one each step. Its tiles lie in the engine's pool,
  /// counted with every tile landed there (the memory census's
  /// `tileImages`) — ↩️till 2026-11-15 a picture a canvas's size in the
  /// app's memory, a census row of its own (`pluginSteps`).
  ///
  /// 🚨★THE PLACE IS THE PEN'S FRAME'S (card a-stroke-step-reads-back-and-
  /// pictures-each-tile-it-moved, 관제 2026-11-13 09:05; 🗣️유저 2026-10-27,
  /// Q3 = c: 「편집 중인 프레임의 위 폴더만」 — the frames made ahead give way
  /// to what the canvas holds): a plan of the frame a canvas stands on to
  /// draw alone keeps a step here ([stepOf]). Any other — a frame made
  /// ahead, a render — reads the step kept under the very signature it
  /// asks with, and under another runs its own, kept nowhere and the place
  /// left as it was.
  ///
  /// ↩️Every recording took the place (11-11 → 11-13). A step's sample
  /// holds its frame's moment, so the frame made ahead beside the one drawn
  /// on asked the same cel under another, took the place, and the next
  /// stroke's first write ran every plug-in of the frame again — 🔬main PC,
  /// profile, S5_BA cut 352, three steps at 2436×1524: a stroke's first ink
  /// 26–32 ms after the pen with no plug-in, 552–680 ms with them, at
  /// every stroke.
  ///
  /// ⚠️NOT 「비키는 장치」 COME BACK: that word of 11-11 ⓒ was of MEMORY — a
  /// kept step lives as long as its source and nothing lets it go to make
  /// room. It still does, one a source still: this says only WHOSE the one
  /// is.
  static final SignedMemo<_KeptAs, _KeptStep> _keptSteps = SignedMemo(
    'pluginSteps',
    same: (kept, asked) =>
        kept.step == asked.step && listEquals(kept.before, asked.before),
  );

  /// 🚨★A STEP RUN SINCE THE LAST, WHERE THE PEN DREW ON ITS SOURCE (card
  /// the-first-stroke-on-a-frame-come-to-runs-its-plugins-once ②, design
  /// accepted by 관제 2026-11-25 07:3x · 07:4x): each write of a stroke has
  /// the pen's frame ask its step of a source no step is kept on yet.
  /// Where the place it is worn at ran the very same step — its picture,
  /// values and moment — over the source before, its input changed only
  /// where the two sources hold another tile, and as far round them as the
  /// effects before the step take it ([PluginStepSource.past]): the run is
  /// told so ([FxPluginSince]) and draws again within its plugin's reach
  /// of them alone, laid over what the last made ([_Stage.run]); sources
  /// that hold the very same tiles take what the last made. ↩️Each write
  /// ran the plugin over its whole picture — 🔬main PC, profile, a copy of
  /// S5_BA, cut 354, row D's invert: 3–20 ms of the engine's a write, and
  /// the step's composite 5–10 ms more against 1.7–2.3 without it (11-25).
  /// 🔬Run since the last (the same tree and copy, the switch on and off
  /// turn about in a measuring window, 154 writes each, k2424, 11-25): a
  /// write's run draws 1–2 of the picture's 240 tiles; on the GPU its
  /// dispatch 0.4 ms at the median against 1.1–1.7 whole and its tiles
  /// laid out 0.0 against 0.3, while its input laid into rows is whole
  /// still, 1.1–1.3 ms either way. The engine's thread waits as long for
  /// the run's told words either way, 7–15 ms — the GPU's queue ahead of
  /// it, not the run.
  ///
  /// A lens blur's step is run so too, within its iris's reach, over the
  /// picture the last held (`LensBlur::put_again`) — ↩️whole at each write
  /// till 관제 2026-12-19 (a-stroke-under-a-lens-blurs-the-whole-row-again
  /// 「since 법은 플러그인과 하나로」).
  ///
  /// By where it is worn, the source held weakly: it is the cel's picture
  /// before the write, which the undo holds — a step whose last source was
  /// let go of runs whole.
  static final Map<FxPluginWorn, WeakReference<Object>> _lastOfThePensFrame =
      {};

  /// [over]'s source taken as the last the pen's frame's step at its place
  /// ran over ([_lastOfThePensFrame]).
  static void _ranOver(_WornOver? over) {
    if (over case (:final worn, :final source)?) {
      _lastOfThePensFrame[worn] = WeakReference(source);
    }
  }

  /// [step] as it is kept on [from]'s source ([_keptSteps]) — made there
  /// for the pen's frame, found alone for another —, where the pen's frame
  /// wears it, and the run it is run since ([_sinceTheLast]): none where
  /// the plan cannot say what its input is made of.
  static ({_KeptStep? kept, _WornOver? over, _RunSince? since}) _keptFor(
    _StepAsked step,
    PluginStepSource? from, {
    required bool ofThePensFrame,
  }) {
    if (from == null) {
      return (kept: null, over: null, since: null);
    }
    final signature = (step: step, before: from.before);
    if (!ofThePensFrame) {
      final kept = _keptSteps.keptUnder(from.source, signature)?.standing;
      return (kept: kept, over: null, since: null);
    }
    final kept = _keptSteps
        .resolve(from.source, signature, _KeptStep.new)
        .standing;
    final worn = step.effect.worn;
    if (worn == null) {
      return (kept: kept, over: null, since: null);
    }
    final over = (worn: worn, source: from.source);
    final since = _sinceTheLast(over, from, signature, kept);
    return (kept: kept, over: over, since: since);
  }

  /// What [kept] — not run yet, the pen's frame's step [over] its source,
  /// [from] — is run since: the step kept on the last source at its place
  /// under [signature], where that one made a picture the app's engine
  /// still holds — a plug-in's tiles, a lens blur's picture; none where
  /// there is no such step, or the two sources hold the very same tiles —
  /// [kept] then takes what that one made.
  static _RunSince? _sinceTheLast(
    _WornOver over,
    PluginStepSource from,
    _KeptAs signature,
    _KeptStep kept,
  ) {
    final last = _lastOfThePensFrame[over.worn]?.target;
    if (kept.ran || last == null) {
      return null;
    }
    final before = _keptSteps.keptUnder(last, signature)?.standing;
    final (tilesBefore, tiles) = (_tilesOf(last), _tilesOf(from.source));
    if (before case _KeptStep(
          ran: true,
          output: final StepMade output,
          :final far,
        )
        when tilesBefore != null && tiles != null) {
      final changed = tileRangeApart(tilesBefore, tiles);
      if (changed != null) {
        return (
          under: output,
          since: (changed: _tilesPast(changed, from.past), far: far),
        );
      }
      kept
        ..ran = true
        ..output = output
        ..far = far;
    }
    return null;
  }

  /// [source]'s tiles on the canvas's grid — a row's surface's, or what
  /// the plug-in before made —, none for another.
  static FxPluginTiles? _tilesOf(Object source) => switch (source) {
    final BitmapSurface surface => surface.tiles,
    LandedStep(:final tiles) => tiles,
    _ => null,
  };

  /// The tiles of the grid a change of the tiles [changed] reaches, taken as
  /// far as [past] says.
  static TileRange _tilesPast(
    TileRange changed,
    ui.Rect Function(ui.Rect changed) past,
  ) {
    final reached = past(
      ui.Rect.fromLTRB(
        changed.firstX.toDouble() * gpuTileSide,
        changed.firstY.toDouble() * gpuTileSide,
        (changed.lastX + 1.0) * gpuTileSide,
        (changed.lastY + 1.0) * gpuTileSide,
      ),
    );
    return tileRangeCovering(
      left: reached.left,
      top: reached.top,
      right: reached.right,
      bottom: reached.bottom,
      tileSize: gpuTileSide,
    );
  }

  /// [record] recorded with every plugin's step met in it run — recorded
  /// again after each step is ([_resolve]) until none is missed, the
  /// drawing each round made and replaced let go of by [discard]. A
  /// recorded picture holds its own claim on what it draws, so the stages
  /// are let go of as this answers.
  ///
  /// ⚠️At most [_rounds]: a step met anew each round — a sample unequal to
  /// itself — would ask for ever; past them it is drawn as if off.
  ///
  /// A recording that meets kernels still to be compiled
  /// ([FrameKernelsToCome]) is made again, from its first round, once they
  /// are: a route that can wait waits for those as it does for a plugin —
  /// and tells [waitsForKernels] while it does, where one listens.
  ///
  /// [told] hears, once it is recorded, what each of its steps told
  /// ([_told]) — for what keeps the picture to tell again.
  ///
  /// [goesOn], where one is given, ends once a round's drawing is through —
  /// waited for before what it made is read — and says whether to go on:
  /// a round given up ([EngineStackScreen.composeByParts]) is the last, and
  /// what it made is the answer.
  ///
  /// Once it is [givenUp] its steps run no further, and it ends in a
  /// [StepsGivenUp].
  ///
  /// [keeps] hears, as each step has run, the source the pen's frame keeps
  /// what it made on ([_keptSteps]) — what [letGoOf] lets go of again.
  static Future<T> recordedThrough<T>(
    T Function() record, {
    required void Function(T made) discard,
    Future<bool> Function(T made)? goesOn,
    void Function(bool waits)? waitsForKernels,
    void Function(FxPluginRunsTold told)? told,
    void Function(Object source)? keeps,
    GpuGivenUp? givenUp,
  }) async {
    while (true) {
      try {
        return await _recordedOnce(
          record,
          discard,
          goesOn,
          told,
          (keeps: keeps, givenUp: givenUp),
        );
      } on FrameKernelsToCome catch (wait) {
        waitsForKernels?.call(true);
        try {
          await wait.compiled;
        } finally {
          waitsForKernels?.call(false);
        }
      }
    }
  }

  static Future<T> _recordedOnce<T>(
    T Function() record,
    void Function(T made) discard,
    Future<bool> Function(T made)? goesOn,
    void Function(FxPluginRunsTold told)? told,
    _RunFor by,
  ) async {
    final stages = FxPluginStages._();
    try {
      var made = stages._recording(record);
      while ((goesOn == null || await goesOn(made)) &&
          stages.aRoundComesAfter) {
        try {
          await stages._resolve(by);
        } on StepsGivenUp {
          discard(made);
          rethrow;
        }
        stages._round += 1;
        discard(made);
        made = stages._recording(record);
      }
      told?.call(stages._told);
      return made;
    } finally {
      stages._dispose();
    }
  }

  /// Lets go of what the step over [source] made there ([_keptSteps]): what
  /// was run ahead of a stroke on a frame, and the frame left.
  static void letGoOf(Object source) => _keptSteps.letGo(source);

  /// Whether what the step over [source] made there is kept — not the place
  /// for it alone, which a recording that met the step leaves.
  @visibleForTesting
  static bool debugKeepsOn(Object source) =>
      _keptSteps.keptOf(source)?.output != null;

  static const int _rounds = 16;

  /// What each step the last round met told — its plugin failed or drew,
  /// run or kept ([_Stage.takeKept]), or drew under a hold ([held]): what a
  /// picture recorded here tells again wherever it is shown
  /// (`EngineFramePicture.tellAs`).
  FxPluginRunsTold get _told => {
    for (final worn in _drewHeld) worn: false,
    for (final stage in _met)
      if (stage.effect case ResolvedLayerEffect(
        :final worn?,
        run: _?,
      ) when stage.ran)
        worn: stage.output == null,
  };

  /// Where the plug-ins the last round met under a hold are worn ([held]).
  final Set<FxPluginWorn> _drewHeld = {};

  /// [record], each plugin's step met in it drawing what its plugin made
  /// where these stages hold it ([stepOf]).
  T _recording<T>(T Function() record) {
    _met.clear();
    _metIn.clear();
    _missed = false;
    _drewHeld.clear();
    return runZoned(record, zoneValues: {_zoneKey: this});
  }

  /// Runs the step the last [_recording] missed first — every step before
  /// it was met again and had run: its input through its plugin, and the
  /// picture it made held for the next — and every later one it met fed
  /// by none ([_Stage.fedByNone]).
  Future<void> _resolve(_RunFor by) async {
    var first = true;
    for (final stage in _met) {
      if (!stage.ran && (first || stage.fedByNone)) {
        first = false;
        await stage.run(by.givenUp);
        if (stage.keptOn case final source?) {
          by.keeps?.call(source);
        }
      }
    }
  }

  void _dispose() {
    for (final stage in _stages.values) {
      stage.dispose();
    }
    _stages.clear();
  }

  @override
  List<PluginStepRow> rowsOf(ResolvedLayerEffect effect) =>
      switch (effect.run) {
        null => const [],
        final run => [
          for (final row in fxPluginRowsOf(effect, run))
            (
              lineage: row,
              tiles: switch (run.rows[row]?.surface) {
                null => const {},
                // The row's own picture, its texts laid as the cel shows
                // them (🗣️I-132-Q32 b 「그 행의 자기 픽셀을 용지 그대로」).
                final surface => celSurfaceWithTextsLaid(surface).tiles,
              },
            ),
        ],
      };

  @override
  void held(ResolvedLayerEffect effect) {
    if (effect.worn case final worn?) {
      _drewHeld.add(worn);
    }
    effect.run?.tell(failed: false);
  }

  @override
  ({bool ran, StepMade? made}) stepOf(
    ResolvedLayerEffect effect,
    StepInput input, {
    required int width,
    required int height,
    required ui.Rect paper,
    required bool ofThePensFrame,
    required Object? shown,
    PluginStepSource? from,
  }) {
    final nth = _metIn.update(shown, (met) => met + 1, ifAbsent: () => 0);
    final met = _taken(
      (shown: shown, nth: nth),
      effect,
      input,
      width: width,
      height: height,
      paper: paper,
      from: from,
      ofThePensFrame: ofThePensFrame,
    );
    return (ran: met != null, made: met?.output);
  }

  /// The stage that met this step and has run — run in a recording before
  /// where [from] is what it was run over then ([_keptSteps]); null,
  /// [input] held for the run, where it is still to be. What it makes
  /// takes [from]'s place where the plan is [ofThePensFrame].
  _Stage? _taken(
    _MetAt at,
    ResolvedLayerEffect effect,
    StepInput input, {
    required int width,
    required int height,
    required ui.Rect paper,
    PluginStepSource? from,
    bool ofThePensFrame = false,
  }) {
    if (effect.run?.toCome case final toCome?) {
      // Not met while its plug-in's build is still to come, or a row it
      // reads: the recording is made again once they are, as for a chain's
      // kernels — with its reach, which is not known till its build is.
      input.free();
      throw FrameKernelsToCome.forAPlugin(toCome);
    }
    final step = (
      effect: effect,
      width: width,
      height: height,
      paper: paper,
    );
    final (:kept, :over, :since) = _keptFor(
      step,
      from,
      ofThePensFrame: ofThePensFrame,
    );
    final asked = _Stage(
      step,
      input,
      kept: kept,
      fedByNone: from != null,
      since: since,
      over: over,
    );
    final there = _stages[at];
    if (there != null && there.stands && there.step == step) {
      asked.dispose();
      _met.add(there);
      return there;
    }
    final ranBefore = kept != null && kept.ran;
    if (ranBefore) {
      asked.takeKept();
      _ranOver(over);
    }
    // Not run yet, it takes its input as this round met it: the round
    // before may have drawn a step under it as if off.
    there?.dispose();
    _stages[at] = asked;
    _met.add(asked);
    if (ranBefore) {
      return asked;
    }
    _missed = true;
    return null;
  }
}

/// A recording's steps were given up on their way: nobody waits for its
/// picture ([FxPluginStages.recordedThrough]).
final class StepsGivenUp implements Exception {
  const StepsGivenUp();
}

/// Where a round meets a step: the [nth] met in what the node whose chain
/// it is in shows ([PluginSteps.stepOf]).
///
/// 🚨NOT THE NTH OF THE ROUND (card two-equal-effects-show-the-first-ones-
/// picture, 캔버스 베이스 2026-12-20): a node whose steps all drew is held
/// from then on, and the next round meets none of them
/// ([PluginSteps.held]) — so every step after it was met as the one before
/// it had been. ↩️It was, from 2026-12-18 on: a second folder under an
/// equal lens, and a row riding one under a lens with a map, took what the
/// first's made and showed its picture for their own.
///
/// Two nodes that show the same are one here, and either may take what the
/// other's made: it is the same picture. In what nothing holds — a row
/// drawn live, the folders it stands in — every step is met each round, and
/// the nth of them is the nth again.
typedef _MetAt = ({Object? shown, int nth});

/// A plugin's step as it is asked for: the same sample of the same effect,
/// over a picture of the same size at the same place, is the same step.
typedef _StepAsked = ({
  ResolvedLayerEffect effect,
  int width,
  int height,
  ui.Rect paper,
});

/// What a step is kept under on its source ([FxPluginStages._keptSteps]):
/// the step, and the effects run over the source before it.
typedef _KeptAs = ({_StepAsked step, List<ResolvedLayerEffect> before});

/// A step kept past its recording ([FxPluginStages._keptSteps]): whether
/// its plugin has run over the source it is kept on, and what it made,
/// on the engine — null where it failed —, and how far it read.
final class _KeptStep {
  bool ran = false;
  StepMade? output;
  int far = 0;

  /// It, as one still to run where what it made was let go of with its
  /// engine ([StepMade.stands]): a lens blur's picture held there, the
  /// device lost meanwhile, is made again.
  _KeptStep get standing {
    if (output?.stands == false) {
      ran = false;
      output = null;
      far = 0;
    }
    return this;
  }
}

/// The place the pen's frame wears a step at, and the source the step is
/// over there ([FxPluginStages._lastOfThePensFrame]).
typedef _WornOver = ({FxPluginWorn worn, Object source});

/// A step run since the one kept on the last source at its place
/// ([FxPluginStages._sinceTheLast]): what that one made, which what this
/// one makes is laid over, and what this one is told.
typedef _RunSince = ({StepMade under, FxPluginSince since});

/// Who a recording's steps run for ([FxPluginStages.recordedThrough]).
typedef _RunFor = ({
  void Function(Object source)? keeps,
  GpuGivenUp? givenUp,
});

/// A step run apart as a recording met it — a plug-in's, a lens blur's:
/// its input, held until it is run.
final class _Stage {
  _Stage(
    this.step,
    StepInput input, {
    _KeptStep? kept,
    this.fedByNone = false,
    _RunSince? since,
    _WornOver? over,
  }) : _input = input,
       _kept = kept,
       _since = since,
       _over = over;

  /// The step it is: a recording that meets an equal one meets it again.
  final _StepAsked step;

  /// Whether what it reads is made of a row's own surface, as the plan
  /// said ([PluginStepSource]) — no step's picture in it but one that
  /// has run: its input is whole in the round it is met, whatever was
  /// missed before it.
  final bool fedByNone;

  ResolvedLayerEffect get effect => step.effect;
  ui.Rect get paper => step.paper;

  StepInput? _input;

  /// Where what it makes is kept past its recording, if anywhere.
  final _KeptStep? _kept;

  /// The run it is run since, where it is the pen's frame's
  /// ([FxPluginStages._sinceTheLast]).
  final _RunSince? _since;

  /// Where the pen's frame wears it, and over what.
  final _WornOver? _over;

  /// What it made, on the engine ([StepMade]): every plan that puts it
  /// names it there.
  StepMade? output;

  /// The source what it made is kept on past its recording, once it has run,
  /// where it is the pen's frame's.
  Object? get keptOn => (_kept?.ran ?? false) ? _over?.source : null;

  /// Whether it has been run — [output] null after it is a plugin that
  /// failed.
  bool ran = false;

  /// Whether it has run, and what it made still stands
  /// ([StepMade.stands]).
  bool get stands => ran && output?.stands != false;

  /// Runs it. [givenUp] meanwhile, it made nothing and is no step that
  /// failed: nothing is kept of it, nor told ([StepsGivenUp]).
  Future<void> run(GpuGivenUp? givenUp) async {
    ran = true;
    _input?.givenUp = givenUp;
    final Future<({StepMade made, int far})?> running;
    switch ((_input, effect.run)) {
      case (final LensStepInput lens, _):
        // Since the last at its place as a plug-in is, over what it held.
        final since = switch (_since) {
          (under: final HeldStep under, :final since) => (under, since.changed),
          _ => null,
        };
        running = lens
            .rendered(since: since)
            .then((held) => held == null ? null : (made: held, far: 0));
      case (final PluginStepInput input, final run?):
        running = _ranThrough(run, input).then(_landed);
      case _:
        return;
    }
    final done = await running;
    if (done == null && (givenUp?.isSo ?? false)) {
      throw const StepsGivenUp();
    }
    final made = output = done?.made;
    if (_kept case final kept? when !kept.ran) {
      kept
        ..ran = true
        ..output = made
        ..far = done?.far ?? 0;
      FxPluginStages._ranOver(_over);
    }
    effect.run?.tell(failed: made == null);
  }

  /// What a plug-in [made], laid over what the run it is run since made,
  /// where it is one ([_since]).
  ({StepMade made, int far})? _landed(FxPluginMade? made) =>
      switch ((made, _since?.under)) {
        (null, _) => null,
        (final made?, LandedStep(tiles: final under)) => (
          made: LandedStep({...under, ...made.tiles}),
          far: made.far,
        ),
        (final made?, _) => (made: LandedStep(made.tiles), far: made.far),
      };

  /// This step as it ran in a recording before ([_kept]) — its input let
  /// go of, unread — told again as a step run here is.
  void takeKept() {
    _input?.free();
    _input = null;
    ran = true;
    output = _kept?.output;
    effect.run?.tell(failed: output == null);
  }

  /// [input] — this step's — through [run]'s plugin, over the rows its
  /// layer values name as the plan kept them with it
  /// ([FxPluginStages.rowsOf]); null where the plugin fails.
  Future<FxPluginMade?> _ranThrough(FxPluginRun run, FxPluginInput input) {
    final canvas = CanvasSize(
      width: paper.width.round(),
      height: paper.height.round(),
    );
    final rows = fxPluginRowsOf(effect, run);
    final values = fxPluginValuesOf(effect, paper: canvas, rows: rows);
    final moment = (
      frameIndex: run.moment.frameIndex,
      time: run.moment.time,
      frameRate: run.moment.frameRate,
      // A canvas pixel a pixel: the engine runs a chain in canvas pixels
      // (composite_effect_paint.dart's `_paintPartOf`).
      scale: 1.0,
    );
    return run.runner.render(
      input: input,
      values: values,
      moment: moment,
      since: _since?.since,
    );
  }

  void dispose() {
    _input?.free();
    _input = null;
    output = null;
  }
}
