import 'dart:math' as math;

import '../models/brush_dab.dart';
import '../models/brush_flow_by_spacing.dart';
import '../models/brush_shape.dart';
import '../models/canvas_point.dart';
import 'brush_dab_share.dart';
import 'input/pen_readings.dart';
import 'takes_back.dart';

/// Lightweight Brush T2 dab spacing/interpolation.
///
/// This keeps input sampling independent from Flutter pointer types. The spacing
/// interval is based on the materialized brush size and editor-session spacing
/// ratio, never finer than [leastGap].
class BrushDabInterpolator {
  const BrushDabInterpolator({
    this.evens = true,
    this.sweeps = false,
    this.strideShare = 1,
    double leastGap = 0,
  }) : leastGap = leastGap > finestDabStep ? leastGap : finestDabStep;

  /// How [shape]'s strokes are laid along.
  BrushDabInterpolator.of(BrushShape shape)
    : this(
        evens: shape.flowBySpacing == BrushFlowBySpacing.evened,
        sweeps: !shape.dealsEachDab,
        strideShare: shape.mixesGroundColor ? shape.roundness : 1,
        leastGap: shape.leastStampGap,
      );

  /// The least a stamp stands from the next, in canvas pixels: the finest
  /// there is ([finestDabStep]), or the brush's own
  /// ([BrushShape.leastStampGap]).
  final double leastGap;

  /// Whether a dab sweeps the stretch it stands for, its tip laid at each
  /// step of the spacing ([BrushDab.sweep]) — the dabs then as far apart as
  /// [dabStrideFor] lets them stand. Without it a dab is a step.
  final bool sweeps;

  /// How much of its size a dab's longest stretch is worked out by: a mixing
  /// brush's thickness, by which its stamps are told ([stampStepOf]).
  ///
  /// ⚠️A dab is one step of the mixing, and one over more than a whole stamp
  /// picks up and lays as a single one: a tip 4 px thick and 34 wide swept
  /// four stamps' worth at a time.
  final double strideShare;

  /// Whether the dabs are evened by their spacing
  /// ([BrushFlowBySpacing.evened]): without it a dab carries no
  /// [BrushDab.pathStep], and lays whole.
  final bool evens;

  double spacingForBrushSize(double brushSize, double spacingRatio) {
    if (!brushSize.isFinite || brushSize <= 0 || !spacingRatio.isFinite) {
      return 1.0;
    }
    return math.max(leastGap, brushSize * spacingRatio);
  }

  /// How far apart the dabs of a brush [brushSize] across stand at most:
  /// its [spacing], or the stretch one may sweep where they [sweeps].
  double strideForBrushSize(double brushSize, double spacing) =>
      sweeps
      ? math.max(dabStrideFor(brushSize * strideShare), spacing)
      : spacing;

  /// How many steps of [spacing] a dab of a brush [brushSize] across sweeps
  /// at most: as many as lie whole in its stride.
  int mostStepsADab(double brushSize, double spacing) => math.max(
    1,
    (strideForBrushSize(brushSize, spacing) / spacing + _meets).floor(),
  );

  /// Whether a stamp of [dab]'s brush laid every [spacing] lays whole
  /// ([laysWholeOver]).
  bool laysWholeStamps(BrushDab dab, {required double spacing}) =>
      laysWholeOver(evens ? spacing : null, dab);

  /// [dab] standing for the [stretch] since [from], its tip laid [stamps]
  /// times along it.
  BrushDab over(
    BrushDab dab, {
    required CanvasPoint from,
    required double stretch,
    required int stamps,
  }) => dab.copyWith(
    pathStep: evens ? stretch : null,
    sweep: stamps < 2
        ? null
        : BrushDabSweep(
            backX: from.x - dab.center.x,
            backY: from.y - dab.center.y,
            stamps: stamps,
          ),
  );
}

/// How near two places along a line, in steps or in pixels, are one: what
/// adding up its moves rounds off is far under it.
const double _meets = 1e-6;

