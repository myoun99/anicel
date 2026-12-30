import 'dart:async';

import '../models/brush_anti_alias.dart';
import '../models/brush_dab.dart';
import '../models/brush_shape.dart';
import '../models/brush_tip_falloff.dart';
import '../models/canvas_point.dart';
import 'brush_dab_tip_geometry.dart';
import 'brush_tip_stamp_cache.dart';
import 'round_tip_profile.dart';

/// The small circles a pen of [shape] lays, their square tables made ahead
/// on a worker ([RoundTipProfile.madeAhead]) — so its stroke finds them
/// made, and the UI's thread makes none mid-stroke. Asked whenever the
/// brush in hand changes; what is made or on its way is not asked again.
///
/// A picture tip and an ellipse have no square tables (a circle's alone
/// are read by area — `squareReadRadius`), and their radial ones are made
/// in microseconds as a stroke meets them.
void penTipsMadeAhead(BrushShape shape) {
  if (shape.tipMask != null || shape.roundness < 1.0) {
    return;
  }
  unawaited(
    RoundTipProfile.madeAhead(
      smallCircleAsksOf(
        hardness: shape.hardness,
        falloff: shape.falloff,
        step: shape.antiAlias,
      ),
    ),
  );
}

/// What a pen of [hardness] at [step] asks [RoundTipProfile.of] for at
/// every size its dabs are resolved to ([BrushTipStampCache.resolveDab] —
/// its steps of a size, one under a pixel lifted to one) up to the square
/// read's radius — each once.
///
/// ⚠️At the brush's own hardness: one whose pressure moves it
/// (`hardnessPressureCurve`) meets others the stroke makes as it goes.
List<RoundTipAsk> smallCircleAsksOf({
  required double hardness,
  required BrushAntiAlias step,
  BrushTipFalloff falloff = BrushTipFalloff.ramp,
}) {
  final asks = <RoundTipAsk>{};
  final steps = BrushTipStampCache.quantizeSizeStep(squareReadRadius * 2);
  for (var sized = 1; sized <= steps; sized += 1) {
    final dab = BrushTipStampCache.instance.resolveDab(
      BrushDab(
        center: CanvasPoint(x: 0, y: 0),
        color: 0xFF000000,
        size: BrushTipStampCache.dequantizeSize(sized),
        opacity: 1,
        flow: 1,
        hardness: hardness,
        falloff: falloff,
        pressure: 1,
        sequence: 0,
        antiAlias: step,
      ),
    );
    if (roundTipAskOf(brushDabTipNumbers(dab)) case final ask?
        when ask.antiAliasedCircle && ask.radius <= squareReadRadius) {
      asks.add(ask);
    }
  }
  return [...asks];
}
