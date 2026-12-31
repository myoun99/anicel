import 'dart:math' as math;

import '../core/alike_maths.dart' show alikePower;

/// How far from the path [random] throws a scattered stamp, of the scatter's
/// reach.
///
/// A brush with no [bias] lands at every distance as often, so its middle is
/// the densest. One with a bias is Clip Studio's 散布効果: 0 is as dense
/// everywhere in the disc, above it gathers in the middle and below it at
/// the rim, to 1 and -1 (its 粒子の偏り over 100).
///
/// 🔬Clip Studio's (검증/메인PC 2026-12-31, board an-imported-spray-brush-
/// throws-its-whole-size: a stroke 180 across at each of its five steps, how
/// dark it is by the distance from its middle — some 1,800 stamps each):
/// what is laid here is nowhere more than 3 to 4.5 of 100 off what lies
/// within a distance there, as near as so few stamps tell. ⚠️The five steps
/// are measured; what lies between them is not.
double scatterDistance(math.Random random, {required double? bias}) {
  final thrown = random.nextDouble();
  if (bias == null) {
    return thrown;
  }
  final evenly = math.sqrt(thrown);
  return bias > 0
      ? evenly * alikePower(random.nextDouble(), bias)
      : evenly - (1.0 - evenly) * bias;
}
