import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// (A pattern, its lanes, how far of 255 it may lie from After Effects',
/// and what some pixels came out as there, premultiplied.)
typedef _Drawn = (
  EffectKind,
  Map<String, double>,
  double,
  Map<(int, int), List<double>>,
);

/// The same of a pattern left by itself in white: how opaque it is.
Map<(int, int), List<double>> _white(Map<(int, int), double> alphas) => {
  for (final MapEntry(:key, value: alpha) in alphas.entries)
    key: [alpha, alpha, alpha, alpha],
};

/// 204, 77 and 51 of 255, half of it laid as Normal.
const _halfRed = <String, double>{
  'patternColor': 4291579187, // 0xFFCC4D33
  'patternOpacity': 50,
  'patternBlend': 1,
};

/// What After Effects 2027 made of a picture as red as it is far across, as
/// green as it is down, and half blue — or of eight colours under eight
/// alphas ([_soft]) —, 256 by 256 (검증 2026-12-23, on
/// what-moves-the-pixels-joins-the-fx-list). The lanes not named are as they
/// are added.
final _drawn = <_Drawn>[
  (EffectKind.checkerboard, {}, 0.6, _white({
    (240, 253): 127,
    (165, 112): 127,
    (18, 55): 255,
    (196, 11): 255,
    (65, 190): 0,
  })),
  (
    EffectKind.checkerboard,
    {
      ..._halfRed,
      'patternAnchor.x': 100,
      'patternAnchor.y': 90.5,
      'patternSizeFrom': 2,
      'patternWidth': 40,
      'patternHeight': 24,
    },
    0.6,
    {
      (13, 139): [13, 139, 128, 255],
      (41, 75): [41, 75, 128, 255],
      (172, 219): [188, 148, 90, 255],
      (15, 177): [109, 127, 90, 255],
    },
  ),
  (
    EffectKind.checkerboard,
    {
      'patternSizeFrom': 2,
      'patternWidth': 40,
      'patternHeight': 24,
      'patternFeatherWidth': 10,
      'patternFeatherHeight': 6,
    },
    1.6,
    _white({
      (19, 151): 74,
      (142, 126): 30,
      (222, 248): 127,
      (210, 11): 61,
      (87, 194): 161,
      (68, 159): 0,
    }),
  ),
  (EffectKind.grid, {}, 0.6, _white({
    (2, 217): 127,
    (227, 181): 178,
    (174, 130): 127,
    (181, 214): 178,
    (49, 27): 255,
    (173, 121): 0,
  })),
  (
    EffectKind.grid,
    {
      'patternSizeFrom': 2,
      'patternWidth': 40,
      'patternHeight': 30,
      'gridBorder': 8,
    },
    0.6,
    _white({(7, 212): 255, (48, 33): 255, (12, 64): 0, (138, 114): 0}),
  ),
  (
    EffectKind.grid,
    {
      ..._halfRed,
      'patternAnchor.x': 100.5,
      'patternAnchor.y': 90,
      'patternSizeFrom': 2,
      'patternWidth': 40,
      'patternHeight': 30,
      'gridInverted': 1,
    },
    1.1,
    {
      (170, 222): [187, 150, 90, 255],
      (117, 212): [138, 179, 109, 255],
      (43, 238): [83, 198, 109, 255],
      (155, 218): [179, 148, 90, 255],
    },
  ),
  (
    EffectKind.grid,
    {
      'patternSizeFrom': 2,
      'patternWidth': 40,
      'patternHeight': 30,
      'gridBorder': 8,
      'patternFeatherWidth': 10,
      'patternFeatherHeight': 6,
    },
    7,
    _white({
      (47, 147): 46,
      (37, 8): 154,
      (8, 186): 113,
      (250, 227): 22,
      (59, 181): 0,
    }),
  ),
  (EffectKind.circle, {}, 1.1, _white({
    (100, 58): 19,
    (54, 119): 191,
    (81, 69): 21,
    (172, 68): 114,
    (87, 65): 71,
    (51, 66): 0,
  })),
  (EffectKind.circle, {'circleEdge': 1, 'circleEdgeRadius': 40}, 1.1, _white({
    (58, 153): 181,
    (149, 95): 58,
    (118, 166): 220,
    (91, 114): 48,
    (108, 89): 255,
    (239, 10): 0,
  })),
  (EffectKind.circle, {'circleEdge': 2, 'circleThickness': 20}, 1.1, _white({
    (180, 194): 22,
    (87, 201): 206,
    (125, 192): 199,
    (66, 78): 255,
    (209, 218): 0,
  })),
  (EffectKind.circle, {'circleFeatherOuter': 20}, 1.1, _white({
    (177, 163): 233,
    (61, 91): 112,
    (199, 148): 126,
    (110, 39): 9,
    (10, 21): 0,
  })),
  (
    EffectKind.circle,
    {'circleEdge': 2, 'circleThickness': 30, 'circleFeatherInner': 20},
    1.1,
    _white({
      (131, 64): 166,
      (72, 107): 126,
      (98, 177): 112,
      (174, 96): 99,
      (54, 229): 0,
    }),
  ),
  (
    EffectKind.circle,
    {'patternOpacity': 50, 'patternBlend': 1, 'circleInverted': 1},
    1.1,
    {
      (51, 169): [153, 212, 191, 255],
      (194, 2): [224, 128, 191, 255],
      (166, 119): [166, 119, 128, 255],
      (88, 40): [171, 147, 191, 255],
    },
  ),
  (EffectKind.fourColorGradient, {}, 0.6, {
    (199, 232): [64.4, 53.5, 201.5, 255],
    (14, 55): [204.1, 191.5, 63.5, 255],
    (88, 11): [167.4, 199.5, 55.5, 255],
    (74, 132): [169.1, 123.7, 131.3, 255],
  }),
  (EffectKind.fourColorGradient, {'fourBlend': 20}, 0.6, {
    (194, 36): [20.4, 238.4, 16.6, 255],
    (147, 56): [92.8, 201.6, 53.3, 255],
    (240, 218): [5.3, 6.1, 248.9, 255],
    (92, 50): [192.5, 213.2, 41.8, 255],
  }),
];

