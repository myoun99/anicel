import '../../services/straight_rgba_image.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../core/bake_once_lru.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_dab_sequence.dart';
import '../../models/brush_edit_canvas_input_settings.dart';
import '../../models/brush_settings.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/rgba_image_bytes.dart';
import '../../native/app_kernels_ahead.dart' show onceTheAppIsLetGo;
import '../../native/engine_tile_ledger.dart';
import '../../native/lost_screen.dart';
import '../../services/brush_dab_interpolator.dart';
import '../../services/brush_dab_share.dart';
import '../../services/brush_in_and_out_along.dart';
import '../../services/brush_pressure_dynamics.dart';
import '../../services/brush_second_stroke.dart';
import '../../services/brush_stroke_landing.dart';
import '../../services/brush_stroke_dynamics.dart';
import '../../services/brush_tip_stamp_cache.dart';
import 'brush_tool_state.dart';

/// The APP-WIDE stroke-preview raster cache (UI-R18 R18-B).
///
/// The old per-row state cache died on unmount, so every list scroll
/// re-rasterized every row SYNCHRONOUSLY in build — the brush list's
/// fixed scroll jank. This cache is process-lived and keyed by
/// (settings, raster size): a preset's sample bakes ONCE (on the engine,
/// its dabs a turn of this isolate's — [bakeBrushStrokeSample]), uploads
/// as a [ui.Image], and every later mount — any list, any scroll, the
/// coming group/preset trees — draws that image for the cost of one
/// `drawImageRect`.
///
/// The raster is the canvas's own (R20-B honesty: the engine lays the
/// swatch's stroke as it lays a pen's); the image bakes ALPHA only
/// (premultiplied white) and rows tint it with their theme color at paint
/// time, so one entry serves every theme.
class BrushStrokePreviewCache {
  BrushStrokePreviewCache._() {
    LostScreen.stoodAgain.addListener(forgetEveryBake);
  }

  static final BrushStrokePreviewCache instance = BrushStrokePreviewCache._();

  /// LRU: access re-inserts. ~25KB per entry at list-row sizes; the cap
  /// covers several hundred presets before eviction starts.
  static const int capacity = 512;

  final BakeOnceLru<(BrushSettings, int, int), BrushStrokeSample> _store =
      BakeOnceLru<(BrushSettings, int, int), BrushStrokeSample>(
        capacity: capacity,
        costOf: (sample) =>
            estimatedImageBytes(sample.image.width, sample.image.height),
        // Callers hold clones (the contract above), so disposing the
        // cache's own handle here is safe.
        retire: (sample) => sample.image.dispose(),
      );

  /// What the cached samples' pictures weigh resident, for the memory
  /// census.
  int get sampleBytes => _store.held;

  /// The bake before the next: swatches bake one at a time, each laid once
  /// the one before it has come back from the engine — a list's rows ask
  /// for dozens at once, and a bake builds and piles its dabs on this
  /// isolate ([bakeBrushStrokeSample]). One that failed is waited for
  /// all the same, and not passed on.
  Future<void> _lastBake = Future<void>.value();

  /// Through once every bake asked for so far has come back ([_lastBake]):
  /// each lands on the engine as a finished stroke does, waited for, and a
  /// test that counts the waits here (`debugWaitsHere`) waits for the brush
  /// list's before it counts.
  @visibleForTesting
  Future<void> get debugEveryBakeThrough => _lastBake;

  /// The cached sample for the key, or null (LRU touch on hit). Its image
  /// stays OWNED BY THE CACHE — callers that hold it across frames must
  /// [ui.Image.clone] it.
  BrushStrokeSample? sampleFor(BrushSettings settings, int width, int height) {
    final key = (settings, width, height);
    return _store.peek(key);
  }

  /// Rasterizes (once) and caches the key's sample. Concurrent calls for
  /// the same key share one raster.
  Future<BrushStrokeSample> ensure(
    BrushSettings settings,
    int width,
    int height,
  ) {
    final key = (settings, width, height);
    final cached = sampleFor(settings, width, height);
    if (cached != null) {
      return Future<BrushStrokeSample>.value(cached);
    }
    return _store.ensure(key, () => _rasterize(settings, width, height));
  }

