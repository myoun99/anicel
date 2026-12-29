import 'dart:math' as math;

import 'layer_effect.dart';

/// The ellipse a vignette ([EffectKind.vignette]) leaves, on a paper [wide]
/// and [high]: half so wide and so high, and how many pixels its edge is
/// soft by where it is the narrower.
({(double, double) half, double softness}) vignetteOn(
  ResolvedLayerEffect effect, {
  required double wide,
  required double high,
}) => (
  half: (
    wide * effect.parameter('vignetteWidth') / 200,
    high * effect.parameter('vignetteHeight') / 200,
  ),
  softness: math.min(wide, high) * effect.parameter('vignetteFeather') / 200,
);
