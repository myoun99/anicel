import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/soft_edge.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show GaussianBlur, paintedEffectsOf;
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_picture_of_four_tiles.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// What a straight edge becomes under a softness of so many pixels: how
/// opaque, of 255, the pixels so far in from it come out — so far out of it,
/// the rest of 255.
///
/// Counted by hand, off no code: a softness is as far as it reaches, and a
/// third of that is its Gaussian's sigma.
/// - Of 3, a sigma of 1: e^(−i²/2) at 0 to 3, over their sum both sides, are
///   26152 · 15862 · 3539 · 291 of 65536. The first pixel in reads all but
///   the three past the edge: (65536 − 19692) / 65536.
/// - Of 6, a sigma of 2: 13086 · 11548 · 7937 · 4249 · 1771 · 575 · 145.
/// - Of 60, a sigma of 20, by the integral: the first pixel in lies half a
///   pixel off the edge, Φ(0.025) = 0.50997, what lies past three sigma left
///   out of the whole: 0.5 + 0.00997 / 0.9973.
final _softened = <double, Map<int, double>>{
  3: {0: 178.4, 1: 240.1, 2: 253.9, 3: 255},
  6: {0: 153.0, 1: 197.9, 2: 228.8, 3: 245.3, 4: 252.2, 5: 254.4, 6: 255},
  60: {0: 130.0, 10: 178.7, 20: 216.3, 40: 249.9, 60: 255},
};

/// (What a softness of so many pixels is laid by, the picture it is laid on,
/// the first pixel in of its edge — along the row 128 — and which way in is.)
typedef _Soft = (
  ResolvedLayerEffect Function(double softness),
  List<int> Function(int x, int y) picture,
  int first,
  int way,
);

