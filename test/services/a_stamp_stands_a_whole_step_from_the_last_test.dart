// 🚨A STAMP LAID WHOLE STANDS A WHOLE STEP FROM THE LAST, ALONG THE WAY THE
// PEN WENT (유저 2026-12-30: 「간격이라는 시스템이 제대로 되있나」, card
// a-stamps-gap-follows-the-pens-pace): one way is one row of stamps, however
// fast the pen went it and however many readings told of it.
//
// ↩️Every move was cut into even steps ending at the pen: at a spacing of
// 36.4 px the stamps stood 18 to 35 px apart by the pen's pace, and a brush
// at 25% was half as dark again drawn slowly.
import 'dart:math' as math;
import 'dart:typed_data' show Uint8List;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_flow_by_spacing.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_dab_interpolator.dart';
import 'package:anicel/src/services/brush_tip_stamp_cache.dart';

import '../helpers/dabs_laid_along.dart';
import '../helpers/surface_rgba_in_place.dart';

/// A way with corners, some nearer to each other than a wide step.
final _corners = [
  CanvasPoint(x: 20, y: 40),
  CanvasPoint(x: 97, y: 61),
  CanvasPoint(x: 104, y: 52),
  CanvasPoint(x: 111, y: 63),
  CanvasPoint(x: 230, y: 35),
  CanvasPoint(x: 236, y: 36),
  CanvasPoint(x: 233, y: 48),
  CanvasPoint(x: 340, y: 70),
];

/// [way] told of at its corners, and every [pace] pixels between two.
List<CanvasPoint> _toldEvery(double pace, List<CanvasPoint> way) => [
  way.first,
  for (var i = 1; i < way.length; i += 1) ...[
    for (
      var at = pace;
      at < way[i - 1].distanceTo(way[i]) - 1e-6;
      at += pace
    )
      CanvasPoint.lerp(way[i - 1], way[i], at / way[i - 1].distanceTo(way[i])),
    way[i],
  ],
];

/// How far along [way] the point [at] lies, at or past [from].
double _along(List<CanvasPoint> way, CanvasPoint at, {required double from}) {
  var gone = 0.0;
  for (var i = 1; i < way.length; i += 1) {
    final length = way[i - 1].distanceTo(way[i]);
    final on = way[i - 1].distanceTo(at);
    if (on + at.distanceTo(way[i]) < length + 1e-6 && gone + on > from - 1e-6) {
      return gone + on;
    }
    gone += length;
  }
  fail('$at is not on the way past $from');
}

/// Where every stamp of [dabs] stands: a dab that sweeps lays one at each
/// step of its stretch.
List<CanvasPoint> _stampsOf(List<BrushDab> dabs) => [
  for (final dab in dabs)
    for (var stamp = (dab.sweep?.stamps ?? 1) - 1; stamp >= 0; stamp -= 1)
      CanvasPoint(
        x: dab.center.x + (dab.sweep?.backX ?? 0) * stamp / _stamps(dab),
        y: dab.center.y + (dab.sweep?.backY ?? 0) * stamp / _stamps(dab),
      ),
];

int _stamps(BrushDab dab) => dab.sweep?.stamps ?? 1;

BrushDab _dab(
  CanvasPoint at, {
  double size = 40,
  double flow = 1,
  double hardness = 1,
  bool keepsDarkest = false,
}) => BrushDab(
  center: at,
  color: 0xFF000000,
  size: size,
  opacity: 1,
  flow: flow,
  hardness: hardness,
  pressure: 1,
  sequence: 0,
  antiAlias: BrushAntiAlias.high,
  keepsDarkest: keepsDarkest,
);

