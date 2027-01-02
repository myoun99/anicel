import 'dart:math' as math;

import '../models/brush_flow_by_spacing.dart';
import '../models/brush_preset.dart';
import '../models/brush_settings.dart';
import '../models/brush_shape.dart';
import 'brush_dab_interpolator.dart';
import 'brush_dab_share.dart';
import 'brush_preset_defaults.dart';

/// Says that what it stands in — a library, a brush pack, what the hand set
/// on a brush — was written since a gap is laid as it is written: one
/// without it holds the gaps its stamps stood nearer than, and is read with
/// them where they stood ([withItsStampsWhereTheyStood]).
///
/// ↩️A library said `gapsLaidAsWritten` from 2026-12-30 to 2027-01-02, in no
/// build that was handed out, and only the built-ins' gaps had been drawn in
/// when it did: it is one more that does not say this.
const String stampsStandAtTheGap = 'stampsStandAtTheGap';

/// The gap each of these built-ins was given till 2026-12-30, and its second
/// tip's: what a library saved before then holds of them
/// ([withItsStampsWhereTheyStood]).
const Map<String, ({double? spacing, double? dualSpacing})> gapsAsFirstGiven = {
  'builtin-rough-edge': (spacing: null, dualSpacing: 0.5),
  'builtin-dry-ink': (spacing: null, dualSpacing: 0.4),
  'builtin-chalk-preset': (spacing: 0.2, dualSpacing: null),
  'builtin-charcoal': (spacing: 0.12, dualSpacing: 1.0),
  'builtin-grit-spray': (spacing: null, dualSpacing: 0.5),
  'builtin-splatter-preset': (spacing: 0.9, dualSpacing: null),
  'builtin-stipple': (spacing: 0.6, dualSpacing: null),
  'builtin-sponge': (spacing: 0.35, dualSpacing: null),
  'builtin-cloud': (spacing: 0.25, dualSpacing: null),
  'builtin-concrete': (spacing: null, dualSpacing: 0.4),
  'builtin-grass': (spacing: 0.45, dualSpacing: null),
  'builtin-sparkle': (spacing: 1.2, dualSpacing: null),
  'builtin-snow': (spacing: 1.0, dualSpacing: null),
  'builtin-bubble': (spacing: 1.4, dualSpacing: null),
  'builtin-leaves': (spacing: 0.9, dualSpacing: null),
};

/// [preset] with its stamps where they stood before a gap was laid as it is
/// written: nearer than it says, so that what it draws stays.
///
/// 🗣️유저 2027-01-02 (a-stamps-gap-follows-the-pens-pace-Q1): 「전의 모습을
/// 지킨다」, of every brush a library held, whoever made it. ↩️From 12-30 it
/// was the built-ins' alone, and a brush somebody had made or brought in with
/// a gap of a quarter lay a quarter less ink.
///
/// A built-in whose gap is the one it was given takes the one picked for it;
/// one that stands at that already stays. Any other takes the gap its stamps
/// stood at ([gapItsStampsStoodAt]), at its own size.
BrushPreset withItsStampsWhereTheyStood(BrushPreset preset) {
  final given = gapsAsFirstGiven[preset.id.value];
  final settings = preset.settings;
  final drawnIn = stampsWhereTheyStood(settings);
  if (given == null) {
    return preset.copyWith(settings: drawnIn);
  }
  final now = defaultBrushPresets
      .firstWhere((builtIn) => builtIn.id == preset.id)
      .settings;
  double gapOf(
    double Function(BrushSettings settings) of, {
    required double? given,
  }) => given != null && (of(settings) == given || of(settings) == of(now))
      ? of(now)
      : of(drawnIn);
  return preset.copyWith(
    settings: settings.copyWith(
      spacing: gapOf((of) => of.spacing, given: given.spacing),
      dualSpacing: gapOf((of) => of.dualSpacing, given: given.dualSpacing),
    ),
  );
}

/// [settings] with the stamps of its [first] tip and its [second] where they
/// stood, their gaps written before one was laid as it is written.
///
/// ⚠️One that holds its stamps a least gap apart ([BrushShape.leastGap])
/// stays: it was brought in since, by the gap Clip Studio lays.
BrushSettings stampsWhereTheyStood(
  BrushSettings settings, {
  bool first = true,
  bool second = true,
}) {
  final shape = settings.shape;
  if (shape.leastGap > 0) {
    return settings;
  }
  return settings.copyWith(
    spacing: first ? gapItsStampsStoodAt(shape, settings.size) : null,
    dualSpacing: switch (shape.secondTip) {
      final tip? when second => gapItsStampsStoodAt(
        tip,
        settings.size * shape.dualMaskScale,
      ),
      _ => null,
    },
  );
}

/// How far apart the stamps of [shape]'s brush, [size] across, stood before
/// 2026-12-30, in its size: each move of the pen was cut into even steps that
/// ended at it, from half the gap to the whole of it by the pen's pace. The
/// stamps a line of it held are counted for readings three to six pixels
/// apart — an ordinary hand's —, and the gap that lays as many is given.
///
/// 📏The gaps of the built-ins, picked by the ink they lay, stand within a
/// tenth of these; a stroke of one of 25 or 50 % stands within a seventh of
/// the ink it lay, slow or quick, where its gap laid as written took a
/// quarter to a third of it away.
double gapItsStampsStoodAt(BrushShape shape, double size) {
  final gap = shape.spacing;
  final evened = shape.flowBySpacing == BrushFlowBySpacing.evened;
  if (size <= 0 || (evened && gap * size <= stampStepFor(size))) {
    return gap;
  }
  final laid = BrushDabInterpolator.of(shape);
  final spacing = laid.spacingForBrushSize(size, gap);
  final stride = laid.strideForBrushSize(size, spacing);
  const paces = 31;
  var held = 0.0;
  for (var at = 0; at < paces; at += 1) {
    final reading = 3 + 3 * at / (paces - 1);
    final move = reading * (spacing / reading).ceil();
    final dabs = (move / stride).ceil();
    final stamps = laid.sweeps ? (move / dabs / spacing).ceil() : 1;
    held += dabs * stamps / move;
  }
  final stood = (paces / held / size * 1000).roundToDouble() / 1000;
  return math.min(gap, math.max(stood, BrushShape.minSpacing));
}