  /// One bake through the shared queue, kept out of the store.
  ///
  /// 🚨★★★**A VALUE NOBODY WILL ASK FOR TWICE DOES NOT GO IN A CACHE**
  /// (I-33, 2026-09-16). The live preview in the tool settings draws the
  /// brush in the hand, and that brush changes on every frame of a slider
  /// drag — so its key is a CONTINUOUS value, which is the one thing this
  /// cache's own width LADDER exists to keep out. Two hundred pixels of
  /// drag would have minted two hundred entries, each ~25KB, evicting the
  /// presets the list actually reuses.
  ///
  /// ⛔The QUEUE is still shared, and that is the half worth sharing: a
  /// live preview bakes behind the roster instead of racing it.
  ///
  /// ⚠️THE CALLER OWNS THE IMAGE and must dispose it — there is no store to
  /// retire it. [ensure] hands out cache-owned handles; this one does not.
  Future<BrushStrokeSample> rasterizeUncached(
    BrushSettings settings,
    int width,
    int height,
  ) => _rasterize(settings, width, height);

  /// 🚨NONE BEGINS WHILE THE APP GETS ITS ENGINE READY ([onceTheAppIsLetGo]),
  /// as no frame's picture is shown till then (🗣️gpu-canonical-store-Q15
  /// 유저 2026-11-11 「준비가 끝난 뒤에 그림을 띄운다」): a launch's brush list
  /// asks a few frames after its first, its engine's kernels still being
  /// compiled. ↩️From 2026-12-17 (1baad1a21, a swatch baked on the engine)
  /// to 2026-12-20 a bake began there and then: the thread the frames are
  /// built on waited for a stroke's kernels, then for the composite's — and
  /// opened the engine itself where it was not open yet. 🔬An Android
  /// emulator of four cores drawing in software, the app started thirteen
  /// times: the system said 「isn't responding」 in six, each time with that
  /// thread in `gpu_engine_stroke_new` or `gpu_engine_stroke_land` for five
  /// seconds and more (card
  /// an-android-start-holds-its-main-thread-while-kernels-compile).
  Future<BrushStrokeSample> _rasterize(
    BrushSettings settings,
    int width,
    int height,
  ) async {
    final baked = _lastBake
        .then((_) => onceTheAppIsLetGo())
        .then((_) => bakeBrushStrokeSample(settings, width, height));
    _lastBake = baked.then<void>((_) {}, onError: (Object _) {});
    final rgba = await baked;
    return BrushStrokeSample(
      image: await uploadRawRgba(rgba, width: width, height: height),
    );
  }

  /// Every bake forgotten — landed, in flight and waited for — as a new
  /// process would have none ([BakeOnceLru.forgetEveryBake]): the screen
  /// stood again, or a test ended.
  ///
  /// 🚨THE SCREEN STOOD AGAIN IN A CONTEXT MADE ANEW (board
  /// the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
  /// 2026-11-26): every sample was uploaded in the context that went, and
  /// draws empty in the new one — the next ask rasterizes it again.
  ///
  /// 🚨ONE PER PROCESS, as the baked words are: a bake waits on the clocks
  /// of the test that asked for it — the engine tells it the GPU is done
  /// in the real clock, and what follows runs in the fake one — and one in
  /// flight when that test ended never lands. The queue ([_lastBake]) then
  /// held every later bake of the process behind it — 🔬12-18 (card
  /// brush-previews-read-their-tips-on-the-cpu, 관제): the bundle PR's CI
  /// shard stood two hours, this cache's tests their whole timeouts
  /// bundled behind `unsaved_work_gate_test`'s session, green alone. A
  /// test ends with none (`flutter_test_config.dart`).
  void forgetEveryBake() {
    _store.forgetEveryBake();
    _lastBake = Future<void>.value();
  }

}

