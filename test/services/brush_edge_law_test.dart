// WHAT A DAB'S COVERAGE GOES THROUGH AFTER ITS TIP IS SAMPLED.
//
// Two laws share the four steps (I-50, 유저 2026-09-30 「경도와 따로 — 단계마다
// 고정 폭」): an analytic round tip already carries its edge — in its
// profile (`RoundTipProfile`) — and takes its coverage as it is; a square
// keeps the contrast ladder, which tightens the edge WITHOUT moving the
// half-coverage radius (유저 2026-09-08 「굵기 안바꾸고 가장자리만
// 조이는거였어」). 없음 cuts at half coverage whatever the tip.
//
// ↩️A raster tip kept the ladder too, until its greys turned out to be what
// the ladder wiped (board imported-water-blend-lays-almost-nothing,
// 2026-10-30): it takes its coverage as it is, as a round tip does.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/brush_dab_tip_geometry.dart';
import 'package:anicel/src/services/brush_tip_stamp_cache.dart';

import '../helpers/a_dab_laid_alone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BrushDab dab(
    BrushAntiAlias step, {
    BrushTipShape tipShape = BrushTipShape.round,
    BrushTipMask? tipMask,
  }) => BrushDab(
    center: CanvasPoint(x: 10, y: 10),
    color: 0xFF000000,
    size: 9,
    opacity: 1,
    flow: 1,
    hardness: 1,
    pressure: 1,
    sequence: 0,
    tipShape: tipShape,
    antiAlias: step,
    tipMask: tipMask,
  );

  final rasterTip = BrushTipMask(
    id: 'raster',
    size: 4,
    alpha: Uint8List.fromList(List.filled(16, 200)),
  );

  /// What a square dab at [step] lays in its middle over a picture of
  /// [byte] throughout: its coverage up its step's rung, as the engine
  /// lays it.
  double ladder(BrushAntiAlias step, int byte) =>
      aDabLaidAlone(
        dab(
          step,
          tipShape: BrushTipShape.square,
          tipMask: BrushTipMask(
            id: 'flat-$byte',
            size: 4,
            alpha: Uint8List.fromList(List.filled(16, byte)),
          ),
        ),
      )[(9, 9)] ??
      0.0;

  group('which law a dab takes', () {
    test('an analytic round tip takes its coverage as it is at every step '
        'but 없음 — its edge is in its ramp', () {
      for (final step in [
        BrushAntiAlias.low,
        BrushAntiAlias.medium,
        BrushAntiAlias.high,
      ]) {
        final law = brushDabEdgeLaw(dab(step));
        expect(law.threshold, isFalse, reason: '$step');
        expect(law.contrast, 1.0, reason: '$step');
      }
    });

    test('a RESOLVED round dab is not baked — its edge stays in its profile, '
        'and it takes its coverage as it is', () {
      final resolved = BrushTipStampCache().resolveDab(dab(BrushAntiAlias.low));
      expect(resolved.tipMask, isNull, reason: 'premise');
      final law = brushDabEdgeLaw(resolved);
      expect(law.threshold, isFalse);
      expect(law.contrast, 1.0);
    });

    test('a round tip has a profile per STEP — the step is part of the tip',
        () {
      final low = brushDabTipGeometry(dab(BrushAntiAlias.low)).profile!;
      final high = brushDabTipGeometry(dab(BrushAntiAlias.high)).profile!;
      expect(low, isNot(same(high)));
      expect(low.coverage, isNot(high.coverage));
    });

    test('🚨a raster tip takes its coverage as it is at EVERY step, 없음 too '
        '— resolved or not (유저 H39 · I-174 · I-86)', () {
      for (final step in BrushAntiAlias.values) {
        final raw = dab(step, tipMask: rasterTip);
        final resolved = BrushTipStampCache().resolveDab(raw);
        expect(resolved.tipMask, same(rasterTip), reason: 'premise');
        for (final (what, law) in [
          ('$step', brushDabEdgeLaw(raw)),
          ('$step resolved', brushDabEdgeLaw(resolved)),
        ]) {
          expect(law.threshold, isFalse, reason: what);
          expect(law.contrast, 1.0, reason: what);
        }
      }
    });

    test('🚨a pale tip is not wiped — its greys are its picture, not an edge',
        () {
      // Clip Studio's 수채 섞기 at 1단계: the ladder took every grey under
      // 0.375 to nothing, and its tip peaks at 0.63 and averages 0.05.
      const grey = 64;
      final pale = BrushTipMask(
        id: 'pale',
        size: 4,
        alpha: Uint8List.fromList(List.filled(16, grey)),
      );
      for (final step in BrushAntiAlias.values) {
        final laid = aDabLaidAlone(
          dab(step, tipMask: pale),
        ).values.reduce(math.max);
        expect(laid, closeTo(grey / 255, 1 / 255), reason: '$step');
      }
    });

    test('a square keeps the ladder — the step never widened its edge', () {
      final raw = dab(BrushAntiAlias.low, tipShape: BrushTipShape.square);
      final resolved = BrushTipStampCache().resolveDab(raw);
      expect(resolved.tipMask, isNotNull, reason: 'premise');
      expect(brushDabEdgeLaw(raw).contrast, 4.0);
      expect(brushDabEdgeLaw(resolved).contrast, 4.0);
    });

    test('없음 cuts an analytic tip — round or square, resolved or not', () {
      final square = dab(BrushAntiAlias.none, tipShape: BrushTipShape.square);
      final resolvedSquare = BrushTipStampCache().resolveDab(square);
      expect(resolvedSquare.tipMask, isNotNull, reason: 'premise: baked');
      for (final d in [
        dab(BrushAntiAlias.none),
        BrushTipStampCache().resolveDab(dab(BrushAntiAlias.none)),
        square,
        resolvedSquare,
      ]) {
        expect(brushDabEdgeLaw(d).threshold, isTrue);
      }
    });
  });

  // The ladder's arithmetic is the kernel's (dab.wgsl `dab_edge`), pinned
  // in the crate (`a_round_tip_reads_its_profile_along_the_radius`); what
  // stands here is each step's rung, as the engine lays it. ↩️Till
  // 2026-12-17 it was pinned on a Dart copy of that arithmetic
  // (`brushEdgeApplied`), which nothing in the app ran.
  group('the ladder', () {
    test('3단계 is the ramp a square always had', () {
      for (final byte in [33, 128, 222, 255]) {
        expect(
          ladder(BrushAntiAlias.high, byte),
          closeTo(byte / 255, 1 / 255),
          reason: 'at $byte',
        );
      }
    });

    test('🚨THE HALF-COVERAGE CROSSING DOES NOT MOVE', () {
      // ⛔The alpha-threshold shape the user ruled out fails exactly here —
      // raising its cut pushes the crossing inward.
      for (final step in BrushAntiAlias.values) {
        expect(ladder(step, 130), greaterThan(0.5), reason: '$step inside');
        expect(ladder(step, 125), lessThan(0.5), reason: '$step outside');
      }
    });

    test('it tightens, step by step', () {
      // 153 is 0.6.
      expect(ladder(BrushAntiAlias.high, 153), closeTo(0.6, 1 / 255));
      expect(ladder(BrushAntiAlias.medium, 153), closeTo(0.7, 1 / 255));
      expect(ladder(BrushAntiAlias.low, 153), closeTo(0.9, 1 / 255));
      expect(ladder(BrushAntiAlias.none, 153), 1.0);
    });

    test('없음 is a hard cut at half', () {
      expect(ladder(BrushAntiAlias.none, 127), 0.0);
      expect(ladder(BrushAntiAlias.none, 128), 1.0);
    });
  });
}
