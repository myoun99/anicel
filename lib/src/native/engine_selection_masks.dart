import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import 'app_gpu_engine.dart';

/// A selection's mask made on the engine (gpu-int-spec-canvas 1b S1 · S2):
/// the selection's kernels, one set for the app, and the mask of a
/// selection asked of them — kept for the clip that asked, as long as it
/// lives ([keptFor]).
abstract final class EngineSelectionMasks {
  static GpuSelectionMasks get kernels => _kernels.kept;
  static final _kernels = AppKernels<GpuSelectionMasks>(
    GpuSelectionMasks.new,
    GpuSelectionMasks.opening,
    (kernels) => kernels.free(),
  );

  /// Ahead of the first stroke under a selection.
  static Future<void> warm() => _kernels.warm();

  /// The bytes the kernels keep between their folds — the bit planes a
  /// selection is folded in, kept for the next — for the memory census.
  static int get keptPlaneBytes => _kernels.compiled?.bytes ?? 0;

  /// The OS says memory is tight: what the kernels keep goes.
  static void letGoIdle() => _kernels.compiled?.letGo();

  /// Test seam: how many masks have been made.
  @visibleForTesting
  static int debugMade = 0;

  static final _masks = KeptOnTheAppsEngine<Expando<Object>>();

  static Expando<Object> get _of => _masks.of(Expando.new);

  /// [clip]'s mask on the engine the app has — a selection's, a fill
  /// piece's coverage, or an area's pieces' coverages together
  /// (`canvas_flood_fill.dart`): [make]'s the first time it is asked there,
  /// and let go of with [clip], or by [letGo], or once what [layingAgain]
  /// lays that made it is laid — what reads a selection on the engine (a
  /// stroke's landings, a stamp's) asks its clip at each landing, and the
  /// clip holds what was made, as a stamp holds its picture
  /// (`EngineStampPictures`).
  ///
  /// ↩️Till 2026-11-14 the live stroke kept the one it made and freed it as
  /// it ended, and a stamp's landing made its own: two holders of one mask,
  /// and a fill's pieces would each have made it again.
  static T keptFor<T extends Object>(Object clip, T Function() make) =>
      (_of[clip] ??= _made(clip, make)) as T;

  static Object _made(Object clip, Object Function() make) {
    _madeLayingAgain?.add(clip);
    return make();
  }

  /// [layAgain] — a landing made again on the engine the app has, the
  /// device it was made on gone (`EngineTileLedger`) —, and every mask it
  /// made there to lay it ([keptFor]) let go of once it returns: asked for
  /// again, each is made again. One asked inside another lets go of what
  /// it made with the outermost.
  ///
  /// 🗣️masks-made-again-after-a-loss-stay-with-the-historys-region (유저
  /// F-627-Q2: 「지금처럼 다시만드는것으로 문제없음. 리셋이 그리 잦은게아니기때문」
  /// · 브러시/렌더링 2026-12-01 07:57 ④: what lays a stamp again after a
  /// landing laid again makes it again): a mask is made again by each
  /// landing laid again that asks it, as a picture is. 🔬Kept, each stayed
  /// with its clip — a confirm's, whose selection the history keeps
  /// (`BrushLiftMoveHistoryCommand.regionBefore`) —: 154.1 MB of masks after
  /// a loss once two confirms were laid again (S5_BA cut 352, Surface Pro
  /// 11, 2026-12-01 12:53), 3.8 MB before it.
  static T layingAgain<T>(T Function() layAgain) {
    final made = _madeLayingAgain;
    if (made != null) {
      return layAgain();
    }
    final madeHere = _madeLayingAgain = [];
    try {
      return layAgain();
    } finally {
      _madeLayingAgain = null;
      madeHere.forEach(letGo);
    }
  }

  /// The clips whose masks [layingAgain] made, while one lays.
  static List<Object>? _madeLayingAgain;

  /// Lets go of what [keptFor] keeps for [clip] on the engine the app has:
  /// asked for again there, it is made again. The engine lets a mask go on
  /// its thread behind every job handed there before.
  ///
  /// 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive
  /// (브러시/렌더링 2026-12-01 11:36): what a confirmed box's erase was laid
  /// under goes as its pictures went (ⓑ) — `EngineStampPictures.letGo`.
  static void letGo(Object clip) => _of[clip] = null;

  /// Test seam: how many areas have been asked for ([area]).
  @visibleForTesting
  static int debugAreasAsked = 0;

