import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/effect_operation.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';
import '../helpers/the_chart_after_effects_drew_over.dart';

/// What an effect was laid over: the chart; a picture whose red is how far
/// across a pixel lies and whose green how far down; and a white dot in the
/// middle of black, which a lens of 20,000 per cent shows its own shape by.
enum _Over { chart, where, dot }

/// (An effect, its lanes, its points, what it was laid over, what some pixels
/// came out as: straight, of 255.)
typedef _Drawn = (
  EffectKind,
  Map<String, double>,
  Map<String, (double, double)>,
  _Over,
  List<((int, int), List<double>)>,
);

const _wall = {'tileWidth': 40.0, 'tileHeight': 30.0};
const _small = {'tileWidth': 30.0, 'tileHeight': 30.0};
const _middle = (128.0, 128.0);

/// What After Effects 2027 drew (검증 2026-12-24, on
/// what-moves-the-pixels-joins-the-fx-list), 16 bits a channel. The lanes not
/// named are as they are added.
const _drawn = <_Drawn>[
  (EffectKind.offset, {}, {'shiftCenterTo': (128.3, 127.6)}, _Over.chart, [
    ((7, 9), [105.7, 169, 143.5, 255]),
    ((61, 17), [162.6, 76.9, 168.7, 255]),
    ((30, 34), [160.8, 167.8, 140.3, 255]),
    ((46, 100), [173.3, 132.8, 153.5, 255]),
    ((231, 123), [50.3, 69, 87.8, 255]),
  ]),
  (
    EffectKind.mirror,
    {'mirrorAngle': 30},
    {'mirrorCenter': _middle},
    _Over.chart,
    [
      ((214, 93), [136.6, 243.3, 248.8, 255]),
      ((141, 127), [76.3, 93.7, 226.4, 255]),
      ((153, 139), [241.6, 30.8, 229.6, 255]),
      ((170, 182), [26.4, 175.1, 39.6, 255]),
      ((205, 219), [11.1, 107.8, 53.8, 255]),
    ],
  ),
  (
    EffectKind.mirror,
    {'mirrorAngle': 45},
    {'mirrorCenter': (60.5, 60.5)},
    _Over.chart,
    [
      ((115, 12), [45, 191, 165, 255]),
      ((71, 53), [184, 122, 82, 255]),
      ((119, 66), [246, 215, 181, 255]),
      ((64, 107), [35, 20, 90, 255]),
      ((118, 102), [102, 154, 254, 255]),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 50, 'polarConversion': 0},
    {},
    _Over.chart,
    [
      ((7, 9), [204, 77, 51, 255]),
      ((192, 32), [255, 255, 255, 167.3]),
      ((214, 93), [255, 255, 255, 165]),
      ((87, 119), [46, 179.5, 233.4, 255]),
      ((153, 139), [96, 128, 160, 255]),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 100, 'polarConversion': 0},
    {},
    _Over.chart,
    [
      ((133, 19), [204, 77, 51, 250.5]),
      ((161, 49), [255, 255, 255, 222.1]),
      ((209, 75), [204, 77, 51, 173.8]),
      ((82, 101), [168.5, 133.9, 21.8, 255]),
      ((123, 120), [155.7, 134.4, 153.4, 255]),
      ((7, 9), [0, 0, 0, 0]),
    ],
  ),
  (
    EffectKind.polarCoordinates,
    {'polarInterpolation': 100, 'polarConversion': 1},
    {},
    _Over.chart,
    [
      ((7, 9), [94.5, 101.8, 3, 255]),
      ((35, 52), [208.2, 13.1, 196.5, 255]),
      ((137, 73), [255, 255, 255, 100.7]),
      ((231, 123), [204, 77, 51, 255]),
      ((170, 182), [204, 77, 51, 132.3]),
    ],
  ),
  // Smaller: a pixel the mean of four places in it.
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (60, 50),
      'pinUpperRight': (180, 70),
      'pinLowerLeft': (70, 190),
      'pinLowerRight': (200, 170),
    },
    _Over.chart,
    [
      ((101, 72), [148.5, 104.8, 38.1, 255]),
      ((70, 89), [211.1, 79.1, 222.4, 255]),
      ((136, 109), [91.4, 114.1, 191.2, 255]),
      ((117, 138), [51, 102, 230, 128]),
      ((189, 140), [255, 255, 255, 228.2]),
      ((30, 30), [0, 0, 0, 0]),
    ],
  ),
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (-100, -60),
      'pinUpperRight': (400, -20),
      'pinLowerLeft': (-40, 330),
      'pinLowerRight': (330, 300),
    },
    _Over.chart,
    [
      ((7, 9), [66.8, 104, 163, 255]),
      ((138, 37), [116.5, 226.4, 22.3, 255]),
      ((83, 65), [8.5, 160, 105.4, 255]),
      ((46, 100), [209.9, 139.1, 191.9, 255]),
      ((14, 153), [187, 144.8, 59.1, 255]),
      ((247, 189), [255, 255, 255, 103.6]),
    ],
  ),
  // Corners that cross, and one in among the others: no one map lays them,
  // and each row runs evenly from side to side (2026-12-25).
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (20, 30),
      'pinUpperRight': (230, 10),
      'pinLowerLeft': (250, 200),
      'pinLowerRight': (10, 240),
    },
    _Over.where,
    [
      ((169, 20), [187, 5.1, 128, 255]),
      ((143, 55), [171.5, 46, 128, 255]),
      ((141, 127), [79, 141.2, 128, 255]),
      ((80, 173), [245.1, 182.9, 128, 255]),
      ((43, 208), [253, 220.9, 128, 255]),
      ((40, 120), [0, 0, 0, 0]),
      ((220, 100), [0, 0, 0, 0]),
    ],
  ),
  (
    EffectKind.cornerPin,
    {},
    {
      'pinUpperLeft': (10, 10),
      'pinUpperRight': (246, 20),
      'pinLowerLeft': (20, 246),
      'pinLowerRight': (90, 80),
    },
    _Over.where,
    [
      ((25, 16), [16, 5.8, 128, 255]),
      ((192, 32), [227.4, 48.1, 128, 255]),
      ((143, 55), [234.5, 140.9, 128, 255]),
      ((64, 107), [165.5, 221.5, 128, 255]),
      ((45, 136), [98.5, 206.5, 128, 255]),
      ((160, 160), [0, 0, 0, 0]),
    ],
  ),
  (EffectKind.motionTile, _wall, {'tileCenter': (100, 90)}, _Over.chart, [
    ((179, 56), [127, 92, 233, 255]),
    ((117, 138), [96, 128, 160, 255]),
    ((176, 164), [42, 181, 41, 255]),
    ((84, 227), [80, 197, 133, 255]),
  ]),
  (
    EffectKind.motionTile,
    {..._wall, 'tileMirrors': 1},
    {'tileCenter': (100, 90)},
    _Over.where,
    [
      ((7, 9), [103, 140, 128, 255]),
      ((53, 46), [11, 17, 128, 255]),
      ((69, 125), [51, 246, 128, 255]),
      ((242, 171), [27, 112, 128, 255]),
      ((12, 225), [90, 67, 128, 255]),
    ],
  ),
  (
    EffectKind.motionTile,
    {..._small, 'tilePhase': 50},
    {'tileCenter': (100.3, 90.7)},
    _Over.where,
    [
      ((7, 9), [74, 77, 128, 255]),
      ((174, 38), [119, 174, 128, 255]),
      ((208, 111), [232, 161, 128, 255]),
      ((135, 145), [245, 54, 128, 255]),
      ((169, 218), [102, 6, 128, 255]),
    ],
  ),
  (
    EffectKind.motionTile,
    {..._small, 'tileMirrors': 1, 'tilePhase': -50, 'tilePhaseAcross': 1},
    {'tileCenter': (100.3, 90.7)},
    _Over.where,
    [
      ((7, 9), [145, 142, 128, 255]),
      ((89, 47), [127, 16, 128, 255]),
      ((51, 118), [34, 220, 128, 255]),
      ((207, 147), [8, 194, 128, 255]),
      ((116, 174), [217, 104, 128, 255]),
    ],
  ),
  (
    EffectKind.motionTile,
    {
      'tileWidth': 50,
      'tileHeight': 50,
      'tileOutputWidth': 47,
      'tileOutputHeight': 61,
    },
    {'tileCenter': (100, 90)},
    _Over.where,
    [
      ((107, 54), [143, 57, 128, 255]),
      ((155, 67), [239, 83, 128, 255]),
      ((87, 119), [103, 187, 128, 255]),
      ((152, 175), [233, 43, 128, 255]),
      ((60, 128), [0, 0, 0, 0]),
      ((128, 210), [0, 0, 0, 0]),
    ],
  ),
  (EffectKind.magnify, {..._dot, 'magnifyFeather': 10}, {}, _Over.dot, [
    ((137, 73), [205, 205, 205, 255]),
    ((155, 67), [26, 26, 26, 255]),
    ((88, 83), [136, 136, 136, 255]),
    ((178, 92), [97, 97, 97, 255]),
    ((176, 164), [115, 115, 115, 255]),
    ((20, 20), [0, 0, 0, 255]),
  ]),
  (
    EffectKind.magnify,
    {..._dot, 'magnifyShape': 1, 'magnifyFeather': 40},
    {},
    _Over.dot,
    [
      ((71, 53), [22, 22, 22, 255]),
      ((119, 66), [120, 120, 120, 255]),
      ((178, 92), [153, 153, 153, 255]),
      ((63, 143), [106, 106, 106, 255]),
      ((206, 183), [15, 15, 15, 255]),
    ],
  ),
  (EffectKind.magnify, {..._dot, 'magnifyOpacity': 40}, {}, _Over.dot, [
    ((137, 73), [102, 102, 102, 255]),
    ((81, 137), [102, 102, 102, 255]),
    ((30, 128), [0, 0, 0, 255]),
  ]),
  (
    EffectKind.magnify,
    {'magnification': 200, 'magnifySize': 90},
    {'magnifyCenter': (100.3, 90.7)},
    _Over.chart,
    [
      ((61, 17), [192, 154, 80, 255]),
      ((120, 30), [158, 249, 70, 255]),
      ((34, 88), [26, 159, 200, 255]),
      ((87, 119), [164, 241, 220, 255]),
      ((117, 138), [2, 41, 234, 255]),
      ((230, 40), [96, 128, 160, 255]),
    ],
  ),
  // Linked, its size is as many times as large as what it shows; and its
  // feather too.
  (EffectKind.magnify, {..._linked, 'magnifyLink': 1}, {}, _Over.where, [
    ((83, 65), [92, 78, 128, 255]),
    ((106, 90), [119, 113, 128, 255]),
    ((87, 119), [111, 124, 128, 255]),
    ((80, 173), [109, 146, 128, 255]),
  ]),
  (EffectKind.magnify, {..._linked, 'magnifyLink': 2}, {}, _Over.where, [
    ((143, 55), [138, 78, 128, 255]),
    ((142, 91), [133, 113, 128, 255]),
    ((105, 126), [119, 127, 128, 255]),
    ((80, 173), [103, 151, 128, 255]),
  ]),
];

