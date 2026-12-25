import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// (An effect and its lanes, what some pixels came out as: straight, of 255.)
typedef _Drawn = (
  EffectKind,
  Map<String, double>,
  List<((int, int), List<double>)>,
);

/// What After Effects 2027 drew over [_chart] (검증 2026-12-23, on
/// what-reads-round-a-pixel-joins-the-fx-list), 16 bits a channel: the lanes
/// not named are as they are added.
const _drawn = <_Drawn>[
  (EffectKind.sharpen, {'sharpenAmount': 50}, [
    ((0, 0), [0, 255, 0, 255]),
    ((31, 0), [255, 255, 255, 255]),
    ((0, 77), [255, 137.2, 255, 255]),
    ((20, 33), [14.8, 150.5, 0, 255]),
    ((90, 40), [18, 166, 30, 255]),
    ((16, 168), [255, 137.2, 90.8, 255]),
    ((24, 150), [204, 77, 51, 255]),
    ((80, 187), [130.7, 255, 255, 255]),
    ((109, 143), [130.7, 255, 255, 255]),
    ((60, 210), [53.4, 255, 160.3, 255]),
  ]),
  (EffectKind.findEdges, {}, [
    ((0, 0), [0, 0, 0, 255]),
    ((31, 0), [0, 0, 0, 255]),
    ((0, 77), [229.4, 247, 230.7, 255]),
    ((20, 33), [0, 0, 0, 255]),
    ((90, 40), [211.9, 229.7, 229.7, 255]),
    ((16, 168), [0, 0, 51, 255]),
    ((24, 150), [0, 146.1, 182.9, 255]),
    ((80, 187), [38.6, 0, 0, 128]),
    ((109, 143), [38.6, 0, 0, 128]),
    ((60, 210), [135, 0, 0, 255]),
  ]),
  (EffectKind.findEdges, {'invertEdges': 1}, [
    ((0, 0), [255, 255, 255, 255]),
    ((31, 0), [255, 255, 255, 255]),
    ((0, 77), [25.6, 8, 24.3, 255]),
    ((20, 33), [255, 255, 255, 255]),
    ((90, 40), [43.1, 25.3, 25.3, 255]),
    ((16, 168), [255, 255, 204, 255]),
    ((24, 150), [255, 108.9, 72.1, 255]),
    ((80, 187), [216.4, 255, 255, 128]),
    ((109, 143), [216.4, 255, 255, 128]),
    ((60, 210), [120, 255, 255, 255]),
  ]),
  (EffectKind.findEdges, {'edgesBlend': 25}, [
    ((0, 0), [1.2, 55.7, 16.2, 255]),
    ((31, 0), [55.7, 58.8, 35.2, 255]),
    ((0, 77), [210.5, 204.5, 230.8, 255]),
    ((20, 33), [16, 28.2, 8.5, 255]),
    ((90, 40), [163.4, 213.8, 179.8, 255]),
    ((16, 168), [51, 19.2, 51, 255]),
    ((24, 150), [51, 128.8, 149.9, 255]),
    ((80, 187), [41.7, 25.5, 57.5, 128]),
    ((109, 143), [41.7, 25.5, 57.5, 128]),
    ((60, 210), [108.8, 50, 22.5, 255]),
  ]),
  (EffectKind.emboss, {}, [
    ((0, 0), [255, 25.7, 88.6, 255]),
    ((31, 0), [235.3, 254.9, 178, 255]),
    ((0, 77), [128.2, 126.1, 122.5, 255]),
    ((20, 33), [97.4, 75.7, 61.2, 255]),
    ((90, 40), [131.7, 130.3, 121.8, 255]),
    ((16, 168), [255, 181.9, 163.6, 255]),
    ((24, 150), [127.5, 127.5, 127.5, 255]),
    ((80, 187), [150.9, 174.3, 233, 128]),
    ((109, 143), [104.1, 80.7, 21.9, 128]),
    ((60, 210), [148.7, 255, 191.1, 255]),
  ]),
  (EffectKind.emboss, {
    'embossDirection': 0,
    'relief': 3,
    'embossContrast': 200,
  }, [
    ((0, 0), [0, 133.5, 67.5, 255]),
    ((31, 0), [191.5, 255, 0, 255]),
    ((0, 77), [103.5, 115.5, 91.5, 255]),
    ((20, 33), [161.5, 29.5, 0, 255]),
    ((90, 40), [103.5, 115.5, 91.5, 255]),
    ((16, 168), [127.5, 127.5, 127.5, 255]),
    ((24, 150), [0, 0, 25.5, 255]),
    ((80, 187), [178.7, 229.9, 255, 128]),
    ((109, 143), [76.3, 25.1, 0, 128]),
    ((60, 210), [127.5, 127.5, 127.5, 255]),
  ]),
  (EffectKind.colorEmboss, {}, [
    ((0, 0), [143.6, 121.2, 26.1, 255]),
    ((31, 0), [255, 255, 191.5, 255]),
    ((0, 77), [154.7, 75.6, 226.1, 255]),
    ((20, 33), [33.9, 61.2, 0, 255]),
    ((90, 40), [22.2, 168.8, 24.3, 255]),
    ((16, 168), [255, 131.5, 87.1, 255]),
    ((24, 150), [204, 77, 51, 255]),
    ((80, 187), [74.4, 148.8, 255, 128]),
    ((109, 143), [27.6, 55.2, 124.4, 128]),
    ((60, 210), [51.2, 255, 153.6, 255]),
  ]),
  (EffectKind.fastBoxBlur, {'blurRadius': 2.5, 'iterations': 1}, [
    ((0, 0), [152, 132.6, 105.6, 86.8]),
    ((31, 0), [145.9, 141.4, 126.1, 148.8]),
    ((0, 77), [160.4, 77, 229.7, 148.8]),
    ((20, 33), [106.9, 131.6, 135.8, 255]),
    ((90, 40), [23.3, 166.2, 30, 255]),
    ((16, 168), [204, 77, 51, 148.8]),
    ((24, 150), [204, 77, 51, 171.8]),
    ((80, 187), [51, 101.9, 230, 43.6]),
    ((109, 143), [51, 101.9, 230, 43.6]),
    ((60, 210), [30, 200, 90, 127.5]),
  ]),
  (EffectKind.fastBoxBlur, {'blurRadius': 5}, [
    ((0, 0), [132.4, 130, 121.8, 72.8]),
    ((31, 0), [126.9, 126.1, 126.2, 136.2]),
    ((0, 77), [174.7, 77.4, 215.6, 136.2]),
    ((20, 33), [123.8, 129.6, 132.5, 255]),
    ((90, 40), [87.8, 166.7, 40, 255]),
    ((16, 168), [204, 77, 51, 129.8]),
    ((24, 150), [204, 77, 51, 130.7]),
    ((80, 187), [50.9, 102, 229.9, 36.5]),
    ((109, 143), [50.9, 102, 229.9, 36.5]),
    ((60, 210), [29.9, 200, 89.9, 45]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 0,
    'minimaxRadius': 3,
  }, [
    ((1, 2), [0, 0, 0, 255]),
    ((20, 33), [4, 3, 0, 255]),
    ((147, 22), [96, 128, 160, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [0, 0, 0, 255]),
    ((82, 190), [0, 0, 0, 0]),
    ((42, 206), [0, 0, 0, 0]),
    ((255, 160), [0, 0, 0, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 1,
    'minimaxRadius': 2.5,
  }, [
    ((1, 2), [247, 246, 254, 255]),
    ((20, 33), [254, 253, 255, 255]),
    ((147, 22), [255, 255, 255, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [204, 77, 51, 255]),
    ((82, 190), [0, 0, 0, 0]),
    ((42, 206), [0, 0, 0, 0]),
    ((255, 160), [255, 255, 255, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 2,
    'minimaxRadius': 3,
  }, [
    ((1, 2), [0, 3, 16, 255]),
    ((20, 33), [7, 8, 16, 255]),
    ((147, 22), [96, 128, 160, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [204, 77, 51, 255]),
    ((82, 190), [0, 0, 0, 0]),
    ((42, 206), [0, 0, 0, 0]),
    ((255, 160), [255, 255, 255, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 3,
    'minimaxRadius': 3,
  }, [
    ((1, 2), [232, 233, 217, 255]),
    ((20, 33), [238, 248, 253, 255]),
    ((147, 22), [96, 128, 160, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [204, 77, 51, 255]),
    ((82, 190), [0, 0, 0, 0]),
    ((42, 206), [0, 0, 0, 0]),
    ((255, 160), [255, 255, 255, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 1,
    'minimaxRadius': 3,
    'minimaxChannel': 1,
  }, [
    ((1, 2), [247, 246, 254, 255]),
    ((20, 33), [254, 253, 255, 255]),
    ((147, 22), [255, 255, 255, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [204, 77, 51, 255]),
    ((82, 190), [51, 102, 230, 128]),
    ((42, 206), [30, 200, 90, 255]),
    ((255, 160), [255, 255, 255, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 1,
    'minimaxRadius': 3,
    'minimaxChannel': 3,
  }, [
    ((1, 2), [157, 246, 62, 255]),
    ((20, 33), [64, 253, 34, 255]),
    ((147, 22), [96, 255, 160, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [204, 77, 51, 255]),
    ((82, 190), [0, 0, 0, 0]),
    ((42, 206), [0, 0, 0, 0]),
    ((255, 160), [255, 255, 255, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 1,
    'minimaxRadius': 3,
    'minimaxChannel': 5,
  }, [
    ((1, 2), [157, 107, 62, 255]),
    ((20, 33), [64, 113, 34, 255]),
    ((147, 22), [96, 128, 160, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [204, 77, 51, 255]),
    ((82, 190), [0, 0, 0, 128]),
    ((42, 206), [0, 0, 0, 255]),
    ((255, 160), [255, 255, 255, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 1,
    'minimaxRadius': 3,
    'minimaxDirection': 1,
  }, [
    ((1, 2), [177, 169, 187, 255]),
    ((20, 33), [221, 213, 255, 255]),
    ((147, 22), [96, 128, 160, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [204, 77, 51, 255]),
    ((82, 190), [0, 0, 0, 0]),
    ((42, 206), [0, 0, 0, 0]),
    ((255, 160), [255, 255, 255, 254]),
  ]),
  (EffectKind.minimax, {
    'minimaxOperation': 0,
    'minimaxRadius': 3,
    'minimaxChannel': 1,
    'dontShrinkEdges': 1,
  }, [
    ((1, 2), [0, 3, 3, 255]),
    ((20, 33), [4, 3, 0, 255]),
    ((147, 22), [96, 128, 160, 255]),
    ((17, 150), [0, 0, 0, 0]),
    ((57, 186), [0, 0, 0, 0]),
    ((82, 190), [0, 0, 0, 0]),
    ((42, 206), [0, 0, 0, 0]),
    ((255, 160), [255, 255, 255, 248]),
  ]),
  (EffectKind.mosaic, {}, [
    ((12, 12), [123.2, 123.2, 129.3, 255]),
    ((20, 60), [152.4, 98.1, 163.6, 255]),
    ((150, 20), [96.2, 128.2, 160.1, 255]),
    ((40, 170), [204, 77, 51, 255]),
    ((100, 160), [51, 102, 230, 112]),
    ((200, 165), [255, 255, 255, 127]),
  ]),
  (EffectKind.mosaic, {'sharpColors': 1}, [
    ((12, 12), [219, 200, 10, 255]),
    ((20, 60), [21, 85, 203, 255]),
    ((150, 20), [96, 128, 160, 255]),
    ((40, 170), [204, 77, 51, 255]),
    ((100, 160), [51, 102, 230, 128]),
    ((200, 165), [255, 255, 255, 152]),
  ]),
  (EffectKind.mosaic, {'horizontalBlocks': 7, 'verticalBlocks': 16}, [
    ((12, 12), [123.8, 126.1, 127.9, 255]),
    ((20, 60), [128.9, 124.8, 132.7, 255]),
    ((150, 20), [96.3, 128.2, 160.2, 255]),
    ((40, 170), [204, 77, 51, 196.9]),
    ((100, 160), [51, 102, 230, 104]),
    ((200, 165), [255, 255, 255, 145.3]),
  ]),
];

/// The chart it drew them over, 256 square: noise and ramps in its first
/// quarter, single pixels and two lines on a flat colour beside it, and
/// under them shapes on nothing — a disc, a half-clear box, lines — and two
/// colours as opaque as they lie far across.
List<int> _chart(int x, int y) {
  int noise(int of) {
    var h = (y * 256 + x) * 3 + of + 1;
    h = (h ^ (h >> 15)) * 0x2c1b3c6d & 0xffffffff;
    h = (h ^ (h >> 12)) * 0x297a2d39 & 0xffffffff;
    return (h ^ (h >> 15)) & 255;
  }

  if (x < 64 && y < 64) {
    return [noise(0), noise(1), noise(2), 255];
  }
  if (x < 128 && y < 128) {
    return [
      (x * 5 + y * 2) & 255,
      (x * x ~/ 64 + y) & 255,
      (y * 3 - x) & 255,
      255,
    ];
  }
  if (y < 128) {
    return _marked(x - 128, y);
  }
  final v = y - 128;
  if (x >= 128) {
    return [...v < 64 ? const [255, 255, 255] : _brick, (x - 128) * 2];
  }
  if ((x - 40) * (x - 40) + (v - 40) * (v - 40) < 25 * 25) {
    return const [..._brick, 255];
  }
  if (x >= 80 && x < 110 && v >= 15 && v < 60) {
    return const [51, 102, 230, 128];
  }
  final lines =
      v > 75 &&
      v < 120 &&
      (x == 20 || x == 40 || x == 41 || x >= 60 && x < 63);
  final dots = v == 100 && x >= 80 && x % 12 == 0;
  return lines || dots ? const [30, 200, 90, 255] : const [0, 0, 0, 0];
}

const _brick = [204, 77, 51];

/// Nine single pixels and two lines on a flat colour.
List<int> _marked(int u, int v) {
  const marks = [
    [255, 255, 255], [0, 0, 0], [255, 0, 0], //
    [96, 255, 160], [96, 128, 0], [200, 200, 40],
    [97, 129, 161], [90, 0, 255], [255, 128, 160],
  ];
  if (u % 40 == 20 && v % 40 == 20 && u < 120 && v < 120) {
    return [...marks[(v ~/ 40) * 3 + u ~/ 40], 255];
  }
  return v >= 122 && v < 124 || u >= 121 && u < 124
      ? const [20, 30, 40, 255]
      : const [96, 128, 160, 255];
}

/// The effects that make a pixel of the ones round it, laid by the engine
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
  BitmapTile chartOf(int left, int top) => BitmapTile(
    size: tile,
    pixels: Uint8List.fromList([
      for (var y = top; y < top + tile; y += 1)
        for (var x = left; x < left + tile; x += 1) ..._chart(x, y),
    ]),
  );
  final chart = BitmapSurface(
    canvasSize: const CanvasSize(width: side, height: side),
    tileSize: tile,
    tiles: {
      for (final (x, y) in const [(0, 0), (1, 0), (0, 1), (1, 1)])
        TileCoord(x: x, y: y): chartOf(x * tile, y * tile),
    },
  );

  for (final (kind, lanes, drawn) in _drawn) {
    test('${kind.label} $lanes comes out as After Effects draws it', () async {
      final laid = await aRowLaidOnTheEngine(composite, letters, chart, [
        fx(kind, lanes),
      ]);
      for (final ((x, y), [r, g, b, a]) in drawn) {
        final at = (y * side + x) * 4;
        final out = laid.sublist(at, at + 4);
        final reason = 'at ($x, $y): $out';
        expect(out[3], closeTo(a, 0.6), reason: reason);
        // A colour is held no finer than its alpha: a byte of a half-clear
        // one is two of its light.
        final within = a == 0 ? 0.0 : 0.6 * 255 / a;
        expect(out[0], closeTo(r, within), reason: reason);
        expect(out[1], closeTo(g, within), reason: reason);
        expect(out[2], closeTo(b, within), reason: reason);
      }
    });
  }
}
