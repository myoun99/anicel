import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// (An effect, its lanes and its centre — the paper's middle where none is
/// named —, how far its places may lie from After Effects', what some pixels
/// came out as: straight, of 255.)
typedef _Drawn = (
  EffectKind,
  Map<String, double>,
  (double, double)?,
  double,
  List<((int, int), List<double>)>,
);

/// What After Effects 2027 drew over a picture whose red is how far across a
/// pixel lies and whose green how far down (검증 2026-12-23, on
/// what-moves-the-pixels-joins-the-fx-list), 16 bits a channel: where each
/// pixel was read from. The lanes not named are as they are added.
const _drawn = <_Drawn>[
  (EffectKind.twirl, {'twirlAngle': 90}, null, 0.1, [
    ((128, 128), [128, 128, 128, 255]),
    ((150, 128), [132.5, 106.5, 128, 255]),
    ((128, 90), [95.5, 108.3, 128, 255]),
    ((100, 160), [136.5, 169.7, 128, 255]),
    ((200, 140), [200.6, 120.1, 128, 255]),
    ((222, 128), [222, 126.9, 128, 255]),
    ((230, 128), [230, 128, 128, 255]),
    ((20, 30), [20, 30, 128, 255]),
  ]),
  // A whole turn After Effects reads a pixel off its own law here and there —
  // equal ways out, another turn —, so none of those is asked.
  (EffectKind.twirl, {'twirlAngle': -360, 'twirlRadius': 60}, null, 0.3, [
    ((133, 128), [133, 127.9, 128, 255]),
    ((150, 140), [152.4, 133.5, 128, 255]),
    ((90, 60), [99.5, 200.5, 128, 255]),
    ((30, 128), [225.6, 119.6, 128, 255]),
    ((200, 220), [11.2, 131.3, 128, 255]),
    ((150, 230), [70.2, 41.2, 128, 255]),
    ((240, 10), [0, 0, 0, 0]),
  ]),
  (EffectKind.twirl, {'twirlAngle': 45, 'twirlRadius': 100}, (60, 100), 0.1, [
    ((60, 100), [60, 100, 128, 255]),
    ((80, 100), [74.3, 85.9, 128, 255]),
    ((60, 40), [20.6, 54.7, 128, 255]),
    ((10, 180), [66, 194.2, 128, 255]),
    ((200, 200), [225.9, 145.5, 128, 255]),
    ((255, 0), [0, 0, 0, 0]),
    ((120, 90), [98.8, 53.2, 128, 255]),
  ]),
  (EffectKind.spherize, {'sphereRadius': 80}, null, 0.1, [
    ((128, 128), [128, 128, 128, 255]),
    ((148, 128), [141.1, 128, 128, 255]),
    ((128, 78), [128, 90.4, 128, 255]),
    ((90, 90), [98.7, 98.7, 128, 255]),
    ((190, 150), [181, 146.8, 128, 255]),
    ((207, 128), [206, 128, 128, 255]),
    ((208, 128), [208, 128, 128, 255]),
    ((40, 40), [40, 40, 128, 255]),
  ]),
  (EffectKind.spherize, {'sphereRadius': 200}, null, 0.1, [
    ((188, 128), [167.6, 128, 128, 255]),
    ((128, 0), [128, 31, 128, 255]),
    ((0, 0), [10.8, 10.8, 128, 255]),
    ((255, 255), [243.5, 243.5, 128, 255]),
    ((30, 200), [55, 181.6, 128, 255]),
  ]),
  (EffectKind.spherize, {'sphereRadius': 60}, (60, 90), 0.1, [
    ((60, 90), [60, 90, 128, 255]),
    ((80, 100), [73.5, 96.7, 128, 255]),
    ((60, 40), [60, 46.9, 128, 255]),
    ((100, 130), [97.9, 127.9, 128, 255]),
    ((119, 90), [118, 90, 128, 255]),
    ((121, 90), [121, 90, 128, 255]),
  ]),
  (EffectKind.bulge, {}, null, 0.1, [
    ((128, 128), [128, 128, 128, 255]),
    ((138, 128), [134.5, 128, 128, 255]),
    ((128, 100), [128, 107.6, 128, 255]),
    ((160, 150), [154.5, 146.2, 128, 255]),
    ((177, 128), [176, 128, 128, 255]),
    ((178, 128), [178, 128, 128, 255]),
    ((100, 140), [107.1, 137, 128, 255]),
  ]),
  (EffectKind.bulge, {'bulgeWidth': 90, 'bulgeDown': 40}, null, 0.1, [
    ((170, 128), [157.3, 128, 128, 255]),
    ((128, 110), [128, 115.5, 128, 255]),
    ((200, 140), [191.2, 138.5, 128, 255]),
    ((60, 120), [71.6, 121.4, 128, 255]),
    ((128, 168), [128, 168, 128, 255]),
    ((150, 150), [144.3, 144.3, 128, 255]),
  ]),
  (
    EffectKind.bulge,
    {'bulgeWidth': 80, 'bulgeDown': 80, 'bulgeHeight': -1},
    null,
    0.4,
    [
      ((140, 128), [144.3, 128, 128, 255]),
      ((128, 90), [128, 78.6, 128, 255]),
      ((180, 160), [189.4, 165.8, 128, 255]),
      ((70, 100), [61, 95.7, 128, 255]),
      ((128, 200), [128, 206.4, 128, 255]),
      ((50, 50), [50, 50, 128, 255]),
    ],
  ),
  (
    EffectKind.bulge,
    {'bulgeWidth': 80, 'bulgeDown': 80, 'bulgeHeight': 4},
    null,
    0.4,
    [
      ((140, 128), [122.9, 128, 128, 255]),
      ((128, 90), [128, 135.5, 128, 255]),
      ((180, 160), [142.5, 136.9, 128, 255]),
      ((70, 100), [106, 117.4, 128, 255]),
      ((200, 128), [174.5, 128, 128, 255]),
      ((100, 100), [133, 133, 128, 255]),
    ],
  ),
  (
    EffectKind.bulge,
    {'bulgeWidth': 80, 'bulgeDown': 80, 'taperRadius': 30},
    null,
    0.1,
    [
      ((140, 128), [135.7, 128, 128, 255]),
      ((128, 73), [128, 83.7, 128, 255]),
      ((178, 158), [170.2, 153.3, 128, 255]),
      ((70, 100), [74.7, 102.3, 128, 255]),
      ((198, 128), [196.1, 128, 128, 255]),
      ((128, 203), [128, 202.7, 128, 255]),
    ],
  ),
];

