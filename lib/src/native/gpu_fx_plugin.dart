import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/on_a_worker.dart';
import '../models/app_gpu_settings.dart';
import '../models/effect_parameter_spec.dart';
import '../models/fx_plugin_description.dart';
import '../models/fx_plugin_run.dart';
import 'app_gpu_engine.dart';
import 'engine_tile_ledger.dart';
import 'plan_plugins.dart' show EngineFxPluginInput;

/// What opening a plugin's WGSL came to: the plugin, or the engine's words
/// of why not.
typedef GpuFxPluginOpened = ({GpuFxPlugin? plugin, String? refusal});

/// A GPU fx plugin (fx spec 2) opened on the app's engine: its reach run
/// on the CPU, its picture on the GPU, each pixel of a run cut once it
/// spends this machine's share ([AppGpuSettings.pluginShare]) — or, opened
/// not to be cut, no run cut on the device.
///
/// ⚠️Asked by one isolate at a time — its runs go on a worker each
/// ([render]); [close] lets it go once none is on its way.
final class GpuFxPlugin implements FxPluginRunner {
  GpuFxPlugin._(GpuPlugin plugin, this._kinds)
    : _plugin = plugin,
      readsTheMoment = plugin.readsTheMoment;

  /// [source] checked, counted and compiled on the app's engine — with no
  /// count for the device where [cut] is false — its values read as
  /// [description]'s parameters say; or why not.
  static GpuFxPluginOpened open(
    String source,
    FxPluginDescription description, {
    required bool cut,
  }) {
    try {
      return _opened(
        GpuPlugin.open(appGpuEngine, source, cut: cut),
        description,
      );
    } on StateError catch (error) {
      return (plugin: null, refusal: error.message);
    }
  }

  /// [open] off this isolate, which goes on meanwhile ([GpuPlugin.opening])
  /// — the engine too, where the app has none open ([openAppGpuEngine]):
  /// one asked for between the app letting an engine go and the next
  /// being open waits for that one, as the frames' tools do
  /// (`appEngineFrameTools`). ⛔Not [appGpuEngine], which opens one where
  /// it is asked — the isolate the app's frames are built on, 0.6–1.2 s.
  static Future<GpuFxPluginOpened> opening(
    String source,
    FxPluginDescription description, {
    required bool cut,
  }) async {
    try {
      return _opened(
        await GpuPlugin.opening(await openAppGpuEngine(), source, cut: cut),
        description,
      );
    } on StateError catch (error) {
      return (plugin: null, refusal: error.message);
    }
  }

  static GpuFxPluginOpened _opened(
    GpuPlugin plugin,
    FxPluginDescription description,
  ) => (
    plugin: GpuFxPlugin._(plugin, [
      for (final spec in description.parameters) _kindOf(spec.unit),
    ]),
    refusal: null,
  );

  GpuPlugin? _plugin;
  final List<GpuPluginValue> _kinds;

  static FxPluginShare get _share => AppGpu.settings.value.pluginShare;

  /// None: it is open as it is made ([open], [opening]).
  @override
  Future<void>? get toCome => null;

  /// Its plugin's, read as it opened ([GpuPlugin.readsTheMoment]).
  @override
  final bool readsTheMoment;

  GpuPluginAsked _asked(Float64List values, FxPluginMoment moment) => (
    values: values,
    kinds: _kinds,
    frame: moment.frameIndex,
    time: moment.time,
    rate: moment.frameRate,
    scale: moment.scale,
  );

  @override
  int? reach(Float64List values, FxPluginMoment moment) {
    final plugin = _plugin;
    if (plugin == null) {
      return null;
    }
    try {
      return plugin.reach(
        _asked(values, moment),
        share: _share.reachShare,
      );
    } on StateError {
      return null;
    }
  }

  /// The runs on their way ([render]): [close] frees the plugin once the
  /// last of them has ended, never under one.
  int _running = 0;

