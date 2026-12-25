import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;
import 'package:anicel/src/services/effect_operation.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// Pixels of 255, premultiplied: red, green, blue and alpha.
typedef _Made = Map<EffectOperation, List<List<int>>>;

/// What After Effects 2027 made of [_fading] by each Blending Mode of its
/// Circle, 204, 77 and 51 at 60 per cent all over it (검증/메인PC
/// 2026-12-26, on a-pattern-laid-by-a-blend-stays-within-the-drawing), at
/// [_places].
const _circle = <EffectOperation, List<List<int>>>{
  EffectOperation.normal: [
    [122, 46, 31, 152], [141, 52, 34, 176], [131, 79, 75, 204],
    [149, 72, 56, 204], [194, 118, 49, 233], [129, 53, 37, 233], [159, 127, 67, 255],
  ],
  EffectOperation.add: [
    [0, 0, 0, 0], [57, 20, 14, 59], [90, 80, 89, 128],
    [117, 70, 60, 128], [201, 195, 67, 200], [119, 54, 40, 200], [213, 247, 121, 255],
  ],
  EffectOperation.multiply: [
    [0, 0, 0, 0], [46, 14, 9, 59], [49, 44, 45, 128],
    [74, 38, 30, 128], [159, 98, 26, 199], [35, 16, 13, 200], [79, 116, 47, 255],
  ],
  EffectOperation.screen: [
    [0, 0, 0, 0], [50, 20, 13, 59], [84, 71, 80, 128],
    [98, 62, 55, 127], [186, 167, 62, 200], [113, 51, 39, 200], [170, 211, 110, 255],
  ],
  EffectOperation.overlay: [
    [0, 0, 0, 0], [50, 16, 10, 59], [55, 58, 76, 128],
    [94, 45, 35, 127], [185, 161, 31, 200], [41, 19, 13, 200], [122, 188, 58, 255],
  ],
  EffectOperation.softLight: [
    [0, 0, 0, 0], [48, 16, 10, 59], [57, 60, 76, 127],
    [84, 50, 43, 128], [181, 161, 35, 200], [47, 20, 16, 200], [112, 191, 69, 255],
  ],
  EffectOperation.hardLight: [
    [0, 0, 0, 0], [50, 16, 10, 59], [76, 53, 54, 128],
    [94, 45, 35, 128], [185, 128, 31, 200], [93, 19, 13, 200], [150, 154, 58, 255],
  ],
  EffectOperation.darken: [
    [0, 0, 0, 0], [48, 17, 11, 59], [50, 49, 47, 127],
    [78, 45, 35, 128], [167, 102, 43, 200], [36, 22, 20, 200], [90, 127, 67, 255],
  ],
  EffectOperation.lighten: [
    [0, 0, 0, 0], [48, 18, 12, 60], [82, 65, 80, 127],
    [93, 55, 50, 128], [177, 164, 46, 200], [111, 46, 33, 200], [159, 201, 90, 255],
  ],
  EffectOperation.difference: [
    [0, 0, 0, 0], [25, 11, 8, 59], [65, 22, 50, 128],
    [37, 12, 21, 128], [50, 116, 14, 200], [91, 26, 13, 200], [32, 155, 59, 255],
  ],
  EffectOperation.hue: [
    [0, 0, 0, 0], [47, 17, 11, 59], [69, 59, 62, 127],
    [79, 55, 50, 128], [192, 148, 94, 200], [37, 22, 20, 200], [170, 159, 103, 255],
  ],
  EffectOperation.saturation: [
    [0, 0, 0, 0], [48, 17, 12, 59], [39, 68, 97, 128],
    [96, 48, 39, 128], [178, 163, 53, 200], [53, 16, 8, 200], [75, 212, 75, 255],
  ],
  EffectOperation.color: [
    [0, 0, 0, 0], [47, 17, 11, 59], [86, 53, 51, 128],
    [96, 48, 39, 127], [192, 148, 94, 200], [54, 16, 8, 200], [185, 153, 92, 255],
  ],
  EffectOperation.luminosity: [
    [0, 0, 0, 0], [48, 17, 12, 59], [47, 61, 76, 127],
    [76, 52, 47, 128], [135, 122, 19, 200], [73, 59, 56, 200], [64, 175, 64, 255],
  ],
  EffectOperation.colorDodge: [
    [0, 0, 0, 0], [31, 6, 3, 60], [24, 62, 79, 128],
    [78, 49, 46, 127], [201, 190, 46, 200], [27, 17, 16, 199], [174, 245, 102, 255],
  ],
  EffectOperation.colorBurn: [
    [0, 0, 0, 0], [55, 33, 27, 59], [51, 76, 106, 127],
    [82, 59, 51, 128], [180, 171, 0, 200], [20, 0, 0, 200], [67, 161, 0, 255],
  ],
  EffectOperation.exclusion: [
    [0, 0, 0, 0], [42, 19, 12, 60], [78, 61, 72, 128],
    [79, 55, 50, 128], [112, 139, 57, 200], [106, 48, 37, 200], [126, 175, 99, 255],
  ],
};

