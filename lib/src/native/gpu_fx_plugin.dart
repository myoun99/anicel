import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/bounded_memo.dart';
import '../models/app_gpu_settings.dart';
import '../models/canvas_size.dart';
import '../models/effect_parameter_spec.dart';
import '../models/fx_plugin_description.dart';
import '../models/fx_plugin_run.dart';
import 'app_gpu_engine.dart';
import 'plan_plugins.dart'
    show EngineFxPluginInput, engineTilesOf, landedApart;

/// What opening a plugin's WGSL came to: the plugin, or the engine's words
/// of why not.
typedef GpuFxPluginOpened = ({GpuFxPlugin? plugin, String? refusal});

/// A GPU fx plugin (fx spec 2) opened on the app's engine: its reach run
/// on the CPU, its picture on the GPU, each pixel of a run cut once it
/// spends this machine's share ([AppGpuSettings.pluginShare]), or what the
/// plugin says one spends where that is less (the engine's to ask) — or,
/// opened not to be cut, no run cut on the device.
///
/// ⚠️Asked by one isolate at a time — its runs told by the engine, each
/// waited for by none ([render]); [close] lets it go once none is on its
/// way.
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

  /// Whether this build reads a plugin that needs the Anicel [version]
  /// names ([GpuPlugin.readsAnicel]) — null where it names none.
  static bool? readsAnicel(String version) => GpuPlugin.readsAnicel(version);

  GpuPlugin? _plugin;
  final List<GpuPluginValue> _kinds;

  static FxPluginShare get _share => AppGpu.settings.value.pluginShare;

  /// None: it is open as it is made ([open], [opening]).
  @override
  Future<void>? get toCome => null;

  /// Its plugin's, read as it opened ([GpuPlugin.readsTheMoment]).
  @override
  final bool readsTheMoment;

  GpuPluginAsked _asked(
    Float64List values,
    FxPluginMoment moment,
    CanvasSize paper,
  ) => (
    values: values,
    kinds: _kinds,
    frame: moment.frameIndex,
    time: moment.time,
    rate: moment.frameRate,
    scale: moment.scale,
    paper: (width: paper.width, height: paper.height),
  );

  /// Each reach the plugin has said, by all it says one from: the bits of
  /// its values, what of the moment it reads, the paper, and what it might
  /// spend.
  ///
  /// 🔬A frame's plan asks the same reach over and over (Surface Pro 11,
  /// S5_BA cut 352 — about twelve times, 검증/서피스 2026-12-23, card
  /// an-endless-plugin-stalls-the-app): a plugin whose reach never ends
  /// spent its whole share at each, 83 ms, and held the isolate the app's
  /// frames are built on a second a frame. Asked once, it is 83 ms — for
  /// all the frames of a cut, where the plugin reads no moment.
  final BoundedMemo<
    (Object, CanvasSize, int, String),
    ({FxPluginReach? reach})
  >
  _said = BoundedMemo(256);

  @override
  FxPluginReach? reach(
    Float64List values,
    FxPluginMoment moment,
    CanvasSize paper,
  ) {
    final plugin = _plugin;
    if (plugin == null) {
      return null;
    }
    final share = _share.reachShare;
    final bits = values.buffer.asUint16List(
      values.offsetInBytes,
      values.lengthInBytes ~/ Uint16List.bytesPerElement,
    );
    return _said.resolve(
      (readOf(moment), paper, share, String.fromCharCodes(bits)),
      () => (reach: _reachOf(plugin, _asked(values, moment, paper), share)),
    ).reach;
  }

  static FxPluginReach? _reachOf(
    GpuPlugin plugin,
    GpuPluginAsked asked,
    int share,
  ) {
    try {
      return plugin.reach(asked, share: share);
    } on StateError {
      return null;
    }
  }

  /// The runs on their way ([render]): [close] frees the plugin once the
  /// last of them has ended, never under one.
  int _running = 0;

  /// Told by the engine once the last of the run's cuts is read
  /// ([GpuPlugin.rendered]): neither the isolate that asks nor the
  /// engine's thread waits for the GPU meanwhile.
  ///
  /// 🧭관제 2026-11-12 08:5x (float-warp-resamples-in-the-c-engine): 「그
  /// 142–158 ms 동안 UI 스레드(또는 래스터 스레드)가 붙잡히는가 … 붙잡으면 이
  /// 레인 안에서 그 통과를 UI 밖으로 내고」. 🔬Surface Pro 11, profile,
  /// S5_BA cut 352, a box dragged over a row under a device plugin, a step
  /// 4,061,184 pixels: this run 72–94 ms p50 on the UI thread each time
  /// the box moved, and the read of its input 56–60 ms
  /// (`EngineFxPluginInput`, which reads none since). ↩️Till 2026-11-25 it
  /// went on a worker whose waits for the GPU — a batch of chunks at a
  /// time — held the engine's thread, every body handed it meanwhile
  /// standing behind (card the-first-stroke-on-a-frame-come-to-runs-its-
  /// plugins-once, 관제 2026-11-25 「told 막고 읽기 → 안 막게」).
  ///
  /// What it made lands in the engine's pool here, as a stroke's does: on
  /// the device, with no wait for the GPU ([landedApart]).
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
    final EngineFxPluginInput(
      :read,
      :picture,
      :paperOnTheGrid,
      :paper,
      :givenUp,
    ) = input as EngineFxPluginInput;
    _running += 1;
    try {
      return await landedApart(
        () => plugin.rendered(
          read,
          picture,
          paperOnTheGrid,
          _asked(values, moment, paper),
          share: _share.share,
          since: _sinceOf(since),
          givenUp: givenUp,
        ),
      );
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

/// [since] as the engine is told it: the first tile changed and how many
/// columns and rows from it, and how far the run before read.
GpuPluginSince? _sinceOf(FxPluginSince? since) => switch (since) {
  null => null,
  (:final changed, :final far) => (changed: engineTilesOf(changed), far: far),
};

/// How a value of [unit] reaches the plugin — the doubles
/// `fxPluginValuesOf` gives it, as the engine makes them its integers and
/// its floats (prelude.wgsl's `AnicelFrame`).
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
  EffectParameterUnit.path ||
  EffectParameterUnit.curve ||
  EffectParameterUnit.strip ||
  EffectParameterUnit.mesh ||
  EffectParameterUnit.command =>
    throw ArgumentError.value(unit, 'unit', 'no plugin declares one'),
};
