import 'dart:math' as math;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:anicel/src/services/effect_operation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// (A pattern, its lanes, how opaque some pixels of it are, of 255.)
typedef _Drawn = (EffectKind, Map<String, double>, Map<(int, int), Object>);

const _bySliders = {'patternSizeFrom': 2.0, 'patternWidth': 40.0};
const _middle = {'circleCenter.x': 128.5, 'circleCenter.y': 128.5};
const _whiteLines = {
  'patternColor': 4294967295.0, // 0xFFFFFFFF
  'patternBlend': 0.0,
  'lineThickness': 50.0,
  'lineRandomness': 0.0,
};
const _whiteAndHard = {
  'insideColor': 4294967295.0, // 0xFFFFFFFF
  'outsideColor': 4294967295.0,
  'beamSoftness': 0.0,
};

/// How much of a pixel each covers, counted by hand off where its edges lie
/// (card effects-made-our-own-way, 2026-12-26): a pixel from x to x + 1 and
/// y to y + 1. The lanes not named are as they are added.
///
/// ↩️What After Effects 2027 made of them was held here till that day: a
/// square and a line stood by a pixel's corner, a circle's edge was a pixel
/// and a half wide.
final _drawn = <_Drawn>[
  // From 100 on across and 90.5 down, 40 by 24: a row of half a pixel
  // between two of them is half of either.
  (
    EffectKind.checkerboard,
    {
      ..._bySliders,
      'patternAnchor.x': 100,
      'patternAnchor.y': 90.5,
      'patternHeight': 24,
    },
    {
      (100, 91): 255,
      (139, 113): 255,
      (99, 91): 0,
      (140, 91): 0,
      (140, 115): 255,
      (99, 89): 255,
      (100, 90): 127.5,
      (99, 90): 127.5,
      (120, 114): 127.5,
      (20, 100): 255,
      (60, 100): 0,
      (255, 100): 0,
    },
  ),
  // 5 wide through 100.25 and 60: from 97.75 to 102.75 and 57.5 to 62.5, and
  // so 40 and 30 on. Where a quarter clear crosses a half, an eighth is.
  (
    EffectKind.grid,
    {
      ..._bySliders,
      'patternAnchor.x': 100.25,
      'patternAnchor.y': 60,
      'patternHeight': 30,
      'gridBorder': 5,
    },
    {
      (98, 70): 255,
      (101, 70): 255,
      (97, 70): 63.75,
      (102, 70): 191.25,
      (96, 70): 0,
      (103, 70): 0,
      (120, 57): 127.5,
      (120, 58): 255,
      (120, 62): 127.5,
      (120, 63): 0,
      (102, 57): 223.1,
      (97, 57): 159.4,
      (57, 40): 63.75,
      (142, 100): 191.25,
      (10, 27): 127.5,
      (10, 90): 255,
    },
  ),
  (
    EffectKind.grid,
    {
      ..._bySliders,
      'patternAnchor.x': 100.25,
      'patternAnchor.y': 60,
      'patternHeight': 30,
      'gridBorder': 5,
      'gridInverted': 1,
    },
    {(98, 70): 0, (97, 70): 191.25, (102, 57): 31.9, (120, 70): 255},
  ),
  // About the middle of the pixel (128, 128), which lies 75 to the right and
  // 45 across and 60 down of another's on its edge: half of either; 76 off
  // is out of it, 74 in.
  (
    EffectKind.circle,
    {..._middle, 'circleRadius': 75},
    {
      (128, 128): 255,
      (202, 128): 255,
      (203, 128): 127.5,
      (204, 128): 0,
      (173, 188): 127.5,
      (83, 68): 127.5,
      (128, 53): 127.5,
      (10, 21): 0,
    },
  ),
  (
    EffectKind.circle,
    {
      ..._middle,
      'circleRadius': 75,
      'circleEdge': 1,
      'circleEdgeRadius': 40.25,
    },
    {
      (128, 128): 0,
      (167, 128): 0,
      (168, 128): 63.75,
      (169, 128): 255,
      (203, 128): 127.5,
      (204, 128): 0,
    },
  ),
  // 20 wide with its radius in the middle: 65 to 85 off.
  (
    EffectKind.circle,
    {
      ..._middle,
      'circleRadius': 75,
      'circleEdge': 2,
      'circleThickness': 20,
      'circleInverted': 1,
    },
    {
      (128, 128): 255,
      (193, 128): 127.5,
      (194, 128): 0,
      (212, 128): 0,
      (213, 128): 127.5,
      (214, 128): 255,
    },
  ),
  // All but an ellipse 80 across and 60 down from the middle of a pixel:
  // (48, 48) off it lies on it, three fifths of the one and four of the
  // other.
  (
    EffectKind.vignette,
    {
      'patternColor': 4294967295.0, // 0xFFFFFFFF
      'patternOpacity': 100,
      'patternBlend': 0,
      'vignetteCenter.x': 128.5,
      'vignetteCenter.y': 128.5,
      'vignetteWidth': 62.5,
      'vignetteHeight': 46.875,
      'vignetteFeather': 0,
    },
    {
      (128, 128): 0,
      (207, 128): 0,
      (208, 128): 127.5,
      (209, 128): 255,
      (48, 128): 127.5,
      (128, 187): 0,
      (128, 188): 127.5,
      (128, 189): 255,
      (128, 68): 127.5,
      (175, 175): 0,
      (176, 176): 127.5,
      (177, 177): 255,
      (80, 80): 127.5,
      (0, 0): 255,
    },
  ),
  // Four of them a quarter round each, half as wide as that: from an eighth
  // of a turn less a sixteenth to one more, past a circle 32 off.
  (
    EffectKind.focusLines,
    {
      ..._whiteLines,
      'linesCenter.x': 128.5,
      'linesCenter.y': 128.5,
      'linesWidth': 25,
      'linesHeight': 25,
      'linesCount': 4,
      'lineTaper': 0,
    },
    {
      (128, 128): 0,
      (150, 150): 0,
      (151, 151): 255,
      // A sixth of a pixel short of it: a third of one is past it.
      (106, 151): 83.6,
      (105, 151): 255,
      (228, 180): 255,
      (228, 160): 0,
      (188, 128): 0,
      (180, 228): 255,
      (160, 228): 0,
      (30, 80): 255,
      (30, 100): 0,
      (128, 5): 0,
    },
  ),
  // An ellipse twice as wide as it is high, and lines that come to their
  // width as far off again: half of it half way there.
  (
    EffectKind.focusLines,
    {
      ..._whiteLines,
      'linesCenter.x': 0,
      'linesCenter.y': 0,
      'linesWidth': 50,
      'linesHeight': 25,
      'linesCount': 4,
      'lineTaper': 100,
    },
    // On the way down and right, where 1 is 28.62 of either.
    {
      (27, 27): 0,
      // As much short: a third of one, by what it grows to in half of that.
      (28, 28): closeTo(10.8, 1),
      (29, 29): greaterThan(20),
      (43, 43): 255,
      (43, 50): 255,
      // A sixth of a right angle off its middle: past an eighth.
      (60, 33): 0,
      (120, 66): 255,
      (120, 40): 0,
    },
  ),
  // One in each 20 down, half as thick, the next on from where it ends.
  (
    EffectKind.speedLines,
    {
      ..._whiteLines,
      'linesOffset.x': 0,
      'linesOffset.y': 0,
      'linesLength': 100,
      'linesSpacing': 20,
      'lineTaper': 0,
    },
    {
      (50, 4): 0,
      (50, 5): 255,
      (50, 14): 255,
      (50, 15): 0,
      (99, 10): 255,
      (100, 10): 255,
      (3, 34): 255,
      (3, 35): 0,
    },
  ),
  // Downward, and pointed: (24.5, ·) lies 49 hundredths of the way from its
  // point to its middle, and so it is 2.45 to either side there.
  (
    EffectKind.speedLines,
    {
      ..._whiteLines,
      'linesOffset.x': 0,
      'linesOffset.y': 200,
      'linesAngle': 90,
      'linesLength': 100,
      'linesSpacing': 20,
      'lineTaper': 100,
    },
    {
      (7, 24): 114.75,
      (8, 24): 255,
      (12, 24): 114.75,
      (13, 24): 0,
      (5, 49): 242.25,
      // Half a pixel from its point it is a twentieth of one to either side.
      (10, 0): closeTo(12.75, 1),
    },
  ),
  // 5 thick along the middle of a row, round at either end: (18.5, 99.5)
  // lies 2.0616 from where it begins.
  (
    EffectKind.beam,
    {
      ..._whiteAndHard,
      'beamStart.x': 20.5,
      'beamStart.y': 100,
      'beamEnd.x': 220.5,
      'beamEnd.y': 100,
      'beamLength': 1,
      'beamStartThickness': 5,
      'beamEndThickness': 5,
    },
    {
      (100, 96): 0,
      (100, 97): 127.5,
      (100, 98): 255,
      (100, 101): 255,
      (100, 102): 127.5,
      (100, 103): 0,
      (18, 99): 239.3,
      (17, 99): 0,
      (222, 99): 239.3,
    },
  ),
  // From 20 thick to nothing, 200 on: half way 5 either side of its middle,
  // less by how it leans, the root of 1 - 0.05².
  (
    EffectKind.beam,
    {
      ..._whiteAndHard,
      'beamStart.x': 28.5,
      'beamStart.y': 60.5,
      'beamEnd.x': 228.5,
      'beamEnd.y': 60.5,
      'beamLength': 1,
      'beamStartThickness': 20,
      'beamEndThickness': 0,
    },
    {
      (128, 54): 0,
      (128, 55): 129.1,
      (128, 56): 255,
      (128, 64): 255,
      (128, 65): 129.1,
      (128, 66): 0,
    },
  ),
  // From three tenths of the way to seven. As it lies that is 60 on, 31
  // thick, to 140, 19 thick; and where it goes four times as far from the
  // eye, 0.63158 of it on the picture to 0.90323.
  for (final (inDepth, left, right) in [
    (0.0, {(73, 60): 255.0, (72, 60): 0.0}, {(177, 60): 255.0, (178, 60): 0.0}),
    (1.0, {(144, 60): 181.2, (143, 60): 0.0}, {(214, 60): 255.0, (215, 60): 152.2}),
  ])
    (
      EffectKind.beam,
      {
        ..._whiteAndHard,
        'beamStart.x': 28.5,
        'beamStart.y': 60.5,
        'beamEnd.x': 228.5,
        'beamEnd.y': 60.5,
        'beamLength': 0.4,
        'beamStartThickness': 40,
        'beamEndThickness': 10,
        'beamInDepth': inDepth,
      },
      {...left, ...right},
    ),
  // 50 across and 30 down from the middle of a pixel: (30, 24) off it lies
  // on it, three fifths of the one and four of the other.
  (
    EffectKind.ellipse,
    {
      ..._whiteAndHard,
      'ellipseCenter.x': 128.5,
      'ellipseCenter.y': 128.5,
      'ellipseWidth': 100,
      'ellipseHeight': 60,
      'ellipseThickness': 4,
    },
    {
      (128, 128): 0,
      (175, 128): 0,
      (176, 128): 127.5,
      (177, 128): 255,
      (180, 128): 127.5,
      (181, 128): 0,
      (78, 128): 255,
      (76, 128): 127.5,
      (128, 158): 255,
      (128, 160): 127.5,
      (128, 161): 0,
      (128, 98): 255,
      (158, 152): 255,
      (98, 104): 255,
    },
  ),
  (
    EffectKind.ellipse,
    {
      ..._whiteAndHard,
      'ellipseCenter.x': 128.5,
      'ellipseCenter.y': 128.5,
      'ellipseWidth': 100,
      'ellipseHeight': 60,
      'ellipseThickness': 1,
    },
    {(158, 152): 255, (98, 152): 255, (178, 128): 255, (179, 128): 0},
  ),
];