/// And of its 4-Color Gradient, that colour at all four places.
const _four = <EffectOperation, List<List<int>>>{
  EffectOperation.normal: [
    [0, 0, 0, 0], [69, 23, 15, 87], [76, 80, 93, 166],
    [107, 68, 60, 166], [192, 132, 49, 226], [105, 45, 32, 226], [159, 127, 67, 255],
  ],
  EffectOperation.add: [
    [0, 0, 0, 0], [76, 25, 17, 87], [82, 104, 126, 166],
    [126, 88, 80, 166], [227, 218, 71, 226], [112, 52, 40, 226], [213, 247, 121, 255],
  ],
  EffectOperation.multiply: [
    [0, 0, 0, 0], [68, 21, 14, 87], [50, 75, 92, 166],
    [91, 63, 57, 166], [185, 129, 35, 225], [35, 18, 15, 225], [79, 117, 47, 255],
  ],
  EffectOperation.screen: [
    [0, 0, 0, 0], [71, 24, 16, 86], [77, 97, 120, 166],
    [111, 82, 76, 166], [209, 192, 67, 226], [106, 50, 38, 226], [170, 211, 110, 255],
  ],
  EffectOperation.overlay: [
    [0, 0, 0, 0], [70, 22, 14, 87], [55, 86, 115, 165],
    [107, 68, 61, 165], [207, 185, 39, 225], [41, 21, 16, 226], [123, 188, 58, 255],
  ],
  EffectOperation.softLight: [
    [0, 0, 0, 0], [70, 22, 14, 87], [56, 89, 116, 166],
    [100, 72, 66, 166], [205, 186, 42, 226], [46, 21, 17, 226], [113, 191, 69, 255],
  ],
  EffectOperation.hardLight: [
    [0, 0, 0, 0], [70, 22, 14, 87], [70, 83, 98, 166],
    [107, 68, 60, 165], [207, 155, 39, 226], [89, 21, 16, 226], [150, 153, 58, 255],
  ],
  EffectOperation.darken: [
    [0, 0, 0, 0], [69, 23, 15, 87], [51, 80, 93, 166],
    [95, 68, 60, 166], [192, 132, 49, 225], [37, 24, 21, 226], [90, 127, 67, 255],
  ],
  EffectOperation.lighten: [
    [0, 0, 0, 0], [69, 23, 15, 87], [76, 92, 119, 166],
    [107, 76, 72, 166], [202, 189, 52, 226], [105, 45, 32, 226], [159, 201, 90, 255],
  ],
  EffectOperation.difference: [
    [0, 0, 0, 0], [18, 3, 2, 87], [42, 57, 95, 166],
    [3, 41, 49, 166], [85, 145, 23, 226], [81, 21, 8, 226], [32, 154, 60, 255],
  ],
  EffectOperation.hue: [
    [0, 0, 0, 0], [69, 23, 15, 87], [73, 85, 100, 166],
    [95, 76, 72, 166], [214, 175, 96, 226], [37, 24, 21, 226], [169, 158, 103, 255],
  ],
  EffectOperation.saturation: [
    [0, 0, 0, 0], [69, 23, 15, 87], [46, 94, 124, 166],
    [109, 71, 63, 166], [201, 188, 58, 225], [51, 18, 11, 226], [75, 212, 75, 255],
  ],
  EffectOperation.color: [
    [0, 0, 0, 0], [69, 23, 15, 87], [79, 82, 96, 165],
    [109, 71, 63, 166], [214, 175, 96, 226], [51, 18, 11, 226], [185, 152, 92, 255],
  ],
  EffectOperation.luminosity: [
    [0, 0, 0, 0], [70, 23, 15, 87], [48, 89, 116, 166],
    [93, 74, 70, 166], [163, 151, 28, 225], [71, 58, 55, 226], [65, 175, 65, 255],
  ],
  EffectOperation.colorDodge: [
    [0, 0, 0, 0], [53, 15, 10, 87], [27, 89, 118, 166],
    [85, 71, 69, 166], [227, 211, 52, 226], [25, 18, 17, 225], [174, 245, 103, 255],
  ],
  EffectOperation.colorBurn: [
    [0, 0, 0, 0], [74, 37, 31, 87], [52, 106, 144, 166],
    [99, 86, 83, 166], [205, 197, 0, 225], [22, 0, 0, 226], [68, 161, 0, 255],
  ],
  EffectOperation.exclusion: [
    [0, 0, 0, 0], [65, 24, 16, 87], [72, 89, 113, 166],
    [95, 76, 72, 166], [141, 166, 62, 226], [100, 48, 37, 226], [126, 174, 99, 255],
  ],
};

