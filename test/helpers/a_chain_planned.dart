import 'dart:ui' as ui;

import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart';
import 'package:anicel/src/services/shaded_passes.dart';
import 'package:flutter/painting.dart' show EdgeInsets;

extension HowFarAChainPaints on CompositeEffectPlan {
  /// How far it takes what is drawn past it, a side at a time — of a small
  /// rect a way off the paper's middle, which a blur round a point takes
  /// farther to one side.
  EdgeInsets get outsetPixels {
    const input = ui.Rect.fromLTRB(24, 16, 32, 20);
    final taken = past(input);
    return EdgeInsets.fromLTRB(
      input.left - taken.left,
      input.top - taken.top,
      taken.right - input.right,
      taken.bottom - input.bottom,
    );
  }
}

/// The rasters [effect], a step of its own, is drawn in where [paper] lies.
List<ShadedPass> shadedPassesOf(
  ResolvedLayerEffect effect, {
  required ui.Rect paper,
}) {
  final plan = resolveCompositeEffectPlan([effect], paper: paper);
  return (plan.preSteps.single.lead! as ShadedEffect).passes;
}