/// One baked stroke sample: the picture.
///
/// ↩️It carried the ink under the preset's name too, a byte a column, from
/// H38 again (2026-09-11: 「슬라이더 공용 텍스트ui 그대로 재사용」): the name
/// wrote in the slider's column-by-column ink, and the bake measured the
/// ground for it off the very bytes the image was uploaded from. F-82 (유저
/// 2026-09-11 19:28) put the name on a plate in a fixed colour
/// (`BrushNameLabel`), and the measurement went with it.
class BrushStrokeSample {
  const BrushStrokeSample({required this.image});

  final ui.Image image;

  BrushStrokeSample cloneImage() => BrushStrokeSample(image: image.clone());
}

/// One preview bake, start to finish: the swatch's stroke laid on the
/// engine as the canvas lays a stroke ([strokeLandedOverTurns]) over
/// nothing, read with no wait for the GPU, and widened to the pixel format
/// the upload wants.
///
/// 🚨THE ENGINE LAYS IT, AS IT LAYS THE CANVAS'S (card brush-previews-read-
/// their-tips-on-the-cpu, 유저 「cpu로하는거 최대한 전부 싹 다 gpu로」):
/// its tips, its edge, its pile, its second tip's view and its ceiling are
/// the canvas's by being the same kernels. ↩️Till 2026-12-17 a worker
/// isolate rasterized it on the CPU through the coverage oracle
/// (`forEachBrushPixelCoverage`), the canvas's laws written for it once
/// more — the dab settling at its opacity (F-205), its share
/// (`stampShareOf`) and its edge that does not pile (Q4) — 🔬52 swatches
/// in 593–606 ms on the main PC, the slowest (Dry Brush) 55–59 ms a box
/// sum a pixel.
Future<Uint8List> bakeBrushStrokeSample(
  BrushSettings settings,
  int width,
  int height,
) async {
  final landed = await strokeLandedOverTurns(
    BitmapSurface(
      canvasSize: CanvasSize(width: width, height: height),
      pasteboardReach: PasteboardReach.none,
    ),
    brushStrokeSampleDabs(settings, width, height),
  );
  final ledger = EngineTileLedger.instance;
  try {
    await ledger.copyHereOnceTold([
      for (final (coord: _, :tile) in landed) tile,
    ]);
    // Premultiplied WHITE: rgb = alpha — correct standalone, and the
    // srcIn tint at paint time only reads the alpha anyway. A pixel's four
    // bytes are one word, each byte the alpha.
    final rgba = Uint8List(width * height * 4);
    final words = rgba.buffer.asUint32List();
    for (final (:coord, :tile) in landed) {
      final pixels = tile.pixels;
      final side = tile.size;
      for (var row = 0; row < side; row += 1) {
        final y = coord.y * side + row;
        if (y >= height) {
          break;
        }
        for (var column = 0; column < side; column += 1) {
          final x = coord.x * side + column;
          if (x >= width) {
            break;
          }
          words[y * width + x] =
              pixels[(row * side + column) * 4 + 3] * 0x01010101;
        }
      }
    }
    return rgba;
  } finally {
    for (final (coord: _, :tile) in landed) {
      ledger.retire(tile);
    }
  }
}

