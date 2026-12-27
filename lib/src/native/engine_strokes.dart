import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import 'app_gpu_engine.dart';

/// The strokes the app has made and is not drawing with: a stroke's pages
/// are kept for the next one, a device taking tens of ms to make a page
/// (rust/src/kernels/dab/stroke.rs) — kept while the engine they were made
/// on is the app's ([KeptOnTheAppsEngine]).
abstract final class EngineStrokes {
  static final _idle = KeptOnTheAppsEngine<List<GpuStroke>>((strokes) {
    for (final stroke in strokes) {
      stroke.free();
    }
  });

  static List<GpuStroke> get _atRest => _idle.of(() => []);

  /// The blur brush's kernels, one set for every stroke.
  static GpuBlurs get blurs => _blurs.kept;
  static final _blurs = AppKernels<GpuBlurs>(
    GpuBlurs.new,
    GpuBlurs.opening,
    (blurs) => blurs.free(),
  );

  /// One stroke's kernels compiled off this isolate, ahead of the first
  /// pen-down, which would otherwise wait for them.
  static Future<void> warm() async {
    if (_atRest.isEmpty) {
      _rest(await GpuStroke.opening(appGpuEngine));
    }
  }

  /// The blur brush's, ahead of its first stroke — what a stroke cannot
  /// go without ([warmBlurStrips] has the rest): 🔬the ten were 10.2 s on
  /// the main PC with eighteen test files running (11-10), the app frozen
  /// at the first blur of every launch. What a blur brush in hand reads goes
  /// on them as they come ([placeAhead]).
  static Future<void> warmBlurs() async {
    final blurs = await _blurs.warm();
    final ahead = _ahead;
    if (ahead != null && ahead.blurs) {
      blurs.placeAhead(ahead.textures);
    }
  }

  /// The kernels a blur stroke goes by strips with, the engine's to keep:
  /// a stroke goes a pass a dispatch — the same pixels, slower — till they
  /// are compiled (`GpuBlurs.compilingStrips`).
  ///
  /// ⛔Not with [warm] or [warmBlurs]: 🔬the six are nine tenths of the
  /// blur brush's ten, which are a third of all the app compiles ahead
  /// (main PC, 2026-11-11) and 7.2 s of the Surface Pro 11's compiler — a
  /// pen put down or a selection lifted would wait behind every one of
  /// them (`compileAppKernelsAhead`). ↩️The ten were one set till
  /// 2026-11-11: a blur stroke before the list was through compiled them
  /// all on the thread the app's frames are built on, 7.0–10.1 s of a
  /// stopped app within 13 s of the canvas (🗣️관제 06:42: 「같은 선이
  /// 걸린다」).
  static Future<void> warmBlurStrips() => _blurStrips.once(() async {
    final engine = appGpuEngine;
    await GpuBlurs.compilingStrips(engine);
    return engine;
  });

  /// The engine the strips were compiled on, which keeps them.
  static final _blurStrips = KeptOnTheAppsEngine<GpuEngine>();

  /// A stroke of no tiles.
  static GpuStroke take() =>
      _atRest.isEmpty ? GpuStroke(appGpuEngine) : _atRest.removeLast();

  /// Test seam: how many strokes wait for the next pen-down.
  @visibleForTesting
  static int get debugIdle => _idle.orNull?.length ?? 0;

  /// Test seam: whether [blurs] is compiled.
  @visibleForTesting
  static bool get debugBlursCompiled => _blurs.compiled != null;

  /// Test seam: the blur kernels gone, as at launch.
  @visibleForTesting
  static void debugForgetBlurs() {
    _blurs.debugForget();
    _blurStrips.forget();
  }

  /// [stroke] done with: cleared and kept for the next.
  static void giveBack(GpuStroke stroke) {
    if (isTheAppsEngine(stroke.engine)) {
      stroke.clear();
    }
    _rest(stroke);
  }

  /// Keeps [stroke], of no tiles, for the next pen-down — freed where the
  /// app has let the engine it was made on go: a pen was down, or a stroke
  /// was compiling, while its device went. What the brush in hand reads goes
  /// on it as it comes ([placeAhead]).
  static void _rest(GpuStroke stroke) {
    if (isTheAppsEngine(stroke.engine)) {
      _atRest.add(stroke);
      final ahead = _ahead;
      if (ahead != null && !ahead.blurs) {
        stroke.placeAhead(ahead.textures);
      }
    } else {
      stroke.free();
    }
  }

  /// What the brush in hand reads, and whether its strokes rub
  /// ([placeAhead]).
  static ({List<GpuDabTexture> textures, bool blurs})? _ahead;

  /// Test seam: what the brush in hand reads, as [placeAhead] was told.
  @visibleForTesting
  static ({List<GpuDabTexture> textures, bool blurs})? get debugAhead =>
      _ahead;

  /// Test seam: nothing told, as at launch.
  @visibleForTesting
  static void debugForgetAhead() => _ahead = null;

  /// [textures] — the brush in hand's paper and tips, rubbed where it
  /// [blurs] — on the engine ahead of its first dab, which then writes none
  /// of them: on the strokes at rest and each that comes to rest
  /// after, or on the blurs, compiled now or once they are ([warmBlurs]).
  ///
  /// 🔬A brush's first dab wrote its paper to the engine as it laid it, the
  /// buffer it goes on made then too: 2.4–4.3 ms of a first pile of
  /// 10.1–11.2 on the Galaxy Tab S9 Ultra for a paper of 512 a side, 20–32
  /// of 28–40 for one of 1024 (12-16, card the-first-stroke-after-launch-
  /// holds-one-screen-61-ms-on-the-surface) — at the app's first stroke and
  /// at the first after each brush picked.
  static void placeAhead(List<GpuDabTexture> textures, {required bool blurs}) {
    final asked = _ahead;
    if (textures.isEmpty) {
      _ahead = null;
      return;
    }
    if (asked != null &&
        listEquals(asked.textures, textures) &&
        asked.blurs == blurs) {
      return;
    }
    _ahead = (textures: textures, blurs: blurs);
    if (blurs) {
      _blurs.compiled?.placeAhead(textures);
      return;
    }
    for (final stroke in _idle.orNull ?? const <GpuStroke>[]) {
      stroke.placeAhead(textures);
    }
  }

  /// The bytes of the strokes kept for the next pen-down, for the memory
  /// census — beside the blurs' ([blurBytes]).
  static int get idleStrokeBytes => (_idle.orNull ?? const <GpuStroke>[])
      .fold(0, (bytes, stroke) => bytes + stroke.bytes);

  /// The bytes the blurs compiled hold.
  static int get blurBytes => _blurs.compiled?.bytes ?? 0;

  /// The OS says memory is tight: the strokes kept go.
  static void letGoIdle() {
    _blurs.compiled?.letGo();
    _idle.forget();
  }
}
