import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';

import '../helpers/a_row_laid_on_the_engine.dart';

/// The straight pixel at a place: red, green, blue and alpha.
typedef _PixelAt = List<int> Function(int x, int y);

/// 🚨fx Glow as its lanes say it: what the heads of the engine's two shaders
/// make of each value a lane is set to, counted in doubles from their
/// formulas (Smith's value and Hermite's ease, sRGB's light, OKLab). What the
/// engine makes of its words is pinned there (kernels/chain/glow_tests.rs);
/// this is that the lanes come to those words, and the three ops to one
/// effect. ↩️After Effects' own pixels till 2026-12-26 (card
/// effects-made-our-own-way).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  ResolvedLayerEffect glow(Map<String, double> set) => ResolvedLayerEffect(
    kind: EffectKind.glow,
    values: [
      for (final spec in EffectKind.glow.specs)
        set[spec.id] ?? spec.defaultValue,
    ],
  );

  /// The straight pixel at each place asked of a tile [picture] paints,
  /// through a glow of [set].
  Future<_PixelAt> glowing(
    _PixelAt picture,
    Map<String, double> set,
  ) async {
    final pixels = Uint8List(side * side * 4);
    for (var y = 0; y < side; y += 1) {
      for (var x = 0; x < side; x += 1) {
        pixels.setAll((y * side + x) * 4, picture(x, y));
      }
    }
    final laid = await aRowLaidOnTheEngine(
      composite,
      letters,
      BitmapSurface(
        canvasSize: const CanvasSize(width: side, height: side),
        tileSize: side,
        tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
      ),
      [glow(set)],
    );
    return (int x, int y) => laid.sublist(
      (y * side + x) * 4,
      (y * side + x) * 4 + 4,
    );
  }

  // Even fields 32 pixels wide: a blur of a radius of 4 leaves their middles
  // as they are.
  const field = side ~/ 4;
  const fields = [
    [66, 66, 66],
    [99, 99, 99],
    [148, 148, 148],
    [206, 206, 206],
    [0, 85, 255],
    [85, 170, 255],
    [255, 0, 255],
  ];
  List<int> sheet(int x, int y) {
    final at = y ~/ field * 4 + x ~/ field;
    return at < fields.length ? [...fields[at], 255] : [0, 0, 0, 0];
  }

  List<double> even(double value) => [value, value, value];

  const inAB = {
    'glowColors': 1.0,
    'glowColorA': 0xFFCC4D33 + 0.0,
    'glowColorB': 0xFF3366E6 + 0.0,
    'compositeOriginal': 2.0,
  };

  // A field shines by its strongest channel past the threshold: 206 of 255
  // is 0.52 of the way from 60 percent to white, which shines 0.529 of its
  // light — 0.617 of white's, and with that 0.944, which shows as 248.6.
  final counted = <String, (Map<String, double>, List<List<double>>)>{
    'as it is added': (
      {},
      [
        even(66),
        even(99),
        even(148),
        even(248.6),
        [0, 118.2, 255],
        [118.2, 231.6, 255],
        [255, 0, 255],
      ],
    ),
    'past a threshold of 90': (
      {'glowThreshold': 90},
      [
        even(66),
        even(99),
        even(148),
        even(206),
        [0, 118.2, 255],
        [118.2, 231.6, 255],
        [255, 0, 255],
      ],
    ),
    'at an intensity of a quarter': (
      {'glowThreshold': 30, 'glowIntensity': 0.25},
      [
        even(66),
        even(99.5),
        even(153.8),
        even(223.7),
        [0, 94.6, 255],
        [94.6, 187.9, 255],
        [255, 0, 255],
      ],
    ),
    'at an intensity of four': (
      {'glowThreshold': 30, 'glowIntensity': 4},
      [
        even(66),
        even(106.8),
        even(202.2),
        even(255),
        [0, 118.2, 255],
        [118.2, 231.6, 255],
        [255, 0, 255],
      ],
    ),
    'multiplied': (
      {'glowThreshold': 30, 'glowOperation': 3},
      [
        even(66),
        even(96.4),
        even(126.1),
        even(173.7),
        [0, 28.3, 255],
        [28.3, 113.3, 255],
        [255, 0, 255],
      ],
    ),
    'in two colours, from the first': (
      {...inAB, 'glowThreshold': 0, 'colorLooping': 0},
      [
        [74.9, 79, 109.7],
        [118.3, 115.6, 142.6],
        [187.6, 165, 176.4],
        [255, 217.9, 215.5],
        [204, 113, 255],
        [217.1, 183.5, 255],
        [255, 77, 255],
      ],
    ),
    'in two colours, from the second': (
      {...inAB, 'glowThreshold': 0, 'colorLooping': 1},
      [
        [102.2, 75.7, 75.9],
        [135.7, 113.5, 120.9],
        [172.7, 166.8, 195],
        [214.8, 223.8, 255],
        [51, 130.1, 255],
        [98.7, 193.3, 255],
        [255, 102, 255],
      ],
    ),
    'in two colours, there and back': (
      {...inAB, 'colorLooping': 2},
      [
        even(66),
        even(99),
        even(148),
        [210.1, 216.5, 254.9],
        [204, 113, 255],
        [217.1, 183.5, 255],
        [255, 77, 255],
      ],
    ),
    'in two colours, twice and from a quarter of a turn before': (
      {
        ...inAB,
        'glowThreshold': 0,
        'colorLooping': 0,
        'colorLoops': 2,
        'colorPhase': 90,
      },
      [
        [91.4, 78.2, 87.3],
        [150.2, 109.6, 106.9],
        [179.3, 166.2, 186.2],
        [212.9, 223.5, 255],
        [101.3, 133.4, 255],
        [129.6, 195.2, 255],
        [255, 106.3, 255],
      ],
    ),
    'in two colours, even a quarter of the way along': (
      {
        ...inAB,
        'glowThreshold': 0,
        'colorLooping': 0,
        'glowMidpoint': 25,
      },
      [
        [73, 78.8, 112.9],
        [112.9, 115.6, 150.6],
        [174.6, 166.7, 192.3],
        [255, 219.8, 221.2],
        [204, 113, 255],
        [217.1, 183.5, 255],
        [255, 77, 255],
      ],
    ),
  };

  void isWithin(double by, List<int> got, List<num> want, String said) {
    for (final (c, channel) in got.indexed) {
      expect(
        (channel - want[c]).abs(),
        lessThanOrEqualTo(by),
        reason: '$said: $got, not $want',
      );
    }
  }

  for (final MapEntry(key: name, value: (set, wanted))
      in counted.entries) {
    test('$name: each field as its formula has it, blurred or not',
        () async {
      for (final radius in [4.0, 0.0]) {
        final at = await glowing(sheet, {...set, 'glowRadius': radius});
        for (final (n, want) in wanted.indexed) {
          isWithin(
            1,
            at(n % 4 * field + 16, n ~/ 4 * field + 16),
            [...want, 255],
            'field $n at a radius of $radius',
          );
        }
      }
    });
  }

  test('at a share of its opacity it is laid over what the effect was '
      'handed, not over what its ops made between', () async {
    for (final radius in [4.0, 0.0]) {
      final at = await glowing(sheet, {
        'glowRadius': radius,
        'effectOpacity': 50,
      });
      // Half way from 206 to 248.6, and nowhere from 66.
      isWithin(1, at(112, 16), [227.3, 227.3, 227.3, 255], 'at $radius');
      isWithin(0, at(16, 16), [66, 66, 66, 255], 'at $radius');
    }
  });

  // 102 is 0.4 of the way from black, which shines 0.352 of the pixel's 100
  // of 255: 0.138, and thrice that 0.4141, of the one colour. The picture's
  // red over it is 0.4 · 0.3922 + 0.8 · 0.4141 · 0.6078 = 0.3582 at 0.6439,
  // and it over the picture 0.8 · 0.4141 + 0.4 · 0.3922 · 0.5859 = 0.4232.
  test('Composite Original lays the picture over the light, under it or '
      'not at all', () async {
    for (final (word, want) in [
      (0.0, [141.9, 92.2, 82.1, 164.2]),
      (1.0, [167.6, 85.9, 69.2, 164.2]),
      (2.0, [204, 77, 51, 105.6]),
    ]) {
      final at = await glowing((x, y) => [102, 102, 102, 100], {
        ...inAB,
        'glowColorB': inAB['glowColorA']!,
        'glowRadius': 0,
        'glowThreshold': 0,
        'glowIntensity': 3,
        'glowOperation': 0,
        'compositeOriginal': word,
      });
      isWithin(1, at(64, 64), want, 'word $word');
    }
  });

  test('based on the alpha it glows where the picture is, however dark, in '
      'the colours Glow Colors says', () async {
    const alone = {
      'glowRadius': 0.0,
      'glowOperation': 0.0,
      'compositeOriginal': 2.0,
    };
    List<int> dark(int x, int y) => x < 64 ? [20, 10, 30, 255] : [0, 0, 0, 0];
    final byColour = await glowing(dark, alone);
    expect(byColour(20, 20), [0, 0, 0, 0], reason: 'no channel is bright');
    for (final (colors, shines) in const [
      (0.0, [20, 10, 30, 255]),
      (1.0, [204, 77, 51, 255]),
    ]) {
      final byAlpha = await glowing(dark, {
        ...alone,
        'glowBasedOn': 0,
        'glowColors': colors,
        'colorLooping': 1,
        'glowColorB': 0xFFCC4D33 + 0.0,
      });
      isWithin(1, byAlpha(20, 20), shines, 'colors $colors');
      expect(byAlpha(100, 20), [0, 0, 0, 0]);
    }
  });

  test('Glow Dimensions says which way the light goes, and it fades out as '
      'far as its radius says', () async {
    const from = 60;
    const to = 68;
    List<int> dot(int x, int y) =>
        x >= from && x < to && y >= from && y < to
        ? [255, 255, 255, 255]
        : [0, 0, 0, 0];
    for (final (word, across, down) in [
      (0.0, true, true),
      (1.0, true, false),
      (2.0, false, true),
    ]) {
      final at = await glowing(dot, {'glowDimensions': word});
      expect(at(from - 4, 64)[3] > 0, across, reason: 'word $word');
      expect(at(64, from - 4)[3] > 0, down, reason: 'word $word');
    }
    final at = await glowing(dot, const {});
    // Nothing is laid past the ten pixels of its radius.
    expect(at(from - 8, 64)[3], greaterThan(0));
    expect(at(from - 13, 64), [0, 0, 0, 0]);
  });
}
