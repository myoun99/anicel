import 'package:anicel/src/models/layer_effect.dart';

/// [kind] as a row holds it: at its defaults but for [values], each by its
/// parameter's id.
LayerEffect effectHeld(
  EffectKind kind, [
  Map<String, double> values = const {},
]) => LayerEffect(
  id: EffectId(kind.name),
  kind: kind,
  parameters: {
    for (final MapEntry(:key, :value) in values.entries)
      key: EffectParameter(value: value),
  },
);
