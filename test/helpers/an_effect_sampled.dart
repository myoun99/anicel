import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/mask_outline.dart';

/// [kind] sampled at its defaults but for [lanes] — a value by its
/// parameter's id —, standing on [points] and reading the rows [layers]
/// name, a mask [drawn], of [frame] where one is told.
ResolvedLayerEffect fx(
  EffectKind kind,
  Map<String, double> lanes, {
  Map<String, CanvasPoint?> points = const {},
  Map<String, LayerId?> layers = const {},
  MaskDrawn? drawn,
  int? frame,
}) => ResolvedLayerEffect(
  kind: kind,
  values: [
    for (final spec in kind.parameters) lanes[spec.id] ?? spec.defaultValue,
  ],
  points: points,
  layers: layers,
  drawn: drawn,
  frame: frame,
);
