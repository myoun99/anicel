import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer_effect.dart';

/// 🗣️I-226-Q1 (유저 2026-12-16): 「공통 바닥부터」 — every picture effect lays
/// what it makes over what it was handed at a share of its own, AE's
/// Compositing Options ▸ Effect Opacity: one parameter, last, kept and
/// keyed as every other is.
void main() {
  ResolvedLayerEffect sampleOf(EffectKind kind, Map<String, double> set) {
    final specs = ResolvedLayerEffect(kind: kind, values: const []).specs;
    return ResolvedLayerEffect(
      kind: kind,
      values: [for (final spec in specs) set[spec.id] ?? spec.defaultValue],
    );
  }

  test('a kind that takes an effect opacity has it last, 0…100 and whole '
      'at rest; one that takes none has none', () {
    // A plug-in's are its plug-in's (a_plugin_effect_keeps_its_plugin_test).
    final kinds = EffectKind.values.where((kind) => kind != EffectKind.plugin);
    for (final kind in kinds) {
      final specs = ResolvedLayerEffect(kind: kind, values: const []).specs;
      final named = specs.where((spec) => spec.id == effectOpacitySpec.id);
      expect(
        kind.parameterSpec(effectOpacitySpec.id),
        kind.takesEffectOpacity ? same(effectOpacitySpec) : isNull,
        reason: '$kind',
      );
      if (kind.takesEffectOpacity) {
        expect(specs.last, same(effectOpacitySpec), reason: '$kind');
        expect(named, hasLength(1), reason: '$kind');
      } else {
        expect(named, isEmpty, reason: '$kind');
      }
    }
    expect(effectOpacitySpec.defaultValue, 100);
    expect((effectOpacitySpec.minimum, effectOpacitySpec.maximum), (0, 100));
    expect(
      EffectKind.values.where((kind) => kind.takesEffectOpacity),
      containsAll([EffectKind.blur, EffectKind.brightnessContrast]),
      reason: '⛔premise: the kinds the canvas paints take it',
    );
  });

  test('an effect written before it had one reads whole, and is written '
      'back as it was', () {
    final written = LayerEffect(
      id: const EffectId('e'),
      kind: EffectKind.blur,
      parameters: {'blurriness': EffectParameter(value: 12)},
    ).toJson();
    final parameters = written['parameters'] as Map<String, dynamic>?;
    expect(
      parameters?.containsKey(effectOpacitySpec.id) ?? false,
      isFalse,
      reason: 'whole is its default, which a file leaves out',
    );
    final read = LayerEffect.fromJson(written);
    expect(read.parameters[effectOpacitySpec.id]!.value, 100);
    expect(read.toJson(), written);
  });

  test('an effect laying none of what it makes changes no pixel; one laying '
      'some does', () {
    final blur = {'blurriness': 12.0};
    expect(sampleOf(EffectKind.blur, blur).isNoOp, isFalse);
    expect(sampleOf(EffectKind.blur, blur).effectOpacity, 1);
    final none = sampleOf(EffectKind.blur, {...blur, 'effectOpacity': 0});
    expect(none.isNoOp, isTrue);
    final some = sampleOf(EffectKind.blur, {...blur, 'effectOpacity': 40});
    expect(some.isNoOp, isFalse);
    expect(some.effectOpacity, closeTo(0.4, 1e-12));
    expect(
      sampleOf(EffectKind.blur, {'effectOpacity': 40}).isNoOp,
      isTrue,
      reason: 'a blur of nothing at any share is still nothing',
    );
  });
}