void main() {
  void standsAWholeStep(
    BrushDabInterpolator interpolator,
    double spacing, {
    bool keepsDarkest = false,
  }) {
    const size = 40.0;
    final what = '$spacing, sweeps ${interpolator.sweeps}';
    final step = size * spacing;
    final length = [
      for (var i = 1; i < _corners.length; i += 1)
        _corners[i - 1].distanceTo(_corners[i]),
    ].reduce((a, b) => a + b);
    // 1e9: at the corners alone.
    for (final pace in [0.7, 3.0, 11.0, 26.0, 1e9]) {
      final stamps = _stampsOf(
        dabsLaidAlong(
          [
            for (final at in _toldEvery(pace, _corners))
              _dab(at, keepsDarkest: keepsDarkest),
          ],
          interpolator: interpolator,
          spacingRatio: spacing,
        ),
      );
      expect(stamps, hasLength((length / step).floor() + 1), reason: what);
      var gone = 0.0;
      for (final stamp in stamps.skip(1)) {
        final at = _along(_corners, stamp, from: gone + step);
        expect(at, closeTo(gone + step, 1e-4), reason: '$what at $pace');
        gone = at;
      }
    }
  }

  test('🚨one way is one row of stamps, a whole step apart along it, at any '
      'pace the pen goes it', () {
    for (final spacing in [0.11, 0.2, 1.0, 2.0]) {
      standsAWholeStep(const BrushDabInterpolator(), spacing);
      standsAWholeStep(const BrushDabInterpolator(sweeps: true), spacing);
    }
  });

  test('and so does a stamp of a brush that lays no share, however near it '
      'stands to the last', () {
    for (final spacing in [0.02, 0.05, 0.09]) {
      for (final sweeps in [false, true]) {
        standsAWholeStep(
          BrushDabInterpolator(evens: false, sweeps: sweeps),
          spacing,
        );
        standsAWholeStep(
          BrushDabInterpolator(sweeps: sweeps),
          spacing,
          keepsDarkest: true,
        );
      }
    }
  });

  test('a brush\'s own least gap holds the stamps of a small one apart, its '
      'second tip\'s too, and no other\'s', () {
    final held = BrushShape(
      leastGap: 1,
      dualMask: BrushTipMask(id: 'one', size: 1, alpha: Uint8List.fromList([255])),
    );
    for (final (shape, size, gap) in [
      (held, 5.0, 1.0),
      (held.secondTip!, 5.0, 1.0),
      // As much less as the tip is flat, each its own.
      (held.copyWith(roundness: 0.75), 5.0, 0.75),
      (held.copyWith(roundness: 0.75).secondTip!, 5.0, 1.0),
      (held.copyWith(dualRoundness: 0.75).secondTip!, 5.0, 0.75),
      (held.copyWith(roundness: 0.2, leastGap: 2), 5.0, 1.0),
      (held, 40.0, 4.0),
      (const BrushShape(), 5.0, 0.5),
    ]) {
      expect(
        BrushDabInterpolator.of(shape).spacingForBrushSize(size, 0.1),
        gap,
        reason: '$size, held to ${shape.leastStampGap}',
      );
    }
  });

  test('a move across many steps is as few dabs as sweep it, each standing '
      'for the whole stretch it sweeps', () {
    // A stride of 2 px, four steps of the spacing.
    const size = 40.0;
    const spacing = 0.0125;
    final dabs = dabsLaidAlong(
      [
        _dab(CanvasPoint(x: 0, y: 0), keepsDarkest: true),
        _dab(CanvasPoint(x: 100, y: 0), keepsDarkest: true),
      ],
      interpolator: const BrushDabInterpolator(sweeps: true),
      spacingRatio: spacing,
    );
    expect(dabs, hasLength(1 + 50));
    for (final dab in dabs.skip(1)) {
      expect(dab.sweep?.stamps, 4);
      expect(dab.pathStep, closeTo(4 * size * spacing, 1e-9));
    }
  });

  test('a dab that lays its share waits for the pen to be a whole step '
      'away', () {
    // A step of 2 px, told of every 0.7: 2.1 gone, two of half that.
    final dabs = dabsLaidAlong([
      for (var x = 0; x <= 60; x += 1) _dab(CanvasPoint(x: x * 0.7, y: 0)),
    ], spacingRatio: 0.05);
    expect(dabs, hasLength(1 + 40));
    for (final dab in dabs.skip(1)) {
      expect(dab.pathStep, closeTo(1.05, 1e-9));
    }
  });

  test('a brush as its shape says: a file\'s that lays no share stands a '
      'whole step at 5%, one that lays its share ends at the pen', () {
    List<BrushDab> laid(BrushShape shape) => dabsLaidAlong(
      [_dab(_corners[0]), _dab(CanvasPoint(x: 23.3, y: 40))],
      interpolator: BrushDabInterpolator.of(shape),
      spacingRatio: 0.05,
    );
    final whole = laid(const BrushShape(flowBySpacing: BrushFlowBySpacing.whole));
    expect(_stampsOf(whole).last.x, closeTo(22, 1e-9));
    expect(whole.last.pathStep, isNull);
    final share = laid(const BrushShape());
    expect(share.last.center.x, 23.3);
  });

  test('at a tenth of the size, where a share is the whole, a line ends at '
      'the pen: a brush of a pixel at the finest step', () {
    final dabs = dabsLaidAlong(
      [
        _dab(CanvasPoint(x: 0, y: 0), size: 1),
        _dab(CanvasPoint(x: 3.14, y: 0), size: 1),
      ],
      interpolator: const BrushDabInterpolator(sweeps: true),
      spacingRatio: BrushShape.generalSpacing,
    );
    expect(dabs.last.center.x, 3.14);
  });

  test('a small circle inside a step goes toward the next stamp', () {
    // Three times round a circle 6 px across, 56 px of way, a step of 20:
    // the pen is never 20 px from where it touched.
    final round = [
      for (var i = 0; i <= 180; i += 1)
        CanvasPoint(
          x: 50 + 3 * math.cos(i / 60 * 2 * math.pi),
          y: 50 + 3 * math.sin(i / 60 * 2 * math.pi),
        ),
    ];
    final dabs = dabsLaidAlong([
      for (final at in round) _dab(at, size: 20),
    ], spacingRatio: 1);
    expect(dabs, hasLength(1 + 2));
  });

  test('how far to the next is asked once a dab, whatever the pen tells '
      'between two', () {
    for (final pace in [0.5, 5.0, 1e9]) {
      var asked = 0;
      final dice = math.Random(3);
      final walk = BrushDabWalk(
        const BrushDabInterpolator(),
        spacingOf: (_) {
          asked += 1;
          return 0.2 + dice.nextDouble();
        },
      );
      final dabs = [
        for (final at in _toldEvery(pace, [
          CanvasPoint(x: 0, y: 0),
          CanvasPoint(x: 400, y: 0),
        ]))
          ...walk.to(_dab(at), firstSequence: 0),
      ];
      expect(asked, dabs.length);
      final thrown = math.Random(3);
      for (var i = 1; i < dabs.length; i += 1) {
        expect(
          dabs[i].center.x - dabs[i - 1].center.x,
          closeTo(40 * (0.2 + thrown.nextDouble()), 1e-6),
          reason: 'dab $i, told every $pace',
        );
      }
    }
  });

  test('a place that is none is refused, not walked to for ever', () {
    for (final x in [double.nan, double.infinity]) {
      expect(
        () => dabsLaidAlong([
          _dab(CanvasPoint(x: 0, y: 0)),
          _dab(CanvasPoint(x: x, y: 0)),
        ], spacingRatio: 1),
        throwsArgumentError,
      );
    }
  });

  test('a line opened again owes nothing to the one before', () {
    final walk = BrushDabWalk(
      const BrushDabInterpolator(),
      spacingOf: (_) => 1,
    );
    BrushDab at(double x) => _dab(CanvasPoint(x: x, y: 0));
    expect(walk.to(at(0), firstSequence: 0), hasLength(1));
    expect(walk.to(at(39), firstSequence: 1), isEmpty);
    walk.restart();
    final opened = walk.to(at(100), firstSequence: 1);
    expect(opened.single.center.x, 100);
    expect(walk.to(at(139), firstSequence: 2), isEmpty);
    expect(walk.to(at(141), firstSequence: 2).single.center.x, 140);
  });

  test('🚨a line is as dark at any pace, and on either side of where its '
      'stamps begin to lay whole', () {
    /// The mean alpha along the middle of a line told of every [pace].
    double dark(double spacing, double pace) {
      final surface = materializeBrushDabSequenceOnBitmapSurface(
        surface: BitmapSurface(
          canvasSize: const CanvasSize(width: 420, height: 80),
          tileSize: 128,
        ),
        sequence: BrushDabSequence(
          BrushTipStampCache().resolveDabs(
            dabsLaidAlong(
              [
                for (final at in _toldEvery(pace, [
                  CanvasPoint(x: 30, y: 40),
                  CanvasPoint(x: 390, y: 40),
                ]))
                  _dab(at, flow: 0.1),
              ],
              interpolator: const BrushDabInterpolator(sweeps: true),
              spacingRatio: spacing,
            ),
          ),
        ),
      ).surface;
      var sum = 0;
      for (var x = 100; x < 320; x += 1) {
        sum += (surfaceRgbaInPlace(surface, x, 40) ?? 0) & 0xFF;
      }
      return sum / 220;
    }

    for (final spacing in [0.09, 0.0999, 0.1, 0.11, 0.25]) {
      final slow = dark(spacing, 0.9);
      for (final pace in [3.1, 6.7, 45.0]) {
        expect(dark(spacing, pace), closeTo(slow, 2), reason: '$spacing $pace');
      }
    }
    // Ten stamps deep at 10%: a tenth less of them is a few levels.
    expect(dark(0.0999, 3.1), closeTo(dark(0.1, 3.1), 2));
    expect(dark(0.09, 3.1), closeTo(dark(0.1, 3.1), 3));
    expect(dark(0.11, 3.1), inInclusiveRange(dark(0.1, 3.1) - 12, dark(0.1, 3.1)));
  });
}
