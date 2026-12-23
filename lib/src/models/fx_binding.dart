import 'cut.dart';
import 'layer_effect.dart';

/// What a route knows that a chain's samples do not: the second their frame
/// comes at ([effectsOnTheClock]), and what a plugin's effect is run with
/// ([ResolvedLayerEffect.run]). [effects] — a chain of [cut] at its frame
/// [frameIndex], a row's, a folder's, an adjustment's or the V row's over
/// the cut — with what runs on by itself where that second has it and each
/// plugin that runs there run, and [effects] itself where neither is.
///
/// Handed to the plan where a route can say so — a device's builds, a
/// project's frame rate, a store of pictures (`deviceFxBinding`); null where
/// a route has none of them, as `hasPlugin: null` reads none as missing
/// (🗣️I-132-Q28).
typedef FxBinding =
    List<ResolvedLayerEffect> Function(
      List<ResolvedLayerEffect> effects, {
      required Cut cut,
      required int frameIndex,
    });
