// A SPACING IS LAID AS IT IS SET (F-725, 유저 2026-12-19: 「지금 5%고정이라
// 너무 점끼리 끊김」 · 「1%도 업계표준 1%가 아닐 가능성이 있다는점」 ·
// 「프로툴들대로만 하면되」): its share of the brush's size, at every size. A
// tenth of a pixel bounds it (`finestDabStep`) — no one could see a tip laid
// closer.
//
// ↩️A floor of a tenth of the size, a quarter of a pixel to one, laid a 4 px
// brush set to 5% at 10%, a 1 px one at 25%, and no brush under 100 px at 1%.
//
// 🚨AND IN NO MORE DABS FOR IT: a dab sweeps the stretch it stands for
// (`BrushDab.sweep`), its tip laid along it at every step — what these hold
// against the spacing laid to the letter, a dab a step.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_order.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_dab_interpolator.dart';
import 'package:anicel/src/services/brush_dab_kernel.dart';
import 'package:anicel/src/services/brush_dab_share.dart';
import 'package:anicel/src/services/brush_dab_tip_geometry.dart';
import 'package:anicel/src/services/brush_tip_mask_defaults.dart';
import 'package:anicel/src/services/brush_tip_stamp_cache.dart';

import '../helpers/surface_rgba_in_place.dart';

typedef _Tip = ({
  double hardness,
  double flow,
  BrushTipMask? mask,
  BrushAntiAlias antiAlias,
});

final _tips = <String, _Tip>{
  'hard': (
    hardness: 1,
    flow: 1,
    mask: null,
    antiAlias: BrushAntiAlias.high,
  ),
  'soft': (
    hardness: 0,
    flow: 0.3,
    mask: null,
    antiAlias: BrushAntiAlias.high,
  ),
  'stepped': (hardness: 1, flow: 1, mask: null, antiAlias: BrushAntiAlias.none),
  'chalk': (
    hardness: 1,
    flow: 0.3,
    mask: chalkBrushTipMask,
    antiAlias: BrushAntiAlias.high,
  ),
};

/// A pen's line across a brush [size] wide: a reading every few pixels of a
/// shallow wave, its pressure up from next to nothing to whole where it
/// [swells].
List<(CanvasPoint, double)> _penLine(double size, {required bool swells}) {
  final rise = math.max(12.0, size * 2);
  return [
    for (var at = 0.0; at <= math.max(60.0, size * 2.6); at += 7.3)
      (
        CanvasPoint(x: 70.2 + at, y: 90.3 + 9 * math.sin(at / 30)),
        swells ? math.max(0.05, math.min(1.0, at / rise)) : 1.0,
      ),
  ];
}

/// [line] as a brush [size] across draws it, its tip laid every [spacing] of
/// its size: a dab a step, or a dab a stretch it [sweeps].
List<BrushDab> _dabsOf(
  List<(CanvasPoint, double)> line,
  double size,
  _Tip tip, {
  required bool sweeps,
  double spacing = BrushShape.minSpacing,
}) {
  final dabs = <BrushDab>[];
  BrushDab? previous;
  for (final (at, pressure) in line) {
    final laid = BrushDabInterpolator(sweeps: sweeps).interpolate(
      previous: previous,
      nextRaw: BrushDab(
        center: at,
        color: 0xFF000000,
        size: size,
        opacity: 1,
        flow: tip.flow,
        hardness: tip.hardness,
        pressure: pressure,
        sequence: dabs.length,
        tipMask: tip.mask,
        antiAlias: tip.antiAlias,
      ),
      firstSequence: dabs.length,
      spacingRatio: spacing,
    );
    final read = sweptFromSizeToSize([
      for (final dab in laid) dab.copyWith(size: size * dab.pressure),
    ], previous: previous);
    previous = read.lastOrNull ?? previous;
    dabs.addAll(read);
  }
  return BrushTipStampCache().resolveDabs(dabs);
}

const _canvas = CanvasSize(width: 400, height: 190);

/// What [dabs] leave on an empty cel, an alpha a pixel.
Uint8List _pictureOf(List<BrushDab> dabs) {
  final surface = materializeBrushDabSequenceOnBitmapSurface(
    surface: BitmapSurface(canvasSize: _canvas, tileSize: 128),
    sequence: BrushDabSequence(dabs),
  ).surface;
  return Uint8List.fromList([
    for (var y = 0; y < _canvas.height; y += 1)
      for (var x = 0; x < _canvas.width; x += 1)
        (surfaceRgbaInPlace(surface, x, y) ?? 0) & 0xFF,
  ]);
}

int _inkOf(Uint8List picture) =>
    picture.fold(0, (ink, alpha) => ink + alpha);

/// How many pixels of two pictures part by more than [levels].
int _partedBy(int levels, Uint8List one, Uint8List other) => [
  for (var at = 0; at < one.length; at += 1)
    if ((one[at] - other[at]).abs() > levels) at,
].length;

