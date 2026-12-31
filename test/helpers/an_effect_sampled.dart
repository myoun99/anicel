import 'dart:math' as math;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mask_outline.dart';

/// [kind] sampled at its defaults but for [lanes] — a value by its
/// parameter's id —, standing on [points] and reading the rows [layers]
/// name, its curves and its strips as [handDrawn] has them, a mask [drawn],
/// of [frame] where one is told, or [ran] so far. Its
/// effect opacity, the last of an effect's values, is among them where
/// [lanes] name it.
ResolvedLayerEffect fx(
  EffectKind kind,
  Map<String, double> lanes, {
  Map<String, CanvasPoint?> points = const {},
  Map<String, LayerId?> layers = const {},
  Map<String, DrawnValue> handDrawn = const {},
  MaskDrawn? drawn,
  int? frame,
  double? ran,
}) {
  // ↩️A lane [kind] has none of was passed over: a wave asked for at half its
  // Effect Opacity was laid whole, and its test held nothing of the half.
  // (A table of cases writes a point's two numbers `at.x` and `at.y`.)
  assert(
    lanes.keys.every(
      (id) => kind.specs.any((spec) => spec.id == id.split('.').first),
    ),
    '$kind has not all of ${lanes.keys}',
  );
  return ResolvedLayerEffect(
    kind: kind,
    values: [
      for (final spec in kind.parameters) lanes[spec.id] ?? spec.defaultValue,
      ?lanes[effectOpacitySpec.id],
    ],
    points: points,
    layers: layers,
    handDrawn: {
      if (kind != EffectKind.mask)
        for (final spec in kind.specs) spec.id: ?spec.restsDrawn,
      ...handDrawn,
    },
    drawn: drawn,
    frame: frame,
    ran: ran,
  );
}

/// A point [by] picks, on a paper 128 wide and 96 tall.
CanvasPoint somewhere(math.Random by) => CanvasPoint(
  x: 20 + by.nextDouble() * 88,
  y: 16 + by.nextDouble() * 64,
);

/// A value [spec] may hold, none of them so far that nothing shows.
double someOf(EffectParameterSpec spec, math.Random by) {
  const words = {EffectParameterUnit.choice, EffectParameterUnit.flag};
  if (words.contains(spec.unit)) {
    return by.nextInt(spec.maximum.round() + 1).toDouble();
  }
  if (spec.unit == EffectParameterUnit.color) {
    return (0xFF000000 | by.nextInt(0x1000000)).toDouble();
  }
  if (spec.unit == EffectParameterUnit.degrees) {
    return spec.clamp(by.nextDouble() * 300 - 100);
  }
  final end = by.nextBool() ? spec.maximum : spec.minimum;
  final most = math.min(40, (spec.maximum - spec.minimum) * .4);
  return spec.clamp(
    spec.defaultValue +
        (end - spec.defaultValue).clamp(-most, most) *
            (.2 + .7 * by.nextDouble()),
  );
}