/// The swatch's stroke: a synthetic S-curve with a 0-1-0 pressure arc,
/// each dab placed as the canvas places it and floored as a swatch's are
/// ([_floored]), both tips' dabs in the order a pen lays them, at the
/// brush's opacity floored as a swatch's ceiling (R20-B: what the list
/// shows is the quantized reality — [bakeBrushStrokeSample] lays it).
///
/// 🚨AND PLACED BY THE CANVAS'S OWN [BrushStrokeDynamics] (F-434 — 유저
/// 2026-10-21: 「브러시 도구설정의 프리뷰가 브러시 끝 모양을 안따라감? 즉
/// 실제 브러시랑 다른모양?」): the tip's 向き — fixed, the stroke's
/// direction or the pen's — its random turn, the scatter and which of
/// several tips each dab takes, on fixed throws, so two bakes of one brush
/// are one picture. ↩️Placement was left out to keep the preview
/// deterministic (R18-B, 07-18), and the tips' turns came back in as a copy
/// of their own (F-176-Q3) — so a tip that follows the stroke never turned
/// on the swatch, and a spray drew one dab where the canvas throws several.
BrushDabSequence brushStrokeSampleDabs(
  BrushSettings settings,
  int width,
  int height,
) {
  final dabs = <BrushDab>[];
  // A brush with a second tip draws a second stroke, piled on its own
  // plane by the engine ([BrushDab.second]).
  final second = BrushSecondStroke.of(settings.shape, random: math.Random(1));
  final baseSize = height * 0.62;
  // The canvas's own step for this size and spacing — the preview draws by
  // the canvas's law (R20-B), and a floor of its own (0.02) stood here
  // while the canvas clamped at 0.05.
  final interpolator = BrushDabInterpolator.of(settings.shape);
  final spacingRatio = BrushToolState.clampSpacing(settings.spacing);
  final walk = BrushDabWalk(interpolator, spacingOf: (_) => spacingRatio);
  // How far apart the curve is read: a step of the spacing, and close enough
  // for a wide one to be measured along the curve.
  final reach = math.min(
    interpolator.strideForBrushSize(
      baseSize,
      interpolator.spacingForBrushSize(baseSize, spacingRatio),
    ),
    stampStepFor(baseSize),
  );
  final margin = baseSize * 0.5 + 1;
  final run = width - margin * 2;
  final swing = height * 0.18;

  const curveSteps = 512;
  CanvasPoint curveAt(int step) {
    final t = step / curveSteps;
    return CanvasPoint(
      x: margin + t * run,
      y: height / 2 + math.sin(t * math.pi * 2) * swing,
    );
  }

  // The brush's 入り抜き by the canvas's own measure, as long against the
  // swatch's size as against the brush's.
  final scale = baseSize / settings.size;
  final inAndOut = BrushInAndOutAlong(
    settings.inAndOut.copyWith(
      inLength: settings.inAndOut.inLength * scale,
      outLength: settings.inAndOut.outLength * scale,
    ),
    from: curveAt(0),
    length: lengthThrough([
      for (var step = 0; step <= curveSteps; step += 1) curveAt(step),
    ]),
  );
  // Of the brush's flow, before its stamps are thinned for how close they
  // lie ([BrushShape.stampFlowAt]).
  final leastFlow = settings.shape
      .copyWith(flow: 0.05)
      .stampFlowAt(baseSize);
  BrushDab floored(BrushDab dab) => _floored(dab, leastFlow: leastFlow);
  BrushDab? previousDab;
  var sinceRead = 0.0;
  var sequence = 0;
  final dynamics = BrushStrokeDynamics(
    settings: BrushEditCanvasInputSettings.fromShape(settings.shape),
    random: math.Random(0),
    tipRandom: math.Random(0),
  );
  for (var step = 0; step <= curveSteps; step += 1) {
    final t = step / curveSteps;
    final point = curveAt(step);
    final x = point.x;
    final y = point.y;
    inAndOut.goTo(point);
    final toNext = point.distanceTo(curveAt(step + 1));
    if (step > 0 && step < curveSteps && sinceRead + toNext <= reach) {
      sinceRead += toNext;
      continue;
    }
    sinceRead = toNext;

    final pressure = math.sin(t * math.pi).clamp(0.08, 1.0).toDouble();
    // BB-3: the preview's synthetic pressure arc rides the SAME curves as
    // real strokes, so the list shows the configured taper (size/opacity/
    // flow/hardness alike). ⛔It used to ride a COPY of them — the same four
    // multiplications written a third time. Now it runs the one law and
    // keeps only what is its own: the floors below.
    //
    // ⚠️F-12: the base opacity is 1.0 and the tool's opacity caps the
    // ACCUMULATED swatch once, at the end — on the dab it would not cap
    // anything, and the preview would go on darkening past the setting
    // exactly the way the canvas did.
    final laid = walk.to(
      BrushDab(
        center: point,
        color: 0xFF000000,
        size: baseSize,
        opacity: 1.0,
        flow: settings.shape.stampFlowAt(baseSize),
        hardness: settings.hardness,
        falloff: settings.falloff,
        pressure: pressure,
        sequence: sequence,
        roundness: settings.roundness,
        angleDegrees: settings.angleDegrees,
        tipMask: settings.tipMask,
        dual: settings.shape.dualView,
        keepsDarkest: settings.keepsDarkestDab,
        textureMask: settings.textureMask,
        textureScale: settings.textureScale,
        textureOnStroke: settings.textureOnStroke,
        textureDensity: settings.shape.stampTextureDensity,
        textureMode: settings.textureMode,
        // The swatch has to show the brush the canvas will draw, so the
        // edge step belongs here too.
        antiAlias: settings.antiAlias,
        // 🤔A blur brush's swatch shows its SHAPE, as an eraser's does: the
        // swatch is one plane of coverage over nothing, and a blur over
        // nothing moves nothing. Showing the blur itself needs something
        // under it to smear — I-75 round ⓑ (설계 10-27).
        blurs: false,
      ),
      firstSequence: sequence,
    );
    if (laid.isEmpty) {
      continue;
    }
    final curved = sweptFromSizeToSize(
      inAndOut.taper([
        for (final dab in laid)
          applyBrushInputDynamics(dab, shape: settings.shape),
      ]),
      previous: previousDab,
    );
    previousDab = curved.last;
    // The curve's own heading here: the canvas reads the pen's last move,
    // and its opening dab waits for the first (H43) — which is this.
    final heading = strokeDirectionDegrees(
      from: CanvasPoint(x: x, y: y),
      to: CanvasPoint(
        x: x + run,
        y: y + math.cos(t * math.pi * 2) * math.pi * 2 * swing,
      ),
    );
    final placed = dynamics.apply(
      curved,
      firstSequence: sequence,
      directionDegrees: heading,
    );
    sequence += placed.length;
    dabs.addAll(placed.map(floored));
    // The second tip's stroke along the curve — the canvas's one producer
    // of it ([BrushSecondStroke]).
    if (second != null) {
      final along = second.follow(
        curved,
        firstSequence: sequence,
        directionDegrees: heading,
      );
      dabs.addAll(along.map(floored));
    }
  }

  // The ceiling, once, on what the dabs accumulated (F-12 — the stroke's
  // opacity). Floored the way the per-dab value has always been: the row
  // has to show the brush's SHAPE at any setting, so a swatch never fades
  // to nothing.
  return BrushDabSequence(dabs, settings.opacity.clamp(0.05, 1.0));
}

/// [placed], one dab as the stroke placed it, as a swatch lays it: its
/// floors, then resolved as the pen's dabs are
/// ([BrushTipStampCache.resolveDab] — R20-B: its size on the pen's
/// quarter-pixel steps, a tip that is not round baked as the pen bakes
/// it).
///
/// 🚨THE FLOORS ARE THE PREVIEW'S OWN, and that is why they stayed here
/// rather than moving into the law: a swatch has to show the brush's
/// SHAPE at any setting, so it never fades to nothing and never thins
/// below one pixel. The canvas has no such duty.
///
/// ↩️Unresolved from 2026-12-17 (d64e00ad6, as the swatch moved onto the
/// engine) to its next landing: every size a dab of the pressure arc
/// reached was its own, a round tip's tables made anew for each, and a
/// tip that is not round went to the engine as no pen lays it.
BrushDab _floored(
  BrushDab placed, {
  required double leastFlow,
}) => BrushTipStampCache.instance.resolveDab(
  placed.copyWith(
    size: math.max(1.0, placed.size),
    opacity: placed.opacity.clamp(0.05, 1.0),
    flow: placed.flow.clamp(leastFlow, 1.0),
  ),
);