/// One line's dabs, laid along the pen's readings as they come ([to]).
///
/// 🚨A STAMP LAID WHOLE STANDS A WHOLE STEP FROM THE LAST, MEASURED ALONG
/// THE WAY THE PEN WENT (유저 2026-12-30: 「간격이라는 시스템이 제대로
/// 되있나」, card a-stamps-gap-follows-the-pens-pace): what a move goes past
/// the last stamp counts toward the next ([_since]), so one way is one row
/// of stamps, however fast the pen went it and however many readings told of
/// it. The last stands up to a step behind the pen.
/// ↩️Till then every move was cut into even steps that ended at the pen: the
/// stamps stood from half the spacing to the whole of it apart by the pen's
/// pace, piled up darker for it, and went straight across what the pen
/// turned inside a step.
///
/// A dab that lays its SHARE of a stamp (`stampShareOf` — nearer than a
/// tenth of its size) is laid to the pen itself: the share is of the stretch
/// it stands for, so the line is as dark at any pace, and ends at the pen.
class BrushDabWalk {
  BrushDabWalk(this._laid, {required this.spacingOf});

  /// How the dabs are laid.
  final BrushDabInterpolator _laid;

  /// The share of the size from a dab to the next, asked once of every dab
  /// the line goes on from: a throw of dice is a stamp's, not a reading's.
  final double Function(BrushDab dab) spacingOf;

  /// The dab the line goes on from, as the readings made it — and the share
  /// of the size from it to the next.
  BrushDab? _last;
  double _spacingRatio = 0;

  /// The reading before, and how far along the way it lies past [_last].
  late BrushDab _reading;
  double _since = 0;

  /// The next reading opens a line of its own.
  void restart() => _last = null;

  /// ⚠️Once a reading has come: [_reading] is none before.
  TakesBack mark() {
    final (last, ratio) = (_last, _spacingRatio);
    final (reading, since) = (_reading, _since);
    return () {
      _last = last;
      _spacingRatio = ratio;
      _reading = reading;
      _since = since;
    };
  }

  /// The dabs from the reading before to [reading], numbered from
  /// [firstSequence] — none where it lies short of the next.
  List<BrushDab> to(BrushDab reading, {required int firstSequence}) {
    final dabs = <BrushDab>[];
    if (_last == null) {
      _goesOnFrom(reading);
      dabs.add(reading.copyWith(sequence: firstSequence));
    } else {
      _laysTo(reading, dabs, firstSequence);
    }
    _reading = reading;
    return dabs;
  }

  void _laysTo(BrushDab reading, List<BrushDab> dabs, int firstSequence) {
    final from = _reading;
    final length = from.center.distanceTo(reading.center);
    if (!length.isFinite) {
      // A vector layer's points come here as its file says them: a place
      // that is none would be walked to for ever.
      throw ArgumentError.value(reading.center, 'reading');
    }
    var at = 0.0;
    while (true) {
      final spacing = _laid.spacingForBrushSize(reading.size, _spacingRatio);
      if (!_laid.laysWholeStamps(reading, spacing: spacing)) {
        _laysShares(reading, dabs, firstSequence, spacing: spacing);
        return;
      }
      final next = at + spacing - _since;
      if (next > length + _meets) {
        _since += length - at;
        return;
      }
      // A sweep is straight: the way since the last stamp is where that one
      // lies on this very move.
      final steps = _since > 0
          ? 1
          : ((length - at) / spacing + _meets).floor().clamp(
              1,
              _laid.mostStepsADab(reading.size, spacing),
            );
      at = math.min(length, next + (steps - 1) * spacing);
      final dab = _laid.over(
        _between(
          from,
          reading,
          length > 0 ? at / length : 1,
          sequence: firstSequence + dabs.length,
        ),
        from: _last!.center,
        stretch: spacing * steps,
        stamps: steps,
      );
      dabs.add(dab);
      _goesOnFrom(dab);
    }
  }

