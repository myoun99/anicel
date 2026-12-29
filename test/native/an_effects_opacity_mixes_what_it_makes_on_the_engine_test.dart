import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_row_laid_on_the_engine.dart';

/// 🗣️I-226-Q1 (유저 2026-12-16): 「공통 바닥부터」 — an effect at a share of
/// its opacity lays (1 − m)·what it was handed + m·what it made, on
/// premultiplied pixels (AE's Compositing Options ▸ Effect Opacity; no
/// fade, R6b): what the row lays with it at m is, pixel by pixel, the mix
/// of the row laid without it and with it whole. Each way the chain lays a
/// kind is asked — a Gaussian the draw carries, one on the paper, the
/// shaded blurs a step each, a colour folded into its matrix — and an
/// effect before and after it, so the mix lies on what it was handed.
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

  // The cel itself is what tells the effects another row does.
  const itself = LayerId('itself');
  ResolvedLayerEffect effectOf(EffectKind kind, Map<String, double> set) {
    final specs = ResolvedLayerEffect(kind: kind, values: const []).specs;
    return ResolvedLayerEffect(
      kind: kind,
      values: [for (final spec in specs) set[spec.id] ?? spec.defaultValue],
      layers: {
        if (kind.isToldByARow)
          for (final parameter in kind.parameters)
            if (parameter.unit == EffectParameterUnit.layer)
              parameter.id: itself,
      },
    );
  }

  /// A cel of one tile: a square of colours and alphas that change from
  /// pixel to pixel, on nothing — none of it so bright that a colour here
  /// clips, a blur before it not brightening any.
  BitmapSurface picture() {
    final pixels = Uint8List(side * side * 4);
    for (var y = 40; y < 88; y += 1) {
      for (var x = 32; x < 96; x += 1) {
        final at = (y * side + x) * 4;
        pixels
          ..[at] = 40 + (x * 7 + y * 3) % 150
          ..[at + 1] = 30 + (x * 5 + y * 11) % 160
          ..[at + 2] = 60 + (x * 13 + y) % 120
          ..[at + 3] = 90 + (x * 3 + y * 5) % 166;
      }
    }
    return BitmapSurface(
      canvasSize: const CanvasSize(width: side, height: side),
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
    );
  }

  Future<Uint8List> laid(List<ResolvedLayerEffect> effects) =>
      aRowLaidOnTheEngine(
        composite,
        letters,
        picture(),
        effects,
        reads: {itself: picture()},
      );

  /// Channel [c] of the pixel at byte [at], premultiplied, 0…255.
  double premultiplied(Uint8List bytes, int at, int c) =>
      c == 3 ? bytes[at + 3].toDouble() : bytes[at + c] * bytes[at + 3] / 255;

  /// The farthest [got] lies from the mix of [handed] and [made] at [m],
  /// premultiplied, over every channel of every pixel.
  double farthest(Uint8List got, Uint8List handed, Uint8List made, double m) {
    var worst = 0.0;
    for (var at = 0; at < got.length; at += 4) {
      for (var c = 0; c < 4; c += 1) {
        final mix =
            (1 - m) * premultiplied(handed, at, c) +
            m * premultiplied(made, at, c);
        final off = (premultiplied(got, at, c) - mix).abs();
        worst = off > worst ? off : worst;
      }
    }
    return worst;
  }

  final kinds = <String, (EffectKind, Map<String, double>)>{
    'a Gaussian the draw carries': (EffectKind.blur, {'blurriness': 6}),
    'a Gaussian on the paper': (
      EffectKind.blur,
      {'blurriness': 6, 'repeatEdgePixels': 1},
    ),
    'a directional blur': (EffectKind.directionalBlur, {'blurLength': 9}),
    'a radial blur': (EffectKind.radialBlur, {'amount': 12}),
    'a camera lens blur': (EffectKind.cameraLensBlur, {'blurRadius': 5}),
    'a median': (EffectKind.median, {'medianRadius': 3}),
    'a beam by itself': (
      EffectKind.beam,
      {'beamLength': 1, 'beamEndThickness': 40},
    ),
    'a ring over the picture': (
      EffectKind.ellipse,
      {'ellipseThickness': 20, 'overOriginal': 1},
    ),
    'a colour under it': (EffectKind.solidComposite, {'solidOpacity': 60}),
    'colours moved by their groups': (
      EffectKind.selectiveColor,
      {'redsBlack': 60, 'neutralsCyan': -50},
    ),
    'a displacement by itself': (
      EffectKind.displacementMap,
      {'mostAcross': 9, 'mostDown': -4},
    ),
    'a matte of itself': (EffectKind.setMatte, {'mattedBy': 1}),
    'a wipe by itself': (
      EffectKind.gradientWipe,
      {'wipeCompletion': 50, 'wipeSoftness': 60},
    ),
    'a picture lit by itself': (EffectKind.texturize, {}),
    'a picture blurred by itself': (EffectKind.compoundBlur, {}),
    'a matte choked twice': (EffectKind.matteChoker, {'choke2': 3}),
    'a radial shadow': (EffectKind.radialShadow, {'shadowSoftness': 9}),
    'clouds': (EffectKind.fractalNoise, {'noiseScale': 20}),
    'cells': (EffectKind.cellPattern, {'cellSize': 20}),
    'focus lines': (EffectKind.focusLines, {'linesCount': 30}),
    'speed lines': (EffectKind.speedLines, {'linesLength': 90}),
    'a halftone': (EffectKind.halftone, {'groundOpacity': 60}),
    'a stir': (
      EffectKind.turbulentDisplace,
      {'displaceSize': 30, 'displacePinning': 0},
    ),
    'a rough edge': (EffectKind.roughenEdges, {'edgeScale': 40}),
    'a warp': (EffectKind.warp, {'warpStyle': 9}),
    'a transform': (
      EffectKind.transform,
      {'scaleHeight': 60, 'transformRotation': 30, 'transformOpacity': 50},
    ),
    'a bevel': (EffectKind.bevelAlpha, {'edgeThickness': 6}),
    'the paper\'s rim': (EffectKind.bevelEdges, {'edgeThickness': 0.4}),

    'a colour': (
      EffectKind.brightnessContrast,
      {'brightness': 10, 'contrast': 10},
    ),
  };

  for (final MapEntry(key: name, value: (kind, set)) in kinds.entries) {
    test('$name at a share lays the mix of the row without it and with it '
        'whole', () async {
      // Something before it, so what it is handed is no cel's bytes, and
      // something after it, so what it lays is handed on.
      final before = effectOf(EffectKind.blur, {'blurriness': 2});
      final after = effectOf(EffectKind.hueSaturation, {'saturation': 20});
      Future<Uint8List> at(double? share) => laid([
        before,
        if (share != null) effectOf(kind, {...set, 'effectOpacity': share}),
      ]);
      final handed = await at(null);
      final whole = await at(100);
      final share = await at(40);
      expect(whole, isNot(handed), reason: '⛔premise: the effect shows');
      expect(share, isNot(whole));
      expect(farthest(share, handed, whole, 0.4), lessThanOrEqualTo(1.5));
      expect(await at(0), handed, reason: 'none of it is none of it');
      final passedOn = await laid([
        before,
        effectOf(kind, {...set, 'effectOpacity': 40}),
        after,
      ]);
      expect(passedOn, isNot(share), reason: 'what follows it runs');
    });
  }
}