/// And of its Magnify as it is added, at [_inTheLens]: a grey over a blue.
const _lens = <EffectOperation, List<List<int>>>{
  EffectOperation.normal: [[62, 89, 102, 163], [96, 126, 141, 235]],
  EffectOperation.add: [[69, 114, 137, 162], [116, 206, 234, 234]],
  EffectOperation.multiply: [[45, 81, 99, 163], [41, 101, 132, 234]],
  EffectOperation.screen: [[65, 101, 119, 162], [107, 167, 197, 234]],
  EffectOperation.overlay: [[49, 94, 117, 162], [52, 143, 188, 234]],
  EffectOperation.softLight: [[49, 94, 117, 162], [52, 142, 188, 234]],
  EffectOperation.hardLight: [[49, 94, 117, 162], [52, 143, 188, 234]],
  EffectOperation.darken: [[49, 89, 103, 162], [52, 125, 142, 234]],
  EffectOperation.lighten: [[64, 94, 117, 162], [97, 142, 188, 234]],
  EffectOperation.difference: [[39, 6, 29, 163], [56, 34, 80, 234]],
  EffectOperation.hue: [[64, 90, 103, 163], [98, 128, 143, 234]],
  EffectOperation.saturation: [[64, 90, 103, 163], [98, 128, 143, 234]],
  EffectOperation.color: [[64, 90, 103, 163], [98, 128, 143, 234]],
  EffectOperation.luminosity: [[49, 94, 116, 163], [50, 141, 186, 234]],
  EffectOperation.colorDodge: [[19, 76, 105, 162], [45, 181, 234, 234]],
  EffectOperation.colorBurn: [[61, 118, 147, 163], [0, 126, 195, 234]],
  EffectOperation.exclusion: [[62, 89, 101, 162], [97, 125, 142, 234]],
};

/// How far across, and which of the eight colours.
const _places = [(0, 0), (60, 0), (128, 1), (128, 2), (200, 3), (200, 4), (255, 6)];

const _inTheLens = [(96, 56), (192, 56)];

/// Eight colours down, each as opaque as it lies far across.
List<int> _fading(int x, int y) => [
  ...const [
    [200, 60, 40], [40, 160, 220], [128, 128, 128], [230, 230, 60], //
    [20, 20, 20], [250, 250, 250], [90, 200, 90], [150, 40, 190],
  ][y ~/ 32],
  x,
];

/// An effect that lays what it makes by a Blending Mode of its own, laid by
/// the engine beside After Effects' own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late final picture = aPictureOfFourTiles(_fading);
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  void draws(
    EffectKind kind,
    Map<String, double> lanes, {
    required String blend,
    required _Made made,
    required List<(int, int)> at,
  }) {
    for (final MapEntry(key: operation, value: pixels) in made.entries) {
      test('${kind.label} by ${operation.name} is as After Effects draws it, '
          'how clear it is too', () async {
        final effect = fx(kind, {...lanes, blend: operation.index.toDouble()});
        final out = await aRowLaidOnTheEngine(composite, letters, picture, [
          effect,
        ]);
        for (final (index, (x, y)) in at.indexed) {
          final told = pixels[index];
          final first = (y * fourTilesSide + x) * 4;
          final [r, g, b, a] = out.sublist(first, first + 4);
          final reason = '($x, $y): $r $g $b $a for $told';
          // Bytes all, and an alpha read off two pictures of them.
          expect(a, closeTo(told[3], 2.1), reason: reason);
          for (final (channel, value) in [r, g, b].indexed) {
            expect(value * a / 255, closeTo(told[channel], 2.1), reason: reason);
          }
        }
      });
    }
  }

  const colour = 4291579187.0; // 0xFFCC4D33
  final inTheMiddle = [for (final (x, band) in _places) (x, band * 32 + 16)];
  draws(
    EffectKind.circle,
    const {'circleRadius': 400, 'patternColor': colour, 'patternOpacity': 60},
    blend: 'patternBlend',
    made: _circle,
    at: inTheMiddle,
  );
  draws(
    EffectKind.fourColorGradient,
    {
      for (final one in [1, 2, 3, 4]) 'fourColor$one': colour,
      'patternOpacity': 60,
    },
    blend: 'patternBlend',
    made: _four,
    at: inTheMiddle,
  );
  draws(
    EffectKind.magnify,
    const {},
    blend: 'magnifyBlend',
    made: _lens,
    at: _inTheLens,
  );

  test('the eyedropper reads a picture as clear as an effect laid over it '
      'leaves it', () async {
    for (final kind in const [EffectKind.circle, EffectKind.fourColorGradient]) {
      for (final operation in const [
        EffectOperation.none,
        EffectOperation.normal,
        EffectOperation.multiply,
      ]) {
        final effect = fx(kind, {
          'patternOpacity': 60,
          'patternBlend': operation.index.toDouble(),
        });
        final out = await aRowLaidOnTheEngine(composite, letters, picture, [
          effect,
        ]);
        for (var at = 0; at < fourTilesSide * fourTilesSide; at += 379) {
          final (x, y) = (at % fourTilesSide, at ~/ fourTilesSide);
          final [red, green, blue, alpha] = _fading(x, y);
          expect(
            pixelThroughChain(
              [effect],
              red: red,
              green: green,
              blue: blue,
              alpha: alpha,
              on: (paper: picture.canvasSize, x: x, y: y),
            ).alpha,
            closeTo(out[at * 4 + 3], 1),
            reason: '${kind.label} by ${operation.name} at ($x, $y)',
          );
        }
      }
    }
  });
}
