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

/// 🚨fx Glow as its lanes say it: from the values After Effects was given,
/// the pixels After Effects made (a-glow-joins-the-fx-list, 2026-12-23).
/// What the engine makes of its words is pinned there
/// (kernels/chain/glow_tests.rs); this is that the lanes come to those
/// words, and the three ops to one effect.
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

  // Even fields 32 pixels wide, as After Effects' sheet has them: a blur of
  // a radius of 4 leaves their middles as they are.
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

  List<int> even(int value) => [value, value, value];

  const inAB = {
    'glowColors': 1.0,
    'glowColorA': 0xFFCC4D33 + 0.0,
    'glowColorB': 0xFF3366E6 + 0.0,
    'compositeOriginal': 2.0,
  };

  // What After Effects 2027 made of each field, in bytes.
  final asAfterEffectsHasIt = <String, (Map<String, double>, List<List<int>>)>{
    'as it is added': (
      {},
      [
        even(66),
        even(99),
        even(236),
        even(255),
        [0, 85, 255],
        [85, 255, 255],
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
        [0, 85, 255],
        [85, 170, 255],
        [255, 0, 255],
      ],
    ),
    'at an intensity of a quarter': (
      {'glowThreshold': 30, 'glowIntensity': 0.25},
      [
        even(77),
        even(163),
        even(212),
        even(255),
        [0, 134, 255],
        [134, 234, 255],
        [255, 0, 255],
      ],
    ),
    'at an intensity of four': (
      {'glowThreshold': 30, 'glowIntensity': 4},
      [
        even(241),
        even(255),
        even(255),
        even(255),
        [0, 255, 255],
        even(255),
        [255, 0, 255],
      ],
    ),
    'multiplied': (
      {'glowThreshold': 30, 'glowOperation': 3},
      [
        even(11),
        even(99),
        even(148),
        even(206),
        [0, 65, 255],
        [65, 170, 255],
        [255, 0, 255],
      ],
    ),
    'by no operation': (
      {'glowThreshold': 30, 'glowOperation': 0},
      [
        even(44),
        even(255),
        even(255),
        even(255),
        [0, 195, 255],
        [195, 255, 255],
        [255, 0, 255],
      ],
    ),
    'in two colours, from the first': (
      {...inAB, 'glowThreshold': 0, 'colorLooping': 0},
      [
        [255, 143, 117],
        [255, 176, 150],
        [255, 225, 199],
        even(255),
        [203, 162, 255],
        [255, 247, 255],
        [255, 77, 255],
      ],
    ),
    'in two colours, back from the second': (
      {...inAB, 'glowThreshold': 0, 'colorLooping': 1},
      [
        [117, 167, 255],
        [150, 200, 255],
        [199, 249, 255],
        even(255),
        [51, 186, 255],
        [136, 255, 255],
        [255, 101, 255],
      ],
    ),
    'in two colours, fading': (
      {...inAB, 'colorLooping': 0},
      [
        even(66),
        even(99),
        [183, 180, 206],
        even(255),
        [0, 85, 255],
        [157, 218, 255],
        [255, 0, 255],
      ],
    ),
  };

  void isWithin(int by, List<int> got, List<int> want, String said) {
    for (final (c, channel) in got.indexed) {
      expect(
        (channel - want[c]).abs(),
        lessThanOrEqualTo(by),
        reason: '$said: $got, not $want',
      );
    }
  }

  for (final MapEntry(key: name, value: (set, wanted))
      in asAfterEffectsHasIt.entries) {
    test('$name: each field as After Effects has it, blurred or not',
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

  // Twice round, and the phase with it: half way between the two.
  test('two loops a quarter of a turn on stand half a turn on', () async {
    final at = await glowing(sheet, {
      ...inAB,
      'glowRadius': 4,
      'glowThreshold': 0,
      'colorLooping': 0,
      'colorLoops': 2,
      'colorPhase': 90,
    });
    isWithin(2, at(16, 16), [191, 155, 207, 255], 'the first field');
    isWithin(2, at(16, 48), [125, 174, 255, 255], 'the fifth');
  });

  // Seven colours, as much of each there, and what After Effects makes of
  // them under a light in two colours, by each word of Glow Operation. A
  // light there is none of has its colour still, which its Hue, Saturation,
  // Color and Luminosity find.
  const halfClear = [
    [255, 255, 255, 64],
    [204, 77, 51, 160],
    [51, 102, 230, 192],
    [64, 64, 64, 224],
    [30, 200, 90, 128],
    [240, 220, 20, 255],
    [140, 90, 170, 192],
  ];
  const byOperation = {
    'Normal': [
      [209, 217, 244, 85],
      [188, 80, 70, 189],
      [61, 100, 218, 223],
      [64, 64, 64, 224],
      [42, 179, 109, 160],
      [240, 220, 20, 255],
      [146, 88, 153, 242],
    ],
    'Add': [
      [214, 225, 255, 85],
      [213, 104, 115, 189],
      [114, 138, 255, 223],
      [64, 64, 64, 224],
      [60, 198, 146, 160],
      [255, 255, 71, 255],
      [254, 140, 208, 242],
    ],
    'Multiply': [
      [193, 204, 240, 85],
      [155, 67, 66, 189],
      [50, 72, 174, 223],
      [64, 64, 64, 224],
      [38, 154, 104, 160],
      [191, 66, 4, 255],
      [118, 50, 83, 242],
    ],
    'Screen': [
      [209, 217, 244, 85],
      [193, 97, 106, 189],
      [104, 123, 223, 223],
      [64, 64, 64, 224],
      [58, 183, 133, 160],
      [252, 231, 67, 255],
      [195, 122, 171, 242],
    ],
    'Overlay': [
      [199, 212, 244, 85],
      [175, 74, 90, 189],
      [61, 87, 219, 223],
      [64, 64, 64, 224],
      [40, 169, 124, 160],
      [249, 133, 8, 255],
      [171, 68, 120, 242],
    ],
    'Soft Light': [
      [198, 209, 242, 85],
      [169, 78, 94, 189],
      [77, 90, 196, 223],
      [64, 64, 64, 224],
      [45, 165, 125, 160],
      [225, 123, 17, 255],
      [168, 73, 114, 242],
    ],
    'Hard Light': [
      [209, 217, 244, 85],
      [184, 74, 75, 189],
      [61, 87, 219, 223],
      [64, 64, 64, 224],
      [40, 176, 117, 160],
      [249, 206, 8, 255],
      [171, 68, 136, 242],
    ],
    'Darken': [
      [193, 204, 240, 85],
      [160, 80, 70, 189],
      [61, 95, 180, 223],
      [64, 64, 64, 224],
      [42, 158, 109, 160],
      [203, 77, 20, 255],
      [146, 83, 101, 242],
    ],
    'Lighten': [
      [209, 217, 244, 85],
      [188, 84, 102, 189],
      [93, 100, 218, 223],
      [64, 64, 64, 224],
      [54, 179, 128, 160],
      [240, 220, 51, 255],
      [166, 88, 153, 242],
    ],
    'Difference': [
      [203, 208, 227, 85],
      [162, 64, 89, 189],
      [71, 62, 158, 223],
      [64, 64, 64, 224],
      [48, 160, 110, 160],
      [37, 143, 31, 255],
      [78, 37, 98, 242],
    ],
    'Hue': [
      [93, 101, 129, 85],
      [144, 87, 88, 189],
      [96, 104, 143, 223],
      [101, 101, 101, 224],
      [53, 130, 99, 160],
      [134, 122, 0, 255],
      [145, 82, 154, 242],
    ],
    'Saturation': [
      [93, 101, 129, 85],
      [92, 86, 228, 189],
      [165, 54, 215, 223],
      [101, 101, 101, 224],
      [80, 90, 235, 160],
      [244, 61, 24, 255],
      [166, 84, 90, 242],
    ],
    'Color': [
      [93, 101, 129, 85],
      [181, 73, 63, 189],
      [65, 104, 221, 223],
      [101, 101, 101, 224],
      [18, 151, 84, 160],
      [134, 122, 0, 255],
      [143, 84, 149, 242],
    ],
    'Luminosity': [
      [209, 217, 244, 85],
      [104, 101, 182, 189],
      [121, 85, 137, 223],
      [14, 65, 193, 224],
      [116, 122, 211, 160],
      [255, 183, 169, 255],
      [175, 86, 92, 242],
    ],
    'Color Dodge': [
      [209, 217, 244, 85],
      [201, 95, 113, 189],
      [106, 120, 228, 223],
      [64, 64, 64, 224],
      [56, 190, 142, 160],
      [255, 255, 55, 255],
      [219, 111, 206, 242],
    ],
    'Color Burn': [
      [193, 204, 240, 85],
      [150, 60, 57, 189],
      [40, 57, 175, 223],
      [64, 64, 64, 224],
      [36, 149, 102, 160],
      [200, 49, 0, 255],
      [123, 32, 49, 242],
    ],
    'Exclusion': [
      [203, 208, 227, 85],
      [173, 89, 97, 189],
      [93, 108, 169, 223],
      [64, 64, 64, 224],
      [56, 168, 120, 160],
      [61, 164, 63, 255],
      [136, 103, 135, 242],
    ],
  };
  for (final MapEntry(key: word, value: wanted) in byOperation.entries) {
    test('$word: half-clear colours as After Effects lays them', () async {
      final words = EffectKind.glow.parameterSpec('glowOperation')!.choices;
      final at = await glowing(
        (x, y) {
          final at = y ~/ field * 4 + x ~/ field;
          return at < halfClear.length ? halfClear[at] : [0, 0, 0, 0];
        },
        {
          ...inAB,
          'glowRadius': 0,
          'glowThreshold': 30,
          'colorLooping': 0,
          'glowOperation':
              words.indexWhere((each) => each.label == word) + 0.0,
        },
      );
      for (final (n, want) in wanted.indexed) {
        final got = at(n % 4 * field + 16, n ~/ 4 * field + 16);
        // As much as shows of a colour, three of 255 at most: After
        // Effects reads its colours off a table of 256, and its luma is Rec.
        // 601's where a blend here has the W3C's.
        for (var c = 0; c < 3; c += 1) {
          expect(
            (got[c] * got[3] - want[c] * want[3]).abs() / 255,
            lessThanOrEqualTo(3),
            reason: '${halfClear[n]} is $got, not $want',
          );
        }
        expect((got[3] - want[3]).abs(), lessThanOrEqualTo(1));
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
      // Half way from 148 to 236, and nowhere from 66.
      isWithin(1, at(80, 16), [192, 192, 192, 255], 'at $radius');
      isWithin(0, at(16, 16), [66, 66, 66, 255], 'at $radius');
    }
  });

  // (102, 102, 102) at 100 of 255, all of it past the threshold: white
  // light at that alpha, laid by no operation. The picture over it is
  // 0.156863 + 0.607843 · 0.392157 = 0.395232 at 0.630527, and it over the
  // picture 0.392157 + 0.607843 · 0.156863 = 0.487505.
  test('Composite Original lays the picture over the light, under it or '
      'not at all', () async {
    for (final (word, want) in [
      (0.0, [160, 160, 160, 161]),
      (1.0, [197, 197, 197, 161]),
      (2.0, [255, 255, 255, 100]),
    ]) {
      final at = await glowing((x, y) => [102, 102, 102, 100], {
        'glowRadius': 0,
        'glowThreshold': 0,
        'glowOperation': 0,
        'compositeOriginal': word,
      });
      isWithin(1, at(64, 64), want, 'word $word');
    }
  });

  test('based on the alpha it glows where the picture is, however dark — in '
      'two colours, whatever Glow Colors says', () async {
    const alone = {
      'glowRadius': 0.0,
      'glowOperation': 0.0,
      'compositeOriginal': 2.0,
    };
    List<int> dark(int x, int y) => x < 64 ? [20, 10, 30, 255] : [0, 0, 0, 0];
    final byColour = await glowing(dark, alone);
    expect(byColour(20, 20), [0, 0, 0, 255], reason: 'no channel is bright');
    for (final colors in [0.0, 1.0]) {
      final byAlpha = await glowing(dark, {
        ...alone,
        'glowBasedOn': 0,
        'glowColors': colors,
        'colorLooping': 1,
        'glowColorB': 0xFFCC4D33 + 0.0,
      });
      isWithin(1, byAlpha(20, 20), [204, 77, 51, 255], 'colors $colors');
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
    // A radius of 10 is a sigma of 3.92: nothing is laid past three of it.
    expect(at(from - 8, 64)[3], greaterThan(0));
    expect(at(from - 13, 64), [0, 0, 0, 0]);
  });
}