void main() {
  const interpolator = BrushDabInterpolator();

  test('the step is the spacing\'s share of the size, at every size', () {
    for (final size in [1.0, 2.0, 4.0, 8.0, 24.0, 100.0, 500.0]) {
      for (final spacing in [0.001, 0.01, 0.05, 0.16, 1.2]) {
        final asSet = size * spacing;
        expect(
          interpolator.spacingForBrushSize(size, spacing),
          closeTo(asSet < 0.1 ? 0.1 : asSet, 1e-12),
          reason: 'size $size at $spacing',
        );
      }
    }
  });

  test('a dab sweeps as many steps as lie since the one before it — in as '
      'many dabs at the finest step as at a wide one', () {
    for (final size in [1.0, 4.0, 24.0, 100.0]) {
      final line = _penLine(size, swells: false);
      final tip = _tips['hard']!;
      final finest = _dabsOf(line, size, tip, sweeps: true);
      final wide = _dabsOf(line, size, tip, sweeps: true, spacing: 0.05);
      final toTheLetter = _dabsOf(line, size, tip, sweeps: false);
      expect(finest.length, wide.length, reason: 'size $size');
      var stamps = 0;
      for (final (index, dab) in finest.indexed) {
        stamps += dab.sweep?.stamps ?? 1;
        if (index == 0) {
          expect(dab.sweep, isNull, reason: 'it opens the line');
          continue;
        }
        final sweep = dab.sweep!;
        final before = finest[index - 1].center;
        expect(dab.center.x + sweep.backX, closeTo(before.x, 1e-9));
        expect(dab.center.y + sweep.backY, closeTo(before.y, 1e-9));
        expect(sweep.length, closeTo(dab.pathStep!, 1e-9));
        expect(sweep.length, lessThanOrEqualTo(dabStrideFor(size) + 1e-9));
      }
      expect(stamps, closeTo(toTheLetter.length, finest.length));
      expect(finest.length, lessThan(toTheLetter.length));
    }
  });

  test('🚨the engine lays a dab of one size in five stamps at the most — '
      'half of what its edge rises over apart, or a hundredth of its size', () {
    /// The most stamps a dab of a brush of each size is laid in.
    List<int> most(String tip) => [
      for (final size in [4.0, 24.0, 50.0, 100.0, 300.0, 1000.0])
        _dabsOf(_penLine(size, swells: false), size, _tips[tip]!, sweeps: true)
            .map((dab) => stampsLaidFor(dab, brushDabTipGeometry(dab)))
            .reduce(math.max),
    ];
    expect(
      {for (final tip in _tips.keys) tip: most(tip)},
      {
        'hard': [1, 1, 2, 3, 3, 1],
        'soft': [1, 1, 1, 1, 1, 1],
        'stepped': [1, 3, 5, 4, 3, 1],
        'chalk': [1, 2, 3, 4, 3, 1],
      },
    );
  });

  test('a spacing wider than a stretch is laid in dabs of one stamp', () {
    final dabs = _dabsOf(
      _penLine(24, swells: false),
      24,
      _tips['hard']!,
      sweeps: true,
      spacing: 0.3,
    );
    expect(dabs.map((dab) => dab.sweep), everyElement(isNull));
  });

  for (final swells in [false, true]) {
    for (final MapEntry(key: name, value: tip) in _tips.entries) {
      test('🚨a $name line ${swells ? 'swelling ' : ''}swept is the one its '
          'spacing lays to the letter', () {
        for (final size in [1.0, 3.0, 8.0, 20.0, 60.0]) {
          final line = _penLine(size, swells: swells);
          final swept = _pictureOf(_dabsOf(line, size, tip, sweeps: true));
          final toTheLetter = _pictureOf(
            _dabsOf(line, size, tip, sweeps: false),
          );
          final ink = _inkOf(toTheLetter);
          expect(ink, greaterThan(1000), reason: 'premise: it draws');
          expect(
            _inkOf(swept) / ink,
            closeTo(1, 0.02),
            reason: 'the ink at $size',
          );
          expect(
            _partedBy(24, swept, toTheLetter),
            lessThan(4 + line.length),
            reason: 'the picture at $size',
          );
        }
      });
    }
  }

  test('🚨the finest step loses a small brush none of its ink — a quarter of '
      'a pixel lost half of it', () {
    final tip = _tips['chalk']!;
    int inkAt(double size, double step) => _inkOf(
      _pictureOf(
        _dabsOf(
          _penLine(size, swells: false),
          size,
          tip,
          sweeps: false,
          spacing: step / size,
        ),
      ),
    );
    for (final size in [1.0, 2.0, 4.0]) {
      expect(
        inkAt(size, finestDabStep) / inkAt(size, 0.1 * size),
        closeTo(1, 0.03),
        reason: 'size $size, against its own tenth',
      );
    }
    expect(
      inkAt(1, 0.25) / inkAt(1, finestDabStep),
      lessThan(0.6),
      reason: 'premise: the step it was laid at',
    );
  });

  test('a brush that deals each dab its own sweeps none of them', () {
    const random = (BrushPressureTarget.size, BrushInputSource.random);
    final dealt = <String, BrushShape>{
      'a turn': const BrushShape(angleJitter: 0.1),
      'a place': const BrushShape(scatterRadiusRatio: 0.1),
      'a spray': const BrushShape(scatterCount: 2),
      'a size': const BrushShape(curves: {random: BrushPressureCurve.linear}),
      'a tip': BrushShape(tips: [chalkBrushTipMask, splatterBrushTipMask]),
    };
    for (final MapEntry(key: what, value: shape) in dealt.entries) {
      expect(shape.dealsEachDab, isTrue, reason: 'it is dealt $what');
      expect(BrushDabInterpolator.of(shape).sweeps, isFalse, reason: what);
    }
    const pressed = (BrushPressureTarget.size, BrushInputSource.pressure);
    final followed = <String, BrushShape>{
      'nothing': const BrushShape(),
      'the pen\'s weight': const BrushShape(
        curves: {pressed: BrushPressureCurve.linear},
      ),
      'one tip': BrushShape(tips: [chalkBrushTipMask]),
      'a tip the pen\'s lean picks': BrushShape(
        tips: [chalkBrushTipMask, splatterBrushTipMask],
        tipOrder: BrushTipOrder.lean,
      ),
    };
    for (final MapEntry(key: what, value: shape) in followed.entries) {
      expect(shape.dealsEachDab, isFalse, reason: what);
      expect(BrushDabInterpolator.of(shape).sweeps, isTrue, reason: what);
    }
  });
}
