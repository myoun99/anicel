import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_falloff.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/brush_dab_tip_geometry.dart';
import 'package:anicel/src/services/brush_tip_stamp_cache.dart';
import 'package:anicel/src/services/round_tip_profile.dart';

import '../helpers/a_dab_laid_alone.dart';
import '../helpers/round_tip_entries.dart';

/// 🚨★★★ONE LAW FOR THE ANALYTIC TIP: what the geometry decides once, and a
/// round tip's tables (`RoundTipProfile`), which the engine's kernel reads.
///
/// ↩️Three routes evaluated it once: the coverage list (the commit oracle
/// and the brush preview), the tile kernel, and the stamp cache that
/// rendered a tip ONCE into a mask — so a falloff changed in one place
/// made the same brush paint two different edges depending on what
/// happened to be cached. The tile kernel wrote it out a fourth time
/// until 2026-10-23 (board
/// `the-brush-kernel-turns-a-pixel-into-tip-space-in-two-places`), the
/// stamp cache baked a round tip with it until 2026-10-25, and the last
/// CPU read of it (`tipCoverageAt` · `tipPileAt`) went 2026-12-17, when
/// only these tests read it: the engine alone reads a tip now.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BrushTipNumbers round({
    double size = 20,
    double hardness = 1,
    double roundness = 1,
    double angleDegrees = 0,
    BrushTipMask? tipMask,
    BrushTipEdge edge = (
      piling: 0.0,
      width: 0.0,
      widthPerRadius: 0.0,
      widthReach: 0.0,
      inset: 0.0,
      insetReach: 1.0,
    ),
  }) => (
    size: size,
    hardness: hardness,
    falloff: BrushTipFalloff.ramp,
    roundness: roundness,
    angleDegrees: angleDegrees,
    tipShape: BrushTipShape.round,
    tipMask: tipMask,
    edge: edge,
    threshold: false,
  );

  /// An edge [width] wide at every radius.
  BrushTipEdge flat(
    double width, {
    double inset = 0.0,
    double insetReach = 1.0,
  }) => (
    piling: 0.0,
    width: width,
    widthPerRadius: 0.0,
    widthReach: 0.0,
    inset: inset,
    insetReach: insetReach,
  );

  group('what the geometry decides once, before the pixel loop', () {
    test('a plain round tip is not an ellipse', () {
      final tip = brushTipGeometry(round());
      expect(tip.radius, 10);
      expect(tip.isRound, isTrue);
      expect(tip.isEllipse, isFalse);
      expect(
        tip.tipCos,
        1.0,
        reason:
            'the rotation terms stay identity when nothing rotates — the '
            'pixel loop reads them either way',
      );
      expect(tip.tipSin, 0.0);
      expect(tip.inverseRoundness, 1.0);
    });

    test('a quarter-turned tip turns by the table — exactly, no 6e-17', () {
      // Every kernel takes these same two numbers, so a residue here would
      // be a 90° tip that misses its lattice in all of them alike — the
      // parity suites cannot see it.
      final mask = BrushTipMask(id: 't', size: 2, alpha: Uint8List(4));
      for (final (degrees, cos, sin) in [
        (90.0, 0.0, 1.0),
        (180.0, -1.0, 0.0),
        (270.0, 0.0, -1.0),
      ]) {
        for (final tip in [
          brushTipGeometry(round(roundness: 0.5, angleDegrees: degrees)),
          brushTipGeometry(round(tipMask: mask, angleDegrees: degrees)),
        ]) {
          expect(tip.tipCos, cos, reason: '$degrees°');
          expect(tip.tipSin, sin, reason: '$degrees°');
        }
      }
    });

    test('roundness below one makes it an ellipse, and the minor radius '
        'follows the roundness', () {
      final tip = brushTipGeometry(round(roundness: 0.5));
      expect(tip.isEllipse, isTrue);
      expect(tip.minorRadius, closeTo(5, 1e-12));
      expect(tip.inverseRoundness, closeTo(2, 1e-12));
    });

    test(
      'a RASTER tip is never an ellipse — the mask carries its own shape',
      () {
        final mask = BrushTipMask(id: 't', size: 2, alpha: Uint8List(4));
        final tip = brushTipGeometry(round(roundness: 0.5, tipMask: mask));
        expect(tip.isEllipse, isFalse);
        expect(
          tip.inverseRoundness,
          closeTo(2, 1e-12),
          reason: 'the sampler still needs the roundness term to un-squash',
        );
      },
    );
  });

  /// [tip]'s profile — a round tip's, which its tables are.
  RoundTipProfile profileOf(BrushTipNumbers tip) =>
      brushTipGeometry(tip).profile!;

  /// What a round tip of [tip] lays [distance] from its centre, off its
  /// coverage table's entry there.
  double coverageAt(BrushTipNumbers tip, double distance) {
    final profile = profileOf(tip);
    return radialEntry(profile, profile.coverage, distance);
  }

  /// What of it piles there, off its pile table's.
  double pileAt(BrushTipNumbers tip, double distance) {
    final profile = profileOf(tip);
    return radialEntry(profile, profile.pile, distance);
  }

  // A round tip is two ramps and a pixel's square, read along its radius
  // (board a-one-pixel-dab-drops-out-by-where-it-lies Q4, 2026-10-25) —
  // into its tables, which ARE the law (`RoundTipProfile`): these read
  // them at their entries.
  group('the analytic round coverage', () {
    test('a HARD tip is full inside, half at its rim, and nothing half a '
        'pixel past it', () {
      final tip = round();
      expect(coverageAt(tip, 0), 1.0);
      expect(coverageAt(tip, 9.5), 1.0);
      expect(
        coverageAt(tip, 10),
        closeTo(0.5, 1e-12),
        reason: 'the square of a pixel on the rim lies half inside',
      );
      expect(coverageAt(tip, 10.25), closeTo(0.25, 1e-12));
      expect(coverageAt(tip, 10.5), 0.0);
      expect(profileOf(tip).reach, 10.5, reason: 'past it the tip lays none');
    });

    test('a SOFT tip falls off linearly from the hard radius to the rim, '
        'as a pixel\'s square covers the ramp', () {
      final tip = round(hardness: 0);
      // The ramp runs from the centre to 10 — halfway out is half covered.
      expect(coverageAt(tip, 5), closeTo(0.5, 1e-12));
      expect(
        coverageAt(tip, 0),
        closeTo(0.975, 1e-12),
        reason: 'the centre pixel\'s square reaches half a pixel down the ramp',
      );
      expect(coverageAt(tip, 10), closeTo(0.0125, 1e-12));
    });

    test('a zero-width ramp is a step under the square, not a divide by '
        'zero', () {
      // hardness 1 and no edge: both ramps are zero wide.
      final atRim = coverageAt(round(), 10);
      expect(atRim.isFinite, isTrue);
      expect(atRim, closeTo(0.5, 1e-12));
    });
  });

  // ↩️Read off the CPU's turn of a pixel into the tip till 2026-12-17; the
  // engine turns it now (dab.wgsl `dab_source`), and these read what it
  // lays — a hard nib of 20 about pixel (64, 64)'s centre, under 없음.
  group('an ellipse, as the engine lays it', () {
    Set<(int, int)> laid({double angleDegrees = 0}) => aDabLaidAlone(
      BrushDab(
        center: CanvasPoint(x: 64.5, y: 64.5),
        color: 0xFF000000,
        size: 20,
        opacity: 1,
        flow: 1,
        hardness: 1,
        pressure: 1,
        sequence: 0,
        roundness: 0.5,
        angleDegrees: angleDegrees,
        antiAlias: BrushAntiAlias.none,
      ),
    ).keys.toSet();

    test('it reaches further along its major axis than its minor', () {
      final ellipse = laid();
      expect(ellipse, contains((73, 64)), reason: 'the major axis is 10');
      expect(
        ellipse,
        isNot(contains((64, 73))),
        reason: 'the minor axis is squashed by the roundness',
      );
    });

    test('a 90 degree ellipse swaps the axes', () {
      final ellipse = laid(angleDegrees: 90);
      expect(ellipse, contains((64, 73)));
      expect(ellipse, isNot(contains((73, 64))));
    });
  });

  // I-50 (유저 2026-09-30 「경도와 따로 — 단계마다 고정 폭」): the anti-alias
  // step gives a round tip an edge its width wide, INSIDE the rim — and
  // where the hardness ramp is lower, that one.
  group('the anti-alias edge', () {
    test('it falls inside the rim and leaves the radius where it was', () {
      final tip = round(edge: flat(2.0));
      expect(
        brushTipGeometry(tip).radius,
        10,
        reason: 'the rim is the thickness that holds',
      );
      expect(coverageAt(tip, 7.5), 1.0);
      expect(coverageAt(tip, 9), closeTo(0.5, 1e-12));
      expect(coverageAt(tip, 10.5), 0.0);
    });

    test('its inset pulls its rim in — in full from its reach up, by the '
        'radius below it', () {
      // Read along the radius: a circle up to `squareReadRadius` is read
      // by its area instead (a_small_dot_lays_its_ink_wherever_it_lies).
      final edge = flat(0.0, inset: 0.5, insetReach: 6.0);
      expect(coverageAt(round(edge: edge), 9.5), closeTo(0.5, 1e-12));
      expect(
        coverageAt(round(size: 6, edge: edge), 2.75),
        closeTo(0.5, 1e-12),
        reason: 'a radius of 3 is half the reach: half the inset',
      );
    });

    test('it widens with the radius as far as its reach, and no '
        'further', () {
      // Clip Studio's edge is wider on a bigger nib and stops widening
      // somewhere past 50 (Q4 · Q5's fits).
      const edge = (
        piling: 0.0,
        width: 1.0,
        widthPerRadius: 0.04,
        widthReach: 25.0,
        inset: 0.0,
        insetReach: 1.0,
      );
      double halfway(double radius) {
        // A hard nib's edge is a straight ramp, so its half-coverage point
        // is halfway down it: the rim less half the width. Where it crosses
        // half is found between the two entries either side of it, along
        // the straight line through them.
        final profile = profileOf(round(size: radius * 2, edge: edge));
        final table = profile.coverage;
        var entry = 0;
        while (table[entry + 1] > 0.5) {
          entry += 1;
        }
        final over = table[entry] - 0.5;
        final crossing = entry + over / (table[entry] - table[entry + 1]);
        return radius - crossing / profile.scale;
      }

      expect(halfway(5), closeTo((1.0 + 0.04 * 5) / 2, 1e-6));
      expect(halfway(25), closeTo((1.0 + 0.04 * 25) / 2, 1e-6));
      expect(
        halfway(100),
        closeTo(halfway(25), 1e-6),
        reason: 'past its reach the width holds',
      );
    });

    test('a hardness ramp lower than the step stands to the bit', () {
      final plain = profileOf(round(hardness: 0.5));
      final stepped = profileOf(round(hardness: 0.5, edge: flat(2.75)));
      expect(stepped.coverage, plain.coverage);
      expect(stepped.pile, plain.pile);
      expect(stepped.reach, plain.reach);
    });

    test('it moves continuously with hardness — no jump where the two '
        'ramps trade places', () {
      final edge = flat(2.75);
      const distances = [7.0, 8.0, 9.0, 9.5, 10.0];
      List<double> at(double h) => [
        for (final d in distances)
          coverageAt(round(hardness: h, edge: edge), d),
      ];
      var previous = at(0.5);
      for (var h = 0.501; h <= 1.0; h += 0.001) {
        final next = at(h);
        for (var i = 0; i < distances.length; i += 1) {
          expect(
            (next[i] - previous[i]).abs(),
            lessThan(0.01),
            reason: 'at hardness $h, ${distances[i]}px out',
          );
        }
        previous = next;
      }
    });

    test('a tip smaller than its edge is all edge, a cone to its rim', () {
      // Past `squareReadRadius`, read along the radius.
      final tip = round(size: 6, edge: flat(3.75));
      expect(coverageAt(tip, 0), closeTo(1 - 0.25 / 3, 1e-12));
      expect(coverageAt(tip, 1.5), closeTo(0.5, 1e-12));
      expect(coverageAt(tip, 3.5), 0.0);
    });
  });

  // What of the coverage piles where dabs overlap (유저 2026-10-25 「AA
  // 가장자리는 쌓이지 않는다」): the hardness alone — the rest is edge.
  group('the pile', () {
    test('a hard tip\'s whole reach piles, its edge included', () {
      final tip = round(edge: BrushAntiAlias.high.edge);
      for (var d = 0.0; d < 10.5; d += 0.25) {
        expect(pileAt(tip, d), 1.0, reason: 'at $d');
      }
      expect(
        coverageAt(tip, 9.5),
        lessThan(1.0),
        reason: 'premise: the edge covers less than it piles',
      );
    });

    test('a soft tip piles its hardness as the square\'s nearest point '
        'reads it', () {
      final tip = round(hardness: 0);
      expect(pileAt(tip, 5), closeTo(0.55, 1e-12));
      expect(pileAt(tip, 0.25), 1.0);
    });

    test('it is never under the coverage — so the edge\'s ceiling is never '
        'over one', () {
      for (final size in [1.0, 1.5, 3.0, 10.0, 50.0]) {
        for (final hardness in [0.0, 0.5, 1.0]) {
          for (final step in BrushAntiAlias.values) {
            final profile = profileOf(
              round(size: size, hardness: hardness, edge: step.edge),
            );
            for (var at = 0; at < profile.coverage.length; at += 1) {
              expect(
                profile.pile[at],
                greaterThanOrEqualTo(profile.coverage[at] - 1e-12),
                reason: 'size $size, hardness $hardness, $step, entry $at',
              );
            }
          }
        }
      }
    });

    test('a picture tip and a square hold no edge', () {
      final mask = BrushTipMask(
        id: 'ramp',
        size: 4,
        alpha: Uint8List.fromList([for (var i = 0; i < 16; i += 1) i * 16]),
      );
      final picture = brushTipGeometry(round(tipMask: mask, size: 8));
      final square = brushTipGeometry((
        size: 8,
        hardness: 0,
        falloff: BrushTipFalloff.ramp,
        roundness: 1,
        angleDegrees: 0,
        tipShape: BrushTipShape.square,
        tipMask: null,
        edge: BrushAntiAlias.high.edge,
        threshold: false,
      ));
      const law = (threshold: false, contrast: 1.0);
      expect(tipHoldsAnEdge(picture, law), isFalse);
      expect(tipHoldsAnEdge(square, law), isFalse);
    });

    test('an analytic round tip holds its edge under every step but 없음', () {
      final tip = brushTipGeometry(round(edge: BrushAntiAlias.low.edge));
      expect(tipHoldsAnEdge(tip, (threshold: false, contrast: 1.0)), isTrue);
      expect(tipHoldsAnEdge(tip, (threshold: true, contrast: 1.0)), isFalse);
    });
  });

  group('a picture tip, as the engine lays it', () {
    Map<(int, int), double> laid(BrushTipMask mask) => aDabLaidAlone(
      BrushDab(
        center: CanvasPoint(x: 64.5, y: 64.5),
        color: 0xFF000000,
        size: 20,
        opacity: 1,
        flow: 1,
        hardness: 1,
        pressure: 1,
        sequence: 0,
        tipMask: mask,
      ),
    );

    test('a solid picture covers its middle and stops at its own square',
        () {
      const size = 8;
      final laidOut = laid(
        BrushTipMask(
          id: 'solid',
          size: size,
          alpha: Uint8List(size * size)..fillRange(0, size * size, 255),
        ),
      );
      expect(laidOut[(64, 64)], greaterThan(0.9));
      expect(laidOut.keys.where((at) => (at.$1 - 64).abs() > 10), isEmpty);
    });

    test('an EMPTY picture lays nothing', () {
      expect(
        laid(BrushTipMask(id: 'empty', size: 8, alpha: Uint8List(64))),
        isEmpty,
      );
    });
  });

  test('a square tip is baked whole — its bounds are its edge', () {
    final baked = BrushTipStampCache().resolveDab(
      BrushDab(
        center: CanvasPoint(x: 10, y: 10),
        color: 0xFF000000,
        size: 20,
        opacity: 1,
        flow: 1,
        hardness: 0,
        pressure: 1,
        sequence: 0,
        tipShape: BrushTipShape.square,
      ),
    );
    expect(baked.tipMask!.alpha, everyElement(255));
  });
}
