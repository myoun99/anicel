import '../../models/bitmap_surface.dart';
import '../../models/cut.dart';
import '../../models/fx_binding.dart';
import '../../models/fx_plugin_description.dart';
import '../../models/fx_plugin_run.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/project_frame_rate.dart';
import '../../models/frame.dart';
import '../cut_frame_composite_plan.dart' show layerDrawingAt;
import 'fx_plugin_outcomes.dart';

/// The picture of [cel] of [row] as a plug-in reads it — null where there
/// is none.
typedef RowPictureResolver = FxRowPicture? Function(Layer row, Frame cel);

/// The binding of a route that knows the device and the project: what runs
/// on by itself where its frame's second at [frameRate] has it
/// ([effectsOnTheClock]), and each plugin of a chain through [runnerFor] —
/// this device's build of it, null where it has none — at that rate, each
/// row a plugin reads as [pictureOf] has its cel.
///
/// 🗣️I-132-Q34 a (유저 2026-10-30): 「어디에 걸어도 돌고」 — every plugin of
/// the chain, not the head's alone, and every chain: a row's, a folder's,
/// an adjustment's and the V row's. Each runs over what its chain made
/// before it (`PluginEffect`) — the head's of a cel over the cel, its keys
/// run. ↩️The head's of a cel ran over the cel's own pixels on the CPU
/// until it was a step of the chain
/// (float-warp-resamples-in-the-c-engine (2), 2026-11-11).
///
/// A plugin is told the frame its sample is of ([ResolvedLayerEffect.frame])
/// — the V row's chain is sampled on the track's axis — and reads the rows
/// it names at the cut's [FxBinding] frame.
///
/// Each run tells [outcomes] how it went at that same frame, the one its
/// header reads its lanes at, where it is worn ([FxPluginRun.told],
/// [ResolvedLayerEffect.worn]) — and is told as it is bound how its sample
/// went there before ([FxPluginOutcomes.toldFor]); null tells nobody.
FxBinding deviceFxBinding({
  required FxPluginRunner? Function(FxPluginDescription plugin) runnerFor,
  required ProjectFrameRate frameRate,
  required RowPictureResolver pictureOf,
  FxPluginOutcomes? outcomes,
}) => (effects, {required cut, required frameIndex}) {
  final timed = effectsOnTheClock(effects, frameRate);
  if (!timed.any((effect) => effect.kind == EffectKind.plugin)) {
    return timed;
  }
  ResolvedLayerEffect bound(ResolvedLayerEffect plugin) {
    final runner = runnerFor(plugin.plugin!);
    if (runner == null) {
      return plugin;
    }
    final told = plugin.frame ?? frameIndex;
    final worn = plugin.worn;
    final named = [
      for (final id in plugin.layers.values.nonNulls) ?cut.layers.byId(id),
    ];
    FxRowPicture? ownPictureOf(Layer row) =>
        _ownPictureAt(cut, row, frameIndex, pictureOf);
    final rows = {for (final row in named) row.id: ownPictureOf(row)};
    return plugin.withRun(
      FxPluginRun(
        told: outcomes == null || worn == null
            ? null
            : outcomes.toldFor(worn, plugin, cut: cut.id, frame: told),
        runner: runner,
        moment: (
          frameIndex: told,
          time: frameRate.frameStartSeconds(told),
          frameRate: frameRate.approximateFps,
          // A cel's own pixels; a step past them runs at its raster's.
          scale: 1,
        ),
        rows: rows,
        rowsAsBound: () =>
            named.every((row) => identical(rows[row.id], ownPictureOf(row))),
      ),
    );
  }

  return List.unmodifiable([
    for (final effect in timed)
      if (effect.kind == EffectKind.plugin) bound(effect) else effect,
  ]);
};

/// [row]'s own picture at [frameIndex] of [cut] — the cel exposed there as
/// its store holds it, with no pose and no chain (🗣️I-132-Q32 b 「그 행의
/// 변형 · fx 없이」); null where no cel is.
FxRowPicture? _ownPictureAt(
  Cut cut,
  Layer row,
  int frameIndex,
  RowPictureResolver pictureOf,
) => switch (layerDrawingAt(cut: cut, layer: row, frameIndex: frameIndex)) {
  (frame: final frame?, render: _) => pictureOf(row, frame),
  _ => null,
};
