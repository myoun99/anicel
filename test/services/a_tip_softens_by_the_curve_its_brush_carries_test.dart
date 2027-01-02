import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_flow_by_spacing.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_tip_falloff.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/brush_dab_dirty_region.dart';
import 'package:anicel/src/services/brush_dab_kernel.dart' show stampsLaidFor;
import 'package:anicel/src/services/brush_dab_tip_geometry.dart';
import 'package:anicel/src/services/mark_under_a_pixel.dart';
import 'package:anicel/src/services/pen_tips_made_ahead.dart';
import 'package:anicel/src/services/round_tip_profile.dart';

import '../helpers/a_dab_laid_alone.dart';
import '../helpers/round_tip_entries.dart';

/// 📏A nib brought in from Clip Studio softens as Clip Studio softens it
/// ([BrushTipFalloff.soft], card
/// every-column-of-a-clip-studio-brush-is-measured-or-guessed), wherever a
/// round tip's hardness is read; a brush of ours goes on by its ramp.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BrushDab dab({
    double size = 40,
    double hardness = 0,
    double flow = 1,
    double roundness = 1,
    BrushTipFalloff falloff = BrushTipFalloff.soft,
    BrushAntiAlias antiAlias = BrushAntiAlias.medium,
    double at = 128,
    BrushDabSweep? sweep,
  }) => BrushDab(
    center: CanvasPoint(x: at, y: at),
    color: 0xFF000000,
    size: size,
    opacity: 1,
    flow: flow,
    hardness: hardness,
    falloff: falloff,
    pressure: 1,
    sequence: 0,
    roundness: roundness,
    antiAlias: antiAlias,
    sweep: sweep,
    pathStep: sweep?.length,
  );

  /// Clip Studio's, [out] of the radius from the middle, as it was fitted.
  double curve(double hardness, double out) {
    final q = 1 - math.max(hardness, 0.01);
    final (inner, outer) = (1 - q * (0.808 + 0.64 * q), 1 + q / 2);
    final t = ((out - inner) / (outer - inner)).clamp(0.0, 1.0);
    return t < 0.5 ? 1 - 2 * t * t : 2 * (1 - t) * (1 - t);
  }

  test('a big stamp lies along the curve, past its size', () {
    for (final (hardness, out, level) in [
      // Half hard, at nine tenths of the radius: 94 of 255 in Clip Studio.
      (0.5, 0.9, 94),
      (0.5, 0.4, 255),
      (0.5, 1.2, 2),
      (0.0, 0.0, null),
      (0.0, 0.5, null),
      (0.0, 1.0, null),
      (0.0, 1.4, null),
      (0.8, 1.0, null),
    ]) {
      final profile = brushDabTipGeometry(
        dab(size: 200, hardness: hardness),
      ).profile!;
      final laid = radialEntry(profile, profile.coverage, out * 100);
      expect(
        laid,
        closeTo(curve(hardness, out), 0.002),
        reason: '$hardness at $out',
      );
      if (level != null) {
        expect(laid * 255, closeTo(level, 1));
      }
      expect(
        radialEntry(profile, profile.pile, out * 100),
        greaterThanOrEqualTo(laid),
        reason: 'all of it piles',
      );
    }
  });

  test('the engine lays all of it, in the region a dab says it reaches', () {
    for (final roundness in [1.0, 0.5]) {
      final soft = dab(roundness: roundness);
      final laid = aDabLaidAlone(soft);
      final region = dirtyRegionForBrushDab(soft)!;
      var furthest = 0.0;
      for (final (x, y) in laid.keys) {
        expect(x, inInclusiveRange(region.left, region.rightExclusive - 1));
        expect(y, inInclusiveRange(region.top, region.bottomExclusive - 1));
        furthest = math.max(furthest, (x + 0.5 - 128).abs());
      }
      // A stamp of 40 across is laid 27 and more from its middle.
      expect(furthest, inInclusiveRange(26, 30), reason: '$roundness');
      expect(
        laid[(128 + 24, 128)],
        closeTo(curve(0, 24.5 / 20), 0.02),
        reason: '$roundness',
      );
    }
  });

  // 📏One stamp of Clip Studio's at 강, a pixel's middle at a time from its
  // rim in (검증/메인PC 2026-12-31): 30 px at three hardnesses.
  test('its edge is its step\'s ramp in from its rim, times its curve', () {
    double at(double hardness, double distance) {
      final profile = brushDabTipGeometry(
        dab(size: 30, hardness: hardness, antiAlias: BrushAntiAlias.high),
      ).profile!;
      return 255 * radialEntry(profile, profile.coverage, distance);
    }

    for (final (inward, level) in [(1.5, 109.0), (2.5, 182.0), (4.5, 255.0)]) {
      expect(at(1, 15 - inward), closeTo(level, 2), reason: '$inward in');
    }
    expect(at(0.95, 15.375 - 1.875), closeTo(136, 3));
    expect(at(0.9, 15.75 - 2.25), closeTo(163, 3));
    for (final (step, wide) in [
      (BrushAntiAlias.low, 1.5),
      (BrushAntiAlias.medium, 2.5),
      (BrushAntiAlias.high, 3.5),
    ]) {
      final profile = brushDabTipGeometry(
        dab(size: 70, hardness: 1, antiAlias: step),
      ).profile!;
      expect(profile.holdsAnEdge, isFalse, reason: 'it piles');
      double of(double inward) =>
          radialEntry(profile, profile.coverage, 35 - inward);
      expect(of(wide / 2), closeTo(0.5, 0.01), reason: '$step');
      expect(of(wide + 0.625), 1, reason: '$step');
    }
    expect(
      brushDabTipGeometry(
        dab(size: 70, hardness: 1, falloff: BrushTipFalloff.ramp),
      ).profile!.holdsAnEdge,
      isTrue,
      reason: 'ours does not',
    );
  });

  test('a nib narrower than its ramp is a cone', () {
    final laid = aDabLaidAlone(
      dab(size: 6, hardness: 1, antiAlias: BrushAntiAlias.high),
    );
    // A third of its disc, and a pixel's read of it.
    expect(laid.values.reduce((a, b) => a + b), closeTo(math.pi * 3, 0.3));
    expect(laid.values.reduce(math.max), lessThan(1));
  });

  // 📏88.7 at 30 by 9 px and 1920 at 100 by 30 (the same day).
  test('a flat stamp holds the ink of Clip Studio\'s', () {
    for (final (size, ink, off) in [(30.0, 88.7, 6.0), (100.0, 1920.4, 60.0)]) {
      final laid = aDabLaidAlone(
        dab(
          size: size,
          hardness: 1,
          roundness: 0.3,
          antiAlias: BrushAntiAlias.high,
        ),
      );
      expect(
        laid.values.reduce((a, b) => a + b),
        closeTo(ink, off),
        reason: '$size',
      );
    }
  });

  test('a flat one\'s ramp runs along its rows, and not along its radius '
      'besides', () {
    BrushDabTipGeometry flat(BrushAntiAlias step) => brushDabTipGeometry(
      dab(hardness: 0.5, roundness: 0.3, antiAlias: step),
    );
    for (final step in [
      BrushAntiAlias.low,
      BrushAntiAlias.medium,
      BrushAntiAlias.high,
    ]) {
      expect(flat(step).ramp, step.edge.piling);
      expect(
        flat(step).profile!.coverage,
        flat(BrushAntiAlias.none).profile!.coverage,
        reason: 'its curve alone at $step',
      );
    }
    for (final other in [
      dab(hardness: 0.5),
      dab(hardness: 0.5, roundness: 0.3, falloff: BrushTipFalloff.ramp),
    ]) {
      expect(brushDabTipGeometry(other).ramp, 0, reason: 'round, and ours');
    }
  });

  test('a flat one\'s stretch is laid half its ramp apart, a ramp wider than '
      'half the tip as wide as that', () {
    int laid(double size, double long) {
      final flat = dab(
        size: size,
        hardness: 1,
        roundness: 0.3,
        antiAlias: BrushAntiAlias.high,
        sweep: BrushDabSweep(backX: -long, backY: 0, stamps: 100),
      );
      return stampsLaidFor(flat, brushDabTipGeometry(flat));
    }

    // 1.75 apart, and 0.9.
    expect(laid(30, 10), 6);
    expect(laid(12, 4), 5);
  });

  test('at 없음 a soft one keeps its curve whole, and a hard one is cut', () {
    final none = brushDabTipGeometry(
      dab(size: 200, hardness: 0.5, antiAlias: BrushAntiAlias.none),
    ).profile!;
    expect(
      radialEntry(none, none.coverage, 118),
      closeTo(curve(0.5, 1.18), 0.002),
    );
    expect(
      aDabLaidAlone(
        dab(hardness: 1, antiAlias: BrushAntiAlias.none),
      ).values.toSet(),
      {1.0},
    );
    expect(
      aDabLaidAlone(
        dab(antiAlias: BrushAntiAlias.none, falloff: BrushTipFalloff.ramp),
      ).values.toSet(),
      {1.0},
      reason: 'ours is cut there',
    );
  });

  test('its stamps pile to whole at the rim of the size too', () {
    final once = dab(flow: 0.5);
    final laid = dabsLaidAlone([for (var n = 0; n < 150; n += 1) once]);
    expect(laid[(128 + 19, 128)], greaterThan(0.98));
  });

  test('a small circle lays the area of its curve under its ramp', () {
    for (final (size, hardness) in [(3.0, 0.0), (4.0, 0.5), (1.0, 0.8)]) {
      final laid = aDabLaidAlone(dab(size: size, hardness: hardness));
      double ink(double across, double down) {
        const fine = 40;
        final radius = size / 2;
        final rim = radius * (1 + (1 - math.max(hardness, 0.01)) / 2);
        final wide = math.min(BrushAntiAlias.medium.edge.piling, radius);
        var sum = 0.0;
        for (var i = 0; i < fine; i += 1) {
          for (var j = 0; j < fine; j += 1) {
            final (x, y) = (across + (i + 0.5) / fine, down + (j + 0.5) / fine);
            final out = math.sqrt(x * x + y * y);
            sum +=
                curve(hardness, out / radius) *
                ((rim - out) / wide).clamp(0.0, 1.0);
          }
        }
        return sum / (fine * fine);
      }

      for (final (x, y) in [(0, 0), (1, 0), (1, 1), (2, 0)]) {
        expect(
          laid[(128 + x, 128 + y)] ?? 0,
          closeTo(ink(x.toDouble(), y.toDouble()), 0.01),
          reason: '$size at $hardness, ($x, $y)',
        );
      }
    }
  });

  test('a tiny aliased one stays where it was laid', () {
    BrushDab tiny(BrushTipFalloff falloff) => dab(
      size: 1,
      falloff: falloff,
      antiAlias: BrushAntiAlias.none,
      at: 128.2,
    );
    final soft = tiny(BrushTipFalloff.soft);
    expect(liftedToOnePixel(soft).center, soft.center);
    expect(
      liftedToOnePixel(tiny(BrushTipFalloff.ramp)).center,
      CanvasPoint(x: 128.5, y: 128.5),
    );
  });

  test('a pen\'s small circles of it are made ahead', () async {
    final asks = smallCircleAsksOf(
      hardness: 76 / 128,
      falloff: BrushTipFalloff.soft,
      step: BrushAntiAlias.low,
    );
    await RoundTipProfile.madeAhead(asks);
    final here = RoundTipProfile.debugMadeHere;
    for (var quarter = 4; quarter <= 20; quarter += 1) {
      aDabLaidAlone(
        dab(
          size: quarter / 4,
          hardness: 76 / 128,
          antiAlias: BrushAntiAlias.low,
        ),
      );
    }
    expect(RoundTipProfile.debugMadeHere, here);
  });

  test('a brush and a dab keep it, and say nothing of a ramp', () {
    final brush = BrushSettings(hardness: 0.5, falloff: BrushTipFalloff.soft);
    expect(BrushSettings.fromJson(brush.toJson()), brush);
    expect(BrushSettings(hardness: 0.5).toJson(), isNot(contains('falloff')));
    final soft = dab();
    expect(BrushDab.fromJson(soft.toJson()), soft);
    expect(
      dab(falloff: BrushTipFalloff.ramp).toJson(),
      isNot(contains('falloff')),
    );
    final both = BrushSettings(
      dualFlow: 0.3,
      dualFlowBySpacing: BrushFlowBySpacing.scaled,
    );
    expect(BrushSettings.fromJson(both.toJson()), both);
    expect(
      BrushSettings().toJson().keys.where((key) => key.startsWith('dualFlow')),
      isEmpty,
    );
  });
}