  /// From the last dab to [reading], in even stretches that end there.
  void _laysShares(
    BrushDab reading,
    List<BrushDab> dabs,
    int firstSequence, {
    required double spacing,
  }) {
    final last = _last!;
    final distance = last.center.distanceTo(reading.center);
    if (distance < spacing) {
      return;
    }
    final stride = _laid.strideForBrushSize(reading.size, spacing);
    final count = math.max(1, (distance / stride).ceil());
    // ↩️A dab stands for the stretch it is really laid over, anywhere from
    // half a step up. It was the step itself while the share was baked into
    // the stamp (board `one-pixel-steps-change-a-brush-with-its-size`, the
    // first try): a stamp baked per pace would have baked a new mask per
    // move. The share is read in the kernel now, so nothing is baked.
    final stretch = distance / count;
    final stamps = _laid.sweeps ? (stretch / spacing).ceil() : 1;
    var before = last;
    for (var index = 1; index <= count; index += 1) {
      before = _laid.over(
        _between(
          last,
          reading,
          index / count,
          sequence: firstSequence + dabs.length,
        ),
        from: before.center,
        stretch: stretch,
        stamps: stamps,
      );
      dabs.add(before);
    }
    _goesOnFrom(before);
  }

  void _goesOnFrom(BrushDab dab) {
    _last = dab;
    _spacingRatio = spacingOf(dab);
    _since = 0;
  }
}

/// What the pen read [fraction] of the way from [previous] to [next].
///
/// ⛔SPEED IS DELIBERATELY NOT INTERPOLATED, and it is not an oversight to
/// fix: it rides along from [next] because it is a property of the MOVE
/// between the two. Every dab here was laid during the one hand movement
/// that carried the pen from [previous] to [next], so they all travelled at
/// its speed.
BrushDab _between(
  BrushDab previous,
  BrushDab next,
  double fraction, {
  required int sequence,
}) {
  // ⚠️Both ends have to have REPORTED a tilt for the ramp to mean anything.
  // Within one stroke they always agree — the device does not change
  // mid-stroke — so the null arm is the whole no-tilt-device case, and it
  // carries absence forward rather than inventing an upright pen.
  final previousAltitude = previous.tiltAltitude;
  final nextAltitude = next.tiltAltitude;
  final altitudeDelta = (previousAltitude == null || nextAltitude == null)
      ? null
      : nextAltitude - previousAltitude;
  final previousTwist = previous.twistDegrees;
  final nextTwist = next.twistDegrees;
  return next.copyWith(
    center: CanvasPoint.lerp(previous.center, next.center, fraction),
    // Interpolate pressure along the segment so pressure-driven size or
    // opacity ramps smoothly between input samples instead of snapping to
    // the endpoint value on every inserted dab.
    pressure:
        previous.pressure + (next.pressure - previous.pressure) * fraction,
    // 🚨AND THE LEAN, for exactly the same reason: ↩️it was pressure-only,
    // so every dab between two readings wore the endpoint's lean and a tilt
    // brush stepped instead of ramping (`c7fff282`).
    //
    // The azimuth and the twist ramp too, the SHORT way round the circle
    // ([turnedBetween]): each turns a tip — 向き's ペンの方向 and
    // ペン軸の回転 (F-176-Q4 · Q9) — and riding along from [next] they
    // turned it in steps.
    tiltAltitude: altitudeDelta == null
        ? nextAltitude
        : previousAltitude! + altitudeDelta * fraction,
    tiltAzimuthDegrees: altitudeDelta == null
        ? next.tiltAzimuthDegrees
        : turnedBetween(
            previous.tiltAzimuthDegrees,
            next.tiltAzimuthDegrees,
            fraction,
          ),
    twistDegrees: previousTwist == null || nextTwist == null
        ? nextTwist
        : turnedBetween(previousTwist, nextTwist, fraction),
    sequence: sequence,
  );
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