const _dot = {'magnification': 20000.0, 'magnifySize': 60.0};
const _linked = {
  'magnification': 250.0,
  'magnifySize': 30.0,
  'magnifyFeather': 8.0,
};

/// The effects that lay a whole picture elsewhere, laid by the engine beside
/// After Effects' own.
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

  bool lit(int at) => at >= 125 && at < 131;
  final over = {
    _Over.chart: aPictureOfFourTiles(theAeChart),
    _Over.where: aPictureOfFourTiles((x, y) => [x, y, 128, 255]),
    _Over.dot: aPictureOfFourTiles(
      (x, y) => lit(x) && lit(y)
          ? const [255, 255, 255, 255]
          : const [0, 0, 0, 255],
    ),
  };

  void comesOutAs(List<int> laid, (int, int) pixel, List<double> there) {
    final (x, y) = pixel;
    final at = (y * side + x) * 4;
    final out = laid.sublist(at, at + 4);
    for (var channel = 0; channel < 4; channel += 1) {
      expect(
        out[channel],
        closeTo(there[channel], 1.5),
        reason: 'at $pixel: $out',
      );
    }
  }

  for (final (kind, lanes, points, picture, drawn) in _drawn) {
    test('${kind.label} $lanes at $points lays a picture as After Effects '
        'lays it', () async {
      final laid = await aRowLaidOnTheEngine(
        composite,
        letters,
        over[picture]!,
        [
          fx(
            kind,
            lanes,
            points: {
              for (final MapEntry(:key, value: (x, y)) in points.entries)
                key: CanvasPoint(x: x, y: y),
            },
          ),
        ],
      );
      for (final (at, there) in drawn) {
        comesOutAs(laid, at, there);
      }
    });
  }

  test('a lens is laid by its Blending Mode, as much as its opacity — by '
      'None, all past it goes', () async {
    final flat = aPictureOfFourTiles((_, _) => const [200, 100, 50, 255]);
    const own = [200.0, 100.0, 50.0, 255.0];
    const multiplied = [156.9, 39.2, 9.8, 255.0];
    for (final (blend, opacity, inside, past) in const [
      (EffectOperation.normal, 100.0, own, own),
      (EffectOperation.multiply, 100.0, multiplied, own),
      (EffectOperation.multiply, 40.0, [182.7, 75.7, 33.9, 255.0], own),
      (EffectOperation.none, 100.0, own, [0.0, 0.0, 0.0, 0.0]),
      (EffectOperation.none, 0.0, [0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0]),
    ]) {
      final laid = await aRowLaidOnTheEngine(composite, letters, flat, [
        fx(EffectKind.magnify, {
          'magnifySize': 40,
          'magnifyOpacity': opacity,
          'magnifyBlend': blend.index.toDouble(),
        }, points: {'magnifyCenter': CanvasPoint(x: 100, y: 100)}),
      ]);
      comesOutAs(laid, (110, 95), inside);
      comesOutAs(laid, (180, 100), past);
    }
  });
}