  /// The AREA [spelled] (`CanvasSelectionRegion.spelled`) over [box],
  /// finished as a fill finishes what it flooded — softened past its
  /// outline where [antiAlias] — over [parts] of the box alone, and cut
  /// into a mask for each, in their order (`GpuSelectionMasks.area`): what
  /// an area's pieces are laid of, none of them read back, and its range,
  /// read whole (`canvas_flood_fill.dart`). Nothing waits.
  ///
  /// 🚨AN AREA IS LAID AS IT IS DRAWN: it is never grown. The flood's
  /// expand closes the hairline between a fill and the ink it stopped at,
  /// and an area never reads the ink (I-190-Q6, 유저 2026-12-04: 「도구가
  /// 다르니까 다르게 두는게 보통」). ↩️Until then the fill tool's shape fill
  /// was grown by the BUCKET's expand, a value its own panel never showed
  /// (the shape tool's was 0) — one setting answering two tools.
  static List<GpuMask> area(
    ({Uint32List program, Float64List points}) spelled, {
    required ({int left, int top, int width, int height}) box,
    required bool antiAlias,
    required List<({int left, int top, int width, int height})> parts,
  }) {
    debugAreasAsked += 1;
    return kernels.area(
      program: spelled.program,
      points: spelled.points,
      x: box.left,
      y: box.top,
      width: box.width,
      height: box.height,
      expand: 0,
      antiAlias: antiAlias,
      parts: parts,
    );
  }

  /// The selection [spelled] (`CanvasSelectionRegion.spelled`) over [box],
  /// finished by [grow], [feather] and [antiAlias], on the engine — the one
  /// maker of a selection's mask. Let go of with the object ([keptFor]
  /// keeps it for a clip).
  static GpuMask of(
    ({Uint32List program, Float64List points}) spelled, {
    required ({int left, int top, int width, int height}) box,
    required int grow,
    required double feather,
    required bool antiAlias,
  }) {
    debugMade += 1;
    return kernels.selection(
      program: spelled.program,
      points: spelled.points,
      x: box.left,
      y: box.top,
      width: box.width,
      height: box.height,
      grow: grow,
      feather: feather,
      antiAlias: antiAlias,
    );
  }

  /// The part of [mask] — a selection's ([of]) — over [box], a part of its
  /// own box, as a mask of its own, its bytes there
  /// (`GpuSelectionMasks.window`): what reads a selection over a part of it
  /// alone — a lift over the ink under it (`SelectionClip.window`). Nothing
  /// waits.
  static GpuMask window(
    GpuMask mask, {
    required ({int left, int top, int width, int height}) box,
  }) {
    debugMade += 1;
    return kernels.window(
      mask,
      x: box.left,
      y: box.top,
      width: box.width,
      height: box.height,
    );
  }

  /// The selection [spelled] (`CanvasSelectionRegion.spelled`) over [box]
  /// as its hard mask's runs, a row each — its selected pixels' starts and
  /// ends in turn, columns from the box's left (`GpuSelectionMasks.runs`):
  /// what reads a selection on the CPU (`CanvasSelectionRegion
  /// .pixelRunsFor`). Waits for the GPU.
  static List<Uint32List> runs(
    ({Uint32List program, Float64List points}) spelled, {
    required ({int left, int top, int width, int height}) box,
  }) => kernels.runs(
    program: spelled.program,
    points: spelled.points,
    x: box.left,
    y: box.top,
    width: box.width,
    height: box.height,
  );

  /// [runs] told once they are read, with no wait for the GPU here
  /// (`GpuSelectionMasks.toldRuns`): what a selection asks ahead as it
  /// stands (`CanvasSelectionRegion.askRunsAhead`).
  static Future<List<Uint32List>> toldRuns(
    ({Uint32List program, Float64List points}) spelled, {
    required ({int left, int top, int width, int height}) box,
  }) => kernels.toldRuns(
    program: spelled.program,
    points: spelled.points,
    x: box.left,
    y: box.top,
    width: box.width,
    height: box.height,
  );

  /// [bytes], a byte a pixel of [box], as a mask the engine reads.
  static GpuMask ofBytes(
    Uint8List bytes, {
    required ({int left, int top, int width, int height}) box,
  }) => GpuMask(
    appGpuComposite,
    bytes,
    x: box.left,
    y: box.top,
    width: box.width,
    height: box.height,
  );

  /// The pixels of [bytes] — a byte each over [box], row after row — that
  /// the selection [by] takes any of, whole, and none elsewhere: cut on the
  /// engine (`GpuSelectionMasks.cut`) and read back for the CPU, what a
  /// held fill's mark outlines (`FillRange.coveredWithin`). Waits for the
  /// GPU.
  static Uint8List cut(
    Uint8List bytes, {
    required ({int left, int top, int width, int height}) box,
    required GpuMask by,
  }) {
    final mask = ofBytes(bytes, box: box);
    try {
      final cut = kernels.cut(mask, by);
      try {
        return cut.read();
      } finally {
        cut.free();
      }
    } finally {
      mask.free();
    }
  }

  /// Test seam: the kernels gone, as at launch.
  @visibleForTesting
  static void debugForget() => _kernels.debugForget();
}