/// The same of [_soft].
const _drawnOfSoft = <_Drawn>[
  (
    EffectKind.fourColorGradient,
    {
      'fourBlend': 300,
      'fourPoint1.x': 60,
      'fourPoint1.y': 40,
      'fourPoint2.x': 200,
      'fourPoint2.y': 90,
    },
    0.6,
    {
      (97, 124): [82.8, 84.6, 75.3, 160],
      (81, 127): [101.7, 100.9, 91.1, 192],
      (193, 32): [29.4, 37.6, 26.4, 64],
      (231, 112): [10.1, 12.8, 11.1, 24],
      (30, 190): [143.4, 120.5, 134.5, 255],
    },
  ),
  // Beside no picture of After Effects': what the eyedropper reads of them.
  (EffectKind.fourColorGradient, {'fourJitter': 100}, 0, {}),
  (EffectKind.fourColorGradient, {'patternOpacity': 40}, 0, {}),
  (
    EffectKind.fourColorGradient,
    {'patternOpacity': 40, 'patternBlend': 1},
    0,
    {},
  ),
];

/// fx Checkerboard, Grid, Circle and 4-Color Gradient, laid by the engine
/// beside After Effects' own.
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

  ResolvedLayerEffect pattern(EffectKind kind, Map<String, double> lanes) =>
      fx(
        kind,
        lanes,
        points: {
          for (final spec in kind.parameters)
            if (spec.unit == EffectParameterUnit.point)
              spec.id: switch ((
                lanes['${spec.id}.x'],
                lanes['${spec.id}.y'],
              )) {
                (final x?, final y?) => CanvasPoint(x: x, y: y),
                _ => null,
              },
        },
      );

  const soft = [
    [255, 255, 255],
    [204, 77, 51],
    [51, 102, 230],
    [64, 64, 64],
    [150, 150, 150],
    [30, 200, 90],
    [240, 220, 20],
    [140, 90, 170],
  ];
  const alphas = [255, 224, 192, 160, 128, 96, 64, 24];
  List<int> where(int x, int y) => [x, y, 128, 255];
  List<int> softly(int x, int y) => [...soft[y ~/ 32], alphas[x ~/ 32]];

  void draws(List<_Drawn> all, List<int> Function(int x, int y) of) {
    late final picture = aPictureOfFourTiles(of);
    for (final (kind, lanes, off, drawn) in all) {
      test('${kind.label} $lanes is as After Effects draws it, and the '
          'eyedropper reads what is laid', () async {
        final effect = pattern(kind, lanes);
        final out = await aRowLaidOnTheEngine(composite, letters, picture, [
          effect,
        ]);
        List<int> laid(int x, int y) =>
            out.sublist((y * side + x) * 4, (y * side + x) * 4 + 4);
        for (final MapEntry(key: (x, y), value: told) in drawn.entries) {
          final [r, g, b, a] = laid(x, y);
          final reason = '($x, $y): $r $g $b $a for $told';
          expect(a, closeTo(told[3], off + 0.5), reason: reason);
          for (final (at, channel) in [r, g, b].indexed) {
            expect(
              channel * a / 255,
              closeTo(told[at], off + 0.6),
              reason: reason,
            );
          }
        }
        for (var at = 0; at < side * side; at += 379) {
          final (x, y) = (at % side, at ~/ side);
          final [red, green, blue, alpha] = of(x, y);
          final read = pixelThroughChain(
            [effect],
            red: red,
            green: green,
            blue: blue,
            alpha: alpha,
            on: (paper: picture.canvasSize, x: x, y: y),
          );
          final [r, g, b, a] = laid(x, y);
          final reason = '($x, $y): $read for $r $g $b $a';
          expect(read.alpha, closeTo(a, 1), reason: reason);
          if (a > 0) {
            // A byte's rounding of a colour little of is there of.
            final near = 0.6 + (alpha < 255 || a < 255 ? 1 : 0);
            expect(read.red, closeTo(r, near), reason: reason);
            expect(read.green, closeTo(g, near), reason: reason);
            expect(read.blue, closeTo(b, near), reason: reason);
          }
        }
      });
    }
  }

  draws(_drawn, where);
  draws(_drawnOfSoft, softly);
}