/// The same on a layer twice as wide as high, 512 by 256, its centre in the
/// middle of that — of its left half, where the picture lies here: what goes
/// by a paper's size.
const _drawnWide = <_Drawn>[
  (EffectKind.twirl, {'twirlAngle': 90}, null, 0.1, [
    ((180, 170), [219.08, 206.62, 128, 255]),
    ((140, 90), [134.69, 114.43, 128, 255]),
    ((200, 60), [171.08, 104.46, 128, 255]),
    ((150, 128), [157.2, 166.51, 128, 255]),
    ((120, 128), [120.51, 139.94, 128, 255]),
    ((240, 20), [205.19, 31.3, 128, 255]),
    ((30, 40), [30, 40, 128, 255]),
  ]),
  (
    EffectKind.bulge,
    {'bulgeWidth': 90, 'bulgeDown': 40, 'taperRadius': 30},
    null,
    0.1,
    [
      ((200, 128), [213.9, 128, 128, 255]),
      ((230, 110), [237.28, 115.05, 128, 255]),
      ((190, 140), [197.14, 138.7, 128, 255]),
      ((250, 100), [251.19, 105.55, 128, 255]),
      ((172, 128), [172.51, 128, 128, 255]),
      ((100, 60), [100, 60, 128, 255]),
    ],
  ),
];

/// The effects that read a pixel from another place, laid by the engine
/// beside After Effects' own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 256;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  const tile = 128;
  final where = BitmapSurface(
    canvasSize: const CanvasSize(width: side, height: side),
    tileSize: tile,
    tiles: {
      for (final (left, top) in const [(0, 0), (1, 0), (0, 1), (1, 1)])
        TileCoord(x: left, y: top): BitmapTile(
          size: tile,
          pixels: Uint8List.fromList([
            for (var y = top * tile; y < (top + 1) * tile; y += 1)
              for (var x = left * tile; x < (left + 1) * tile; x += 1)
                ...[x, y, 128, 255],
          ]),
        ),
    },
  );

  Future<void> movesAs(_Drawn case_, {Rect? paper}) async {
    final (kind, lanes, centre, off, drawn) = case_;
    final point = kind.parameters
        .singleWhere((spec) => spec.unit == EffectParameterUnit.point)
        .id;
    final effect = fx(
      kind,
      lanes,
      points: {
        point: switch (centre) {
          (final x, final y) => CanvasPoint(x: x, y: y),
          null => null,
        },
      },
    );
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      where,
      [effect],
      paper: paper,
    );
    for (final ((x, y), read) in drawn) {
      final at = (y * side + x) * 4;
      final out = laid.sublist(at, at + 4);
      // Half a byte is the picture's own, a pixel a byte.
      for (var channel = 0; channel < 4; channel += 1) {
        expect(
          out[channel],
          closeTo(read[channel], 0.5 + off),
          reason: 'at ($x, $y): $out',
        );
      }
    }
  }

  for (final each in _drawn) {
    final (kind, lanes, centre, _, _) = each;
    test('${kind.label} $lanes at $centre moves as After Effects moves it',
        () => movesAs(each));
  }
  for (final each in _drawnWide) {
    test('${each.$1.label} ${each.$2} on a wide paper moves as After Effects '
        'moves it', () => movesAs(each, paper: const Rect.fromLTWH(0, 0, 512, 256)));
  }
}
