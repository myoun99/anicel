import 'package:flutter/painting.dart' show EdgeInsets, Rect;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/composite_effect_paint.dart';

import '../helpers/a_chain_planned.dart';
import '../helpers/an_effect_sampled.dart';

/// 🗣️fx-made-light-by-one-law (유저 2026-10-29 「fx들 가볍게 하는 로직은
/// 서로 최대한 법 통일하면서 알아서해줘. 근본구조적으로」): an effect at its
/// kind's strength of nothing changes no pixel whatever its other values say
/// — ONE law ([EffectKind.strength]) where each blur used to ask its own
/// `<= 0` — so the resolver drops it and nothing downstream pays for it.
void main() {
  // A strength of nothing with something else moved: the case the defaults
  // alone never caught.
  final noStrength = <String, ResolvedLayerEffect>{
    'a Gaussian of no blurriness, repeating the edge': fx(
      EffectKind.blur,
      {'blurriness': 0, 'repeatEdgePixels': 1},
    ),
    'a directional blur of no length, turned': fx(
      EffectKind.directionalBlur,
      {'blurLength': 0, 'direction': 45},
    ),
    'a radial blur of no amount, zooming': fx(EffectKind.radialBlur, {
      'amount': 0,
      'type': 1,
    }),
    'a tint of no amount, white mapped to red': fx(EffectKind.tint, {
      'amountToTint': 0,
      'mapWhiteTo': 0xFFFF0000 + 0.0,
    }),
    // Nor does it by the clock it runs on by.
    'a ripple of no radius, its rings run out': fx(
      EffectKind.ripple,
      {'rippleRadius': 0, 'ripplePhase': -90},
    ),
    'a camera lens blur of no radius, its iris turned': fx(
      EffectKind.cameraLensBlur,
      {'blurRadius': 0, 'irisRotation': 30},
    ),
    'bevelled edges of no light, wider': fx(
      EffectKind.bevelEdges,
      {'lightIntensity': 0, 'edgeThickness': 0.4},
    ),
  };

  for (final MapEntry(key: name, value: effect) in noStrength.entries) {
    test('$name changes no pixel', () {
      expect(
        effect.kind.parameters.any(
          (spec) => effect.parameter(spec.id) != spec.defaultValue,
        ),
        isTrue,
        reason: '⛔전제: a value other than its strength is moved',
      );
      expect(effect.isNoOp, isTrue);
    });
  }

  // A chain handed one past the resolver — a test's, a reader's of its own
  // — asks the same question once, where its paint is resolved.
  for (final MapEntry(key: name, value: effect) in noStrength.entries) {
    test('$name takes no step and grows no buffer', () {
      final plan = resolveCompositeEffectPlan([
        effect,
      ], paper: const Rect.fromLTWH(0, 0, 64, 48));
      expect(plan.isSingleDraw, isTrue);
      expect(plan.outsetPixels, EdgeInsets.zero);
      expect(plan.finalEffects, isEmpty);
    });
  }

  test('a strength above nothing changes pixels', () {
    for (final kind in EffectKind.values) {
      final strength = kind.strength;
      if (strength == null) {
        continue;
      }
      expect(
        fx(
          kind,
          {strength: 1},
          layers: {if (kind.isToldByARow) 'told by': const LayerId('m')},
        ).isNoOp,
        isFalse,
        reason: '$kind at a $strength of 1',
      );
    }
  });

  test('one another row tells changes pixels at its defaults once it names '
      'one, and none by any value till then', () {
    const named = {'displacementLayer': LayerId('m')};
    const moved = {'mostAcross': 30.0};
    expect(fx(EffectKind.displacementMap, moved).isNoOp, isTrue);
    expect(
      fx(EffectKind.displacementMap, const {}, layers: named).isNoOp,
      isFalse,
    );
    expect(
      fx(EffectKind.displacementMap, moved, layers: named).namingNoRow.isNoOp,
      isTrue,
    );
    expect(
      fx(
        EffectKind.gradientWipe,
        const {'wipeSoftness': 50},
        layers: {'gradientLayer': const LayerId('m')},
      ).isNoOp,
      isTrue,
      reason: 'one that has not begun',
    );
  });

  test('a kind with no strength is a no-op only at its defaults', () {
    expect(EffectKind.brightnessContrast.strength, isNull);
    expect(fx(EffectKind.brightnessContrast, const {}).isNoOp, isTrue);
    expect(
      fx(EffectKind.brightnessContrast, const {'brightness': 10}).isNoOp,
      isFalse,
    );
  });
}
