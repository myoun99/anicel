import 'dart:math' as math;

import '../models/brush_dab.dart';
import '../models/brush_shape.dart';
import '../models/canvas_point.dart';
import 'brush_dab_share.dart';
import 'input/pen_readings.dart';

/// Lightweight Brush T2 dab spacing/interpolation.
///
/// This keeps input sampling independent from Flutter pointer types. The spacing
/// interval is based on the materialized brush size and editor-session spacing
/// ratio, never finer than [finestDabStep].
class BrushDabInterpolator {
  const BrushDabInterpolator({
    this.adjustsFlowBySpacing = true,
    this.sweeps = false,
  });

  /// How [shape]'s strokes are laid along.
  BrushDabInterpolator.of(BrushShape shape)
    : this(
        adjustsFlowBySpacing: shape.adjustsFlowBySpacing,
        sweeps: !shape.dealsEachDab,
      );

  /// Whether a dab sweeps the stretch it stands for, its tip laid at each
  /// step of the spacing ([BrushDab.sweep]) — the dabs then as far apart as
  /// [dabStrideFor] lets them stand. Without it a dab is a step.
  final bool sweeps;

  /// See `BrushShape.adjustsFlowBySpacing`: without it a dab carries no
  /// [BrushDab.pathStep], and lays whole.
  final bool adjustsFlowBySpacing;

  double spacingForBrushSize(double brushSize, double spacingRatio) {
    if (!brushSize.isFinite || brushSize <= 0 || !spacingRatio.isFinite) {
      return 1.0;
    }
    return math.max(finestDabStep, brushSize * spacingRatio);
  }

  /// How far apart the dabs of a brush [brushSize] across stand at most:
  /// its [spacing], or the stretch one may sweep where they [sweeps].
  double strideForBrushSize(double brushSize, double spacing) =>
      sweeps ? math.max(dabStrideFor(brushSize), spacing) : spacing;

  /// What a dab at [to] sweeps, laid in steps of [spacing] since [from] —
  /// null where that is one step, or a dab is a step.
  BrushDabSweep? sweepBetween(
    CanvasPoint from,
    CanvasPoint to, {
    required double stretch,
    required double spacing,
  }) {
    final stamps = sweeps ? (stretch / spacing).ceil() : 1;
    return stamps < 2
        ? null
        : BrushDabSweep(
            backX: from.x - to.x,
            backY: from.y - to.y,
            stamps: stamps,
          );
  }

  List<BrushDab> interpolate({
    required BrushDab? previous,
    required BrushDab nextRaw,
    required int firstSequence,
    double spacingRatio = 0.25,
  }) {
    if (previous == null) {
      return [nextRaw.copyWith(sequence: firstSequence)];
    }

    final spacing = spacingForBrushSize(nextRaw.size, spacingRatio);
    final distance = previous.center.distanceTo(nextRaw.center);
    if (distance < spacing) {
      return const <BrushDab>[];
    }

    final stride = strideForBrushSize(nextRaw.size, spacing);
    final stepCount = math.max(1, (distance / stride).ceil());
    final sweep = sweepBetween(
      previous.center,
      CanvasPoint.lerp(previous.center, nextRaw.center, 1 / stepCount),
      stretch: distance / stepCount,
      spacing: spacing,
    );
    final previousPressure = previous.pressure;
    final pressureDelta = nextRaw.pressure - previousPressure;
    // ⚠️Both ends have to have REPORTED a tilt for the ramp to mean anything.
    // Within one stroke they always agree — the device does not change
    // mid-stroke — so the null arm is the whole no-tilt-device case, and it
    // carries absence forward rather than inventing an upright pen.
    final previousAltitude = previous.tiltAltitude;
    final nextAltitude = nextRaw.tiltAltitude;
    final altitudeDelta = (previousAltitude == null || nextAltitude == null)
        ? null
        : nextAltitude - previousAltitude;
    final previousTwist = previous.twistDegrees;
    final nextTwist = nextRaw.twistDegrees;
    return List<BrushDab>.generate(stepCount, (index) {
      final fraction = (index + 1) / stepCount;
      return nextRaw.copyWith(
        center: CanvasPoint.lerp(previous.center, nextRaw.center, fraction),
        // Interpolate pressure along the segment so pressure-driven size or
        // opacity ramps smoothly between input samples instead of snapping
        // to the endpoint value on every inserted dab.
        pressure: previousPressure + pressureDelta * fraction,
        // 🚨AND THE LEAN, for exactly the same reason. This was pressure-only
        // until 速度 sent someone through both interpolators: the tilt round
        // made 傾き drive the curves but never reached the LIVE one, so every
        // dab between two pointer readings wore the endpoint's lean and a
        // tilt brush stepped instead of ramping. The pin that would have said
        // so was watching `brushInputSamplesToBrushDabs` — an offline
        // placement path nothing in `lib/` called, since DELETED (`c7fff282`).
        //
        //
        // The azimuth and the twist ramp too, the SHORT way round the circle
        // ([turnedBetween]): each turns a tip now — 向き's ペンの方向 and
        // ペン軸の回転 (F-176-Q4 · Q9) — and riding along from `nextRaw`
        // they turned it in steps. ↩️The azimuth rode along while nothing
        // read it, and kept riding when ペンの方向 gave it a reader.
        tiltAltitude: altitudeDelta == null
            ? nextAltitude
            : previousAltitude! + altitudeDelta * fraction,
        tiltAzimuthDegrees: altitudeDelta == null
            ? nextRaw.tiltAzimuthDegrees
            : turnedBetween(
                previous.tiltAzimuthDegrees,
                nextRaw.tiltAzimuthDegrees,
                fraction,
              ),
        twistDegrees: previousTwist == null || nextTwist == null
            ? nextTwist
            : turnedBetween(previousTwist, nextTwist, fraction),
        // ⛔SPEED IS DELIBERATELY NOT INTERPOLATED, and it is not an
        // oversight to fix: it rides along from `nextRaw` because it is a
        // property of the MOVE this call is subdividing. Every dab here was
        // laid during the one hand movement that carried the pen from
        // `previous` to `nextRaw`, so they all travelled at its speed.
        sequence: firstSequence + index,
        // The stretch of the stroke each dab stands for (`BrushDab.pathStep`)
        // — the subdivision's ACTUAL spacing, anywhere from half the step
        // up: it follows the pointer's pace from one move to the next, and
        // the dabs a move lays pile up by what they really cover.
        // ↩️It was the step itself while the share was baked into the stamp
        // (board `one-pixel-steps-change-a-brush-with-its-size`, the first
        // try): a stamp baked per pace would have baked a new mask per move.
        // The share is read in the kernel now, so nothing is baked.
        pathStep: adjustsFlowBySpacing ? distance / stepCount : null,
        sweep: sweep,
      );
    });
  }
}

/// [dabs] each growing along its sweep from the size of the one before it —
/// of [previous], the first —, once the pen and the line have said what size
/// each is.
List<BrushDab> sweptFromSizeToSize(
  List<BrushDab> dabs, {
  required BrushDab? previous,
}) {
  final grown = <BrushDab>[];
  var before = previous;
  for (final dab in dabs) {
    grown.add(_grown(dab, before));
    before = dab;
  }
  return grown;
}

BrushDab _grown(BrushDab dab, BrushDab? before) {
  final sweep = dab.sweep;
  return sweep == null || before == null || before.size == dab.size
      ? dab
      : dab.copyWith(sweep: sweep.grownFrom(before.size, to: dab.size));
}