  /// Run on a worker ([onAWorker]), the waits for the GPU — a chunk at a
  /// time — that worker's, so the isolate that asks goes on meanwhile.
  ///
  /// 🧭관제 2026-11-12 08:5x (float-warp-resamples-in-the-c-engine): 「그
  /// 142–158 ms 동안 UI 스레드(또는 래스터 스레드)가 붙잡히는가 … 붙잡으면 이
  /// 레인 안에서 그 통과를 UI 밖으로 내고」. 🔬Surface Pro 11, profile,
  /// S5_BA cut 352, a box dragged over a row under a device plugin, a step
  /// 4,061,184 pixels: this run 72–94 ms p50 on the UI thread each time
  /// the box moved, and the read of its input 56–60 ms
  /// (`EngineFxPluginInput`, which reads none since).
  ///
  /// What it made lands in the engine's pool here, as a stroke's does: on
  /// the device, with no wait for the GPU ([GpuPluginMade.land]).
  @override
  Future<FxPluginMade?> render({
    required FxPluginInput input,
    required Float64List values,
    required FxPluginMoment moment,
    FxPluginSince? since,
  }) async {
    final plugin = _plugin;
    if (plugin == null) {
      return null;
    }
    // ⛔No input off the engine: the plan alone makes one, where the
    // engine holds its tiles.
    final EngineFxPluginInput(:read, :picture, :paperOnTheGrid) =
        input as EngineFxPluginInput;
    _running += 1;
    try {
      final run = await _renderedOnAWorker(plugin.rendererOver(read), (
        picture: picture,
        at: paperOnTheGrid,
        asked: _asked(values, moment),
        share: _share.share,
        since: switch (since) {
          null => null,
          (
            changed: (
              :final firstX,
              :final lastX,
              :final firstY,
              :final lastY,
            ),
            :final far,
          ) =>
            (
              changed: (
                x0: firstX,
                y0: firstY,
                columns: lastX - firstX + 1,
                rows: lastY - firstY + 1,
              ),
              far: far,
            ),
        },
      ));
      if (run == null) {
        return null;
      }
      final made = plugin.made(run);
      // ⚠️What a run made on an engine the app let go meanwhile lands
      // nowhere — the next one's pool is not its
      // (a-lost-gpu-device-keeps-the-unsaved-tiles (C3) ④). Asked of the
      // engine that made it ([isTheAppsEngine]) — ⛔not of
      // [appGpuEngineOpen], which says nothing of an engine opened without
      // a word ([appGpuEngine]): none before, none after, and so the same.
      if (!isTheAppsEngine(made.engine)) {
        made.free();
        return null;
      }
      return _landed(made);
    } finally {
      _running -= 1;
      if (_running == 0 && _plugin == null) {
        _free(plugin);
      }
    }
  }

  @override
  void close() {
    final plugin = _plugin;
    _plugin = null;
    if (plugin != null && _running == 0) {
      _free(plugin);
    }
  }

  /// At once as it is closed — not once it is freed ([debugLetGo]), which
  /// waits for the runs on their way: those are the ones to tell nobody.
  @override
  bool get closed => _plugin == null;

  void _free(GpuPlugin plugin) {
    plugin.free();
    _letGo = true;
  }

  bool _letGo = false;

  /// Test seam: whether the device's build has been let go of ([close]).
  @visibleForTesting
  bool get debugLetGo => _letGo;
}

/// What a run of a plugin is asked with: its picture's place in the
/// plug-in's pixels and theirs on the tiles' grid, its values and moment,
/// each pixel's share and what changed since a run before it — plain
/// values, as a worker is handed them. What the chain kept for it the
/// renderer holds ([GpuPlugin.rendererOver]).
typedef _Run = ({
  ({int left, int top, int width, int height}) picture,
  (int, int) at,
  GpuPluginAsked asked,
  int share,
  GpuPluginSince? since,
});

/// [renderer]'s picture of [run] on a worker ([onAWorker]) — null where
/// it refused. Made here, of plain values, so the job crosses with them
/// alone.
Future<GpuPluginRun?> _renderedOnAWorker(
  GpuPluginRenderer renderer,
  _Run run,
) => onAWorker(() {
  try {
    return renderer.renderRead(
      run.picture,
      run.at,
      run.asked,
      share: run.share,
      since: run.since,
    );
  } on StateError {
    return null;
  }
});

/// Each tile of [made] in a slot of the engine's pool, by where it lies on
/// the canvas's grid ([EngineTileLedger.landWhole]), and how far it read —
/// [made] let go of once they are.
FxPluginMade _landed(GpuPluginMade made) {
  try {
    return (
      tiles: EngineTileLedger.instance.landWhole(made.rect, by: made.land),
      far: made.far,
    );
  } finally {
    made.free();
  }
}

/// How a value of [unit] reaches the plugin — the doubles
/// `fxPluginValuesOf` gives it, as the engine makes them its integers
/// (prelude.wgsl's `AnicelFrame`).
GpuPluginValue _kindOf(EffectParameterUnit unit) => switch (unit) {
  EffectParameterUnit.number ||
  EffectParameterUnit.degrees ||
  EffectParameterUnit.pixels ||
  EffectParameterUnit.hertz ||
  EffectParameterUnit.decibels ||
  EffectParameterUnit.milliseconds ||
  EffectParameterUnit.ratio ||
  EffectParameterUnit.point => GpuPluginValue.fixed,
  EffectParameterUnit.color => GpuPluginValue.channels,
  EffectParameterUnit.choice ||
  EffectParameterUnit.flag ||
  EffectParameterUnit.layer => GpuPluginValue.whole,
};