/// What a mode of blend.wgsl's makes of 204, 77 and 51 at 60 per cent over
/// 201, 60 and 40, by hand: six tenths of the way from what lay there to the
/// two blended — 201 + 204 past all there is, 201 · 204 / 255, and so on, as
/// the W3C's Compositing and Blending has each.
const _blended = <EffectOperation, List<double>>{
  EffectOperation.normal: [202.8, 70.2, 46.6],
  EffectOperation.add: [233.4, 106.2, 70.6],
  EffectOperation.multiply: [176.9, 34.9, 20.8],
  EffectOperation.screen: [226.9, 95.3, 65.8],
  EffectOperation.overlay: [220.4, 45.7, 25.6],
  EffectOperation.hardLight: [220.4, 45.7, 25.6],
  EffectOperation.darken: [201, 60, 40],
  EffectOperation.lighten: [202.8, 70.2, 46.6],
  EffectOperation.difference: [82.2, 34.2, 22.6],
  EffectOperation.colorDodge: [233.4, 75.6, 46],
};

/// fx Checkerboard, Grid, Circle, Vignette, Focus Lines, Speed Lines and
/// 4-Color Gradient, laid by the engine.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = fourTilesSide;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  ResolvedLayerEffect made(EffectKind kind, Map<String, double> lanes) => fx(
    kind,
    lanes,
    points: {
      for (final spec in kind.parameters)
        if (spec.unit == EffectParameterUnit.point)
          spec.id: switch ((lanes['${spec.id}.x'], lanes['${spec.id}.y'])) {
            (final x?, final y?) => CanvasPoint(x: x, y: y),
            _ => null,
          },
    },
  );

  Future<List<int> Function(int x, int y)> laid(
    BitmapSurface over,
    List<ResolvedLayerEffect> effects,
  ) async {
    final out = await aRowLaidOnTheEngine(composite, letters, over, effects);
    return (int x, int y) =>
        out.sublist((y * side + x) * 4, (y * side + x) * 4 + 4);
  }

  List<int> where(int x, int y) => [x, y, 128, 255];

  /// Eight colours, each as opaque as it lies far across.
  List<int> fading(int x, int y) => [
    ...const <List<int>>[
      [201, 60, 40],
      [40, 160, 220],
      [128, 128, 128],
      [230, 230, 60],
      [20, 20, 20],
      [250, 250, 250],
      [90, 200, 90],
      [150, 40, 190],
    ][y ~/ 32],
    x,
  ];

  for (final (kind, lanes, drawn) in _drawn) {
    test('${kind.label} $lanes takes as much of a pixel as it covers', () async {
      final at = await laid(aPictureOfFourTiles(where), [made(kind, lanes)]);
      for (final MapEntry(key: (x, y), value: told) in drawn.entries) {
        final [r, g, b, a] = at(x, y);
        expect(
          a,
          told is num ? closeTo(told, 0.6) : told,
          reason: '($x, $y)',
        );
        expect([r, g, b], a == 0 ? [0, 0, 0] : [255, 255, 255]);
      }
    });
  }

  // 🚨EVERY SOFTNESS IS ONE: a pattern under a feather is that pattern hard
  // and blurred by as much, where no edge of the paper is near. A circle's
  // is while the feather is no wider than its radius, and within a thirtieth
  // of all at twice that.
  for (final (name, feather, near, hard, soft) in [
    (
      'a checkerboard, as far each way',
      24,
      1.6,
      (EffectKind.checkerboard, _bySliders, {'patternHeight': 40.0}),
      {'patternFeatherWidth': 24.0, 'patternFeatherHeight': 24.0},
    ),
    (
      'one whose edges run into each other',
      50,
      1.6,
      (EffectKind.checkerboard, _bySliders, {'patternHeight': 26.0}),
      {'patternFeatherWidth': 50.0, 'patternFeatherHeight': 50.0},
    ),
    (
      'a grid',
      9,
      1.6,
      (
        EffectKind.grid,
        _bySliders,
        {'patternHeight': 30.0, 'gridBorder': 7.0},
      ),
      {'patternFeatherWidth': 9.0, 'patternFeatherHeight': 9.0},
    ),
    (
      'a circle',
      20,
      1.6,
      (EffectKind.circle, _middle, {'circleRadius': 40.0}),
      {'circleFeatherOuter': 20.0},
    ),
    (
      'one as soft as it is wide',
      50,
      2.1,
      (EffectKind.circle, _middle, {'circleRadius': 50.0}),
      {'circleFeatherOuter': 50.0},
    ),
    (
      'one twice as soft',
      60,
      255 / 30,
      (EffectKind.circle, _middle, {'circleRadius': 30.0}),
      {'circleFeatherOuter': 60.0},
    ),
    (
      'a thin ring',
      20,
      1.6,
      (
        EffectKind.circle,
        _middle,
        {'circleRadius': 50.0, 'circleEdge': 2.0, 'circleThickness': 6.0},
      ),
      {'circleFeatherOuter': 20.0, 'circleFeatherInner': 20.0},
    ),
  ]) {
    test('the feather of $name is a blur of as much', () async {
      final (kind, some, others) = hard;
      final lanes = {...some, ...others};
      final over = aPictureOfFourTiles(where);
      final feathered = await laid(over, [
        made(kind, {...lanes, ...soft}),
      ]);
      final blurred = await laid(over, [
        made(kind, lanes),
        fx(EffectKind.blur, {'blurriness': feather.toDouble()}),
      ]);
      var parts = 0;
      for (var y = feather; y < side - feather; y += 3) {
        for (var x = feather; x < side - feather; x += 3) {
          final (told, a) = (blurred(x, y)[3], feathered(x, y)[3]);
          expect(a, closeTo(told, near), reason: '($x, $y)');
          parts += told > 5 && told < 250 ? 1 : 0;
        }
      }
      expect(parts, greaterThan(100), reason: '⛔premise');
    });
  }

  // Two blacks and two whites across from each other: their middle is as
  // light as half of white, 0.5 in OKLab, an eighth of its light, 99 of 255 —
  // and 188 of a colour's own light, or 128 as they are stored, would be a
  // mean of another kind.
  test('four colours mix as light to look at as they lie near', () async {
    const places = {
      'fourPoint1.x': 28.5, 'fourPoint1.y': 28.5, //
      'fourPoint2.x': 228.5, 'fourPoint2.y': 28.5,
      'fourPoint3.x': 28.5, 'fourPoint3.y': 228.5,
      'fourPoint4.x': 228.5, 'fourPoint4.y': 228.5,
    };
    ResolvedLayerEffect four(List<double> colors, double blend) =>
        made(EffectKind.fourColorGradient, {
          ...places,
          for (final (at, color) in colors.indexed) 'fourColor${at + 1}': color,
          'fourBlend': blend,
        });
    const black = 4278190080.0; // 0xFF000000
    const white = 4294967295.0; // 0xFFFFFFFF
    const red = 4294901760.0; // 0xFFFF0000
    final over = aPictureOfFourTiles(where);
    final grey = await laid(over, [four([black, white, white, black], 100)]);
    final [r, g, b, a] = grey(128, 128);
    for (final channel in [r, g, b]) {
      expect(channel, closeTo(99.1, 1.1));
    }
    expect(a, 255);
    // By a little blend a place's own colour is all there is at it, and past
    // it too: none of the mean of the four.
    final near = await laid(over, [four([red, white, black, white], 5)]);
    for (final (x, y) in const [(28, 28), (0, 0), (70, 70)]) {
      final [red, green, blue, alpha] = near(x, y);
      expect((red, alpha), (255, 255), reason: 'at ($x, $y)');
      // But for the throw that keeps it from lying in bands.
      expect([green, blue], everyElement(lessThan(2)), reason: '($x, $y)');
    }
    // Half way between two places it is as much of both, by any blend.
    final sharp = await laid(over, [four([black, white, black, white], 5)]);
    expect(sharp(128, 28)[0], closeTo(99.1, 1.1));
    // All four one colour is that one everywhere.
    final one = await laid(over, [four(List.filled(4, white), 100)]);
    expect(one(3, 200), [255, 255, 255, 255]);
    expect(one(128, 128), [255, 255, 255, 255]);
  });

  test('a jitter throws a pixel so many hundredths of a byte more', () async {
    final over = aPictureOfFourTiles(where);
    Future<int> widest(double jitter) async {
      const grey = 4286611584.0; // 0xFF808080
      final at = await laid(over, [
        made(EffectKind.fourColorGradient, {
          for (final one in [1, 2, 3, 4]) 'fourColor$one': grey,
          'fourJitter': jitter,
        }),
      ]);
      var most = 0;
      for (var y = 0; y < side; y += 5) {
        for (var x = 0; x < side; x += 5) {
          for (final channel in at(x, y).take(3)) {
            most = math.max(most, (channel - 128).abs());
          }
        }
      }
      return most;
    }

    // Three steps of a byte, half either way, and as many as it says more.
    expect(await widest(500), 3);
    expect(await widest(200), inInclusiveRange(1, 2));
  });

  for (final MapEntry(key: operation, value: told) in _blended.entries) {
    const colour = 4291579187.0; // 0xFFCC4D33
    test('by ${operation.name} four colours are laid as a row is, a half-clear '
        'pixel as a whole one, and as clear as it was', () async {
      final at = await laid(aPictureOfFourTiles(fading), [
        made(EffectKind.fourColorGradient, {
          for (final one in [1, 2, 3, 4]) 'fourColor$one': colour,
          'patternOpacity': 60,
          'patternBlend': operation.index.toDouble(),
        }),
      ]);
      for (final x in [255, 200, 128]) {
        final [r, g, b, a] = at(x, 16);
        final reason = 'at $x: $r $g $b $a for $told';
        expect(a, x, reason: reason);
        for (final (channel, value) in [r, g, b].indexed) {
          // A byte of a half-clear one is two of its colour.
          expect(value, closeTo(told[channel], 2.1), reason: reason);
        }
      }
      expect(at(0, 16), [0, 0, 0, 0]);
    });

    final within = operation != EffectOperation.normal;
    test('by ${operation.name} a pattern is laid '
        '${within ? 'within the drawing' : 'as a row is, on clear paper too'}',
        () async {
      final at = await laid(aPictureOfFourTiles(fading), [
        made(EffectKind.circle, {
          'circleRadius': 400,
          'patternColor': colour,
          'patternOpacity': 60,
          'patternBlend': operation.index.toDouble(),
        }),
      ]);
      for (final x in [255, 200, 128, 0]) {
        final [r, g, b, a] = at(x, 16);
        if (within) {
          expect(a, x);
        } else {
          expect(a, closeTo(153 + 0.4 * x, 0.6), reason: 'at $x');
        }
        for (final (channel, value) in [r, g, b].indexed) {
          final own = const [204, 77, 51][channel];
          final shown = switch (x) {
            0 when within => 0,
            _ when within => told[channel],
            _ => ((255 - x) * 0.6 * own + x * told[channel]) / (153 + 0.4 * x),
          };
          // A byte of a half-clear one is two of its colour.
          expect(value, closeTo(shown, 2.1), reason: 'at $x: $r $g $b $a');
        }
      }
    });
  }

  test('the eyedropper reads what is laid', () async {
    final all = [
      for (final (kind, lanes, _) in _drawn) made(kind, lanes),
      made(EffectKind.checkerboard, {
        ..._bySliders,
        'patternFeatherWidth': 30,
        'patternFeatherHeight': 0.5,
      }),
      made(EffectKind.grid, {
        ..._bySliders,
        'patternHeight': 30,
        'gridBorder': 12,
        'patternFeatherWidth': 6,
        'patternFeatherHeight': 90,
      }),
      made(EffectKind.circle, {
        'circleEdge': 2,
        'circleThickness': 30,
        'circleFeatherInner': 20,
        'circleFeatherOuter': 70,
      }),
      for (final kind in const [
        EffectKind.circle,
        EffectKind.fourColorGradient,
      ])
        for (final operation in const [
          EffectOperation.none,
          EffectOperation.normal,
        ])
          made(kind, {
            'patternOpacity': 60,
            'patternBlend': operation.index.toDouble(),
          }),
      made(EffectKind.fourColorGradient, {'fourBlend': 20, 'fourJitter': 300}),
      for (final ink in const [0.0, 1.0, 2.0])
        made(EffectKind.halftone, {'halftoneInk': ink, 'groundOpacity': 45}),
      for (final operation in const [
        EffectOperation.none,
        EffectOperation.normal,
        EffectOperation.multiply,
      ])
        for (final (evolution, cycle) in const [(0.0, 0.0), (500.0, 1.0)]) ...[
          made(EffectKind.focusLines, {
            'linesCenter.x': 90.3,
            'linesCenter.y': 300,
            'linesCount': 60,
            'lineRandomness': 100,
            'randomSeed': 3 + evolution,
            'evolution': evolution,
            'cycleEvolution': cycle,
            'patternBlend': operation.index.toDouble(),
          }),
          made(EffectKind.speedLines, {
            'linesOffset.x': 33.3,
            'linesOffset.y': -20,
            'linesAngle': 25 - evolution,
            'linesLength': 170,
            'linesSpacing': 14.2,
            'lineTaper': 60,
            'randomSeed': evolution,
            'evolution': evolution,
            'cycleEvolution': cycle,
            'patternBlend': operation.index.toDouble(),
          }),
        ],
      for (final over in const [0.0, 1.0]) ...[
        made(EffectKind.beam, {
          'beamStart.x': 30.3,
          'beamStart.y': 40.7,
          'beamEnd.x': 215,
          'beamEnd.y': 190.2,
          'beamLength': 0.8,
          'beamStartThickness': 90,
          'beamEndThickness': 0.5,
          'beamSoftness': 0.7,
          'overOriginal': over,
        }),
        made(EffectKind.beam, {
          'beamLength': 0,
          'beamStartThickness': 70,
          'beamEndThickness': 70,
          'beamSoftness': 1,
          'overOriginal': over,
        }),
        made(EffectKind.ellipse, {
          'ellipseWidth': 190,
          'ellipseHeight': 70,
          'ellipseThickness': 50,
          'overOriginal': over,
        }),
        made(EffectKind.ellipse, {
          'ellipseWidth': 0,
          'ellipseHeight': 120,
          'ellipseThickness': 30,
          'beamSoftness': 0.1,
          'overOriginal': over,
        }),
      ],
      made(EffectKind.solidComposite, {
        'sourceOpacity': 70,
        'solidOpacity': 80,
        'solidColor': 4291579187.0, // 0xFFCC4D33
      }),
      made(EffectKind.solidComposite, {}),
    ];
    final over = aPictureOfFourTiles(fading);
    for (final effect in all) {
      final at = await laid(over, [effect]);
      for (var one = 0; one < side * side; one += 379) {
        final (x, y) = (one % side, one ~/ side);
        final [red, green, blue, alpha] = fading(x, y);
        final read = pixelThroughChain(
          [effect],
          red: red,
          green: green,
          blue: blue,
          alpha: alpha,
          on: (paper: over.canvasSize, x: x, y: y),
        );
        final [r, g, b, a] = at(x, y);
        final reason = '${effect.kind.label} at ($x, $y): $read, $r $g $b $a';
        expect(read.alpha, closeTo(a, 1), reason: reason);
        if (a > 0) {
          // A byte's rounding of a colour little of is there of.
          final near = 0.6 + (a < 255 ? 1 : 0);
          expect(read.red, closeTo(r, near), reason: reason);
          expect(read.green, closeTo(g, near), reason: reason);
          expect(read.blue, closeTo(b, near), reason: reason);
        }
      }
    }
  });
}