/// 🚨EVERY SOFTNESS IS ONE (effects-made-our-own-way, 2026-12-26): a number
/// of one of them makes of an edge what the same number of any other does,
/// and that is the app's Gaussian blur of that Blurriness.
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

  List<int> white(int x, int y) => const [255, 255, 255, 255];
  List<int> leftHalf(int x, int y) => [0, 0, 0, if (x < 128) 255 else 0];

  final soft = <String, _Soft>{
    'a blur': (
      (by) => fx(EffectKind.blur, {'blurriness': by}),
      leftHalf,
      127,
      -1,
    ),
    'a shadow': (
      (by) => fx(EffectKind.dropShadow, {
        'shadowOpacity': 100,
        'shadowDistance': 0,
        'shadowOnly': 1,
        'shadowSoftness': by,
      }),
      leftHalf,
      127,
      -1,
    ),
    'a key by light': (
      (by) => fx(EffectKind.lumaKey, {'lumaThreshold': 120, 'lumaFeather': by}),
      (x, y) => x < 128 ? const [0, 0, 0, 255] : const [255, 255, 255, 255],
      128,
      1,
    ),
    'a line wiped': (
      (by) => fx(EffectKind.linearWipe, {
        'wipeCompletion': 50,
        'wipeFeather': by,
      }),
      white,
      128,
      1,
    ),
    'half a turn wiped': (
      (by) => fx(EffectKind.radialWipe, {
        'wipeCompletion': 50,
        'wipeFeather': by,
      }),
      white,
      127,
      -1,
    ),
    'a blind': (
      (by) => fx(EffectKind.venetianBlinds, {
        'wipeCompletion': 50,
        'blindsWidth': 512,
        'wipeFeather': by,
      }),
      white,
      127,
      -1,
    ),
    // A square 56 pixels either side of the middle.
    'an iris': (
      (by) => fx(EffectKind.irisWipe, {
        'irisPoints': 8,
        'irisOuter': 56 * math.sqrt2,
        'irisTurn': 45,
        'irisFeather': by,
      }),
      white,
      184,
      1,
    ),
    // Its first square, from 128 on, four times as wide as the paper.
    'a square of a checkerboard': (
      (by) => fx(
        EffectKind.checkerboard,
        {
          'patternSizeFrom': 1,
          'patternWidth': 1024,
          'patternFeatherWidth': by,
        },
        points: {'patternAnchor': CanvasPoint(x: 128, y: -100)},
      ),
      white,
      128,
      1,
    ),
    'a line of a grid': (
      (by) => fx(
        EffectKind.grid,
        {
          'patternSizeFrom': 1,
          'patternWidth': 2000,
          'gridBorder': 512,
          'patternFeatherWidth': by,
        },
        points: {'patternAnchor': CanvasPoint(x: 384, y: 1000)},
      ),
      white,
      128,
      1,
    ),
    // Of a hundred pixels, half its thickness.
    'a beam': (
      (by) => fx(
        EffectKind.beam,
        {
          'beamLength': 1,
          'beamStartThickness': 200,
          'beamEndThickness': 200,
          'beamSoftness': by / 100,
        },
        points: {
          'beamStart': CanvasPoint(x: 28, y: -900),
          'beamEnd': CanvasPoint(x: 28, y: 900),
        },
      ),
      white,
      127,
      -1,
    ),
    // So wide that the middle of their edge is straight.
    'a circle': (
      (by) => fx(
        EffectKind.circle,
        {'circleRadius': 4000, 'circleFeatherOuter': by},
        points: {'circleCenter': CanvasPoint(x: -3872, y: 128)},
      ),
      white,
      127,
      -1,
    ),
    'the hole of one': (
      (by) => fx(
        EffectKind.circle,
        {
          'circleRadius': 8000,
          'circleEdge': 1,
          'circleEdgeRadius': 4000,
          'circleFeatherInner': by,
        },
        points: {'circleCenter': CanvasPoint(x: -3872, y: 128)},
      ),
      white,
      128,
      1,
    ),
    for (final (at, shape) in const ['round', 'square'].indexed)
      'a $shape magnifier': (
        (by) => fx(
          EffectKind.magnify,
          {
            'magnification': 100,
            'magnifyShape': at.toDouble(),
            'magnifySize': 4000,
            'magnifyBlend': 0,
            'magnifyFeather': by,
          },
          points: {'magnifyCenter': CanvasPoint(x: -3872, y: 128)},
        ),
        white,
        127,
        -1,
      ),
    'a mask': (
      (by) => fx(
        EffectKind.mask,
        {maskWidthId: 144, maskHeightId: 144, maskFeatherId: by},
        drawn: (shape: MaskShape.rect, path: MaskPath.none, laid: null),
      ),
      white,
      56,
      1,
    ),
  };

  for (final MapEntry(key: name, value: (of, picture, first, way))
      in soft.entries) {
    test('the edge of $name', () async {
      for (final MapEntry(key: by, value: left) in _softened.entries) {
        final out = await aRowLaidOnTheEngine(
          composite,
          letters,
          aPictureOfFourTiles(picture),
          [of(by)],
        );
        int alphaAt(int x) => out[(128 * side + x) * 4 + 3];
        for (final MapEntry(key: far, value: much) in left.entries) {
          expect(
            alphaAt(first + way * far),
            closeTo(much, 1.1),
            reason: 'softened by $by, $far in',
          );
          expect(
            alphaAt(first - way * (far + 1)),
            closeTo(255 - much, 1.1),
            reason: 'softened by $by, $far out',
          );
        }
      }
    });
  }

  // What the eyedropper reads of a mask's.
  test('an edge read by itself', () {
    for (final MapEntry(key: by, value: left) in _softened.entries) {
      final edge = SoftEdge(by);
      for (final MapEntry(key: far, value: much) in left.entries) {
        expect(edge.past(far + 0.5) * 255, closeTo(much, 1.1));
        expect(edge.past(-far - 0.5) * 255, closeTo(255 - much, 1.1));
      }
      expect(edge.past(0), closeTo(0.5, 1e-9));
    }
    expect([for (final far in [-0.6, -0.25, 0.0, 0.4, 0.5]) SoftEdge(0).past(far)], [
      0,
      0.25,
      0.5,
      closeTo(0.9, 1e-9),
      1,
    ]);
  });

  // Its light lies over the picture it came of, which no pixel is without:
  // told by what it is laid by.
  test('a glow\'s light, by its radius', () {
    for (final by in _softened.keys) {
      final light = paintedEffectsOf([
        fx(EffectKind.glow, {'glowRadius': by}),
      ]).whereType<GaussianBlur>().single;
      expect((light.sigmaX, light.sigmaY), (by / 3, by / 3));
      expect((light.reachX, light.reachY), (by, by));
    }
  });
}
