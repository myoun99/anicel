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
        [185, 226, 255],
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

  // Seven colours, as much of each there, and what is made of them under a
  // light in two colours, by each word of Glow Operation: counted in doubles
  // off the W3C's blends (Compositing and Blending Level 1) and Rec. 709's
  // luma. A light there is none of has its colour still, which its Hue,
  // Saturation, Color and Luminosity find.
  // ↩️After Effects' own pixels till 2026-12-26, which the same count comes
  // within 2.5 of by Rec. 601's (card effects-made-our-own-way).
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
      [196, 78, 61, 171],
      [61, 100, 219, 222],
      [64, 64, 64, 224],
      [68, 160, 105, 198],
      [240, 220, 20, 255],
      [141, 89, 162, 231],
    ],
    'Add': [
      [214, 225, 255, 85],
      [203, 89, 83, 171],
      [111, 137, 255, 222],
      [64, 64, 64, 224],
      [116, 192, 151, 198],
      [255, 255, 72, 255],
      [214, 134, 223, 231],
    ],
    'Multiply': [
      [193, 204, 240, 85],
      [180, 73, 60, 171],
      [50, 74, 179, 222],
      [64, 64, 64, 224],
      [62, 113, 89, 198],
      [191, 67, 4, 255],
      [110, 59, 116, 231],
    ],
    'Screen': [
      [209, 217, 244, 85],
      [197, 86, 79, 171],
      [101, 123, 225, 222],
      [64, 64, 64, 224],
      [110, 167, 135, 198],
      [252, 231, 68, 255],
      [174, 118, 182, 231],
    ],
    'Overlay': [
      [199, 212, 244, 85],
      [186, 77, 75, 171],
      [60, 88, 220, 222],
      [64, 64, 64, 224],
      [73, 138, 106, 198],
      [249, 133, 8, 255],
      [149, 75, 157, 231],
    ],
    'Soft Light': [
      [199, 209, 242, 85],
      [185, 78, 75, 171],
      [74, 91, 200, 222],
      [64, 64, 64, 224],
      [88, 133, 113, 198],
      [225, 123, 17, 255],
      [145, 79, 146, 231],
    ],
    'Hard Light': [
      [209, 217, 244, 85],
      [193, 77, 64, 171],
      [60, 88, 220, 222],
      [64, 64, 64, 224],
      [68, 154, 105, 198],
      [249, 206, 8, 255],
      [149, 75, 159, 231],
    ],
    'Darken': [
      [193, 204, 240, 85],
      [181, 78, 61, 171],
      [61, 96, 184, 222],
      [64, 64, 64, 224],
      [68, 120, 105, 198],
      [203, 77, 20, 255],
      [141, 88, 137, 231],
    ],
    'Lighten': [
      [209, 217, 244, 85],
      [196, 81, 78, 171],
      [90, 100, 219, 222],
      [64, 64, 64, 224],
      [105, 160, 119, 198],
      [240, 220, 52, 255],
      [143, 89, 162, 231],
    ],
    'Difference': [
      [203, 208, 227, 85],
      [188, 73, 72, 171],
      [69, 64, 159, 222],
      [64, 64, 64, 224],
      [95, 129, 87, 198],
      [37, 143, 32, 255],
      [72, 45, 100, 231],
    ],
    'Hue': [
      [94, 101, 129, 85],
      [180, 71, 55, 171],
      [95, 104, 146, 222],
      [101, 101, 101, 224],
      [98, 112, 107, 198],
      [134, 122, 0, 255],
      [130, 90, 144, 231],
    ],
    'Saturation': [
      [94, 101, 129, 85],
      [66, 99, 218, 171],
      [155, 60, 222, 222],
      [101, 101, 101, 224],
      [183, 57, 171, 198],
      [244, 61, 24, 255],
      [156, 80, 125, 231],
    ],
    'Color': [
      [94, 101, 129, 85],
      [186, 69, 51, 171],
      [65, 105, 223, 222],
      [101, 101, 101, 224],
      [48, 141, 85, 198],
      [134, 122, 0, 255],
      [136, 84, 157, 231],
    ],
    'Luminosity': [
      [209, 217, 244, 85],
      [78, 109, 220, 171],
      [118, 86, 141, 222],
      [14, 65, 193, 224],
      [155, 107, 150, 198],
      [255, 184, 170, 255],
      [149, 92, 126, 231],
    ],
    'Color Dodge': [
      [209, 217, 244, 85],
      [201, 85, 82, 171],
      [103, 120, 229, 222],
      [64, 64, 64, 224],
      [112, 180, 145, 198],
      [255, 255, 56, 255],
      [199, 112, 205, 231],
    ],
    'Color Burn': [
      [193, 204, 240, 85],
      [176, 70, 59, 171],
      [40, 59, 180, 222],
      [64, 64, 64, 224],
      [57, 104, 72, 198],
      [200, 49, 0, 255],
      [97, 44, 102, 231],
    ],
    'Exclusion': [
      [203, 208, 227, 85],
      [191, 83, 74, 171],
      [91, 108, 171, 222],
      [64, 64, 64, 224],
      [105, 142, 118, 198],
      [61, 164, 64, 255],
      [134, 102, 141, 231],
    ],
  };
  for (final MapEntry(key: word, value: wanted) in byOperation.entries) {
    test('$word: half-clear colours, each as its blend has it', () async {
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
        // As much as shows of a colour.
        for (var c = 0; c < 3; c += 1) {
          expect(
            (got[c] * got[3] - want[c] * want[3]).abs() / 255,
            lessThanOrEqualTo(1.5),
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
