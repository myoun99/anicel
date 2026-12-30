import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// 🚨fx Noise is written twice — the engine's `noise.wgsl` over a picture,
/// `Grain.through` over the one pixel the eyedropper reads — in
/// integers, from the same words: the number the one throws a pixel by is
/// the number the other does, or the eyedropper picks a colour that is
/// nowhere on the screen. fx Fractal Noise as well: `clouds.wgsl` over
/// `perlin.wgsl`, and `CloudNoise.greyAt` over `GradientNoise`. And fx Cell
/// Pattern: `cells.wgsl`, and `CellNoise.greyAt`. And fx Halftone:
/// `screened.wgsl`, and `Halftone.through`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  const canvas = CanvasSize(width: side, height: side);
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  /// Ink of every colour, whole, a third there and none.
  final was = Uint8List(side * side * 4);
  for (var i = 0; i < side * side; i += 1) {
    was.setAll(i * 4, switch (i % 5) {
      3 => [i & 255, (i >> 5) & 255, i * 131 & 255, 85],
      4 => [0, 0, 0, 0],
      _ => [i * 7 & 255, i * 53 & 255, i * 131 & 255, 255],
    });
  }

  const grain = EffectKind.noise;
  const clouds = EffectKind.fractalNoise;
  const cells = EffectKind.cellPattern;
  const halftone = EffectKind.halftone;
  const round = EffectKind.focusLines;
  const along = EffectKind.speedLines;
  const thrown = {
    'patternColor': 4284514432.0, // 0xFF608080
    'lineRandomness': 100.0,
  };
  for (final (name, kind, lanes, frame)
      in <(String, EffectKind, Map<String, double>, int)>[
        ('a fifth of it', grain, const {'noiseAmount': 20}, 0),
        (
          'all of it, at a later frame',
          grain,
          const {'noiseAmount': 100},
          4321,
        ),
        ('all three by one number', grain, const {'noiseAmount': 60, 'useColorNoise': 0}, 7),
        ('a third of it', grain, const {'noiseAmount': 33.3}, 1),
        ('clouds as they are added', clouds, const {}, 0),
        for (var type = 0; type < 3; type += 1)
          for (var past = 0; past < 3; past += 1)
            (
              'clouds of type $type, past white by $past',
              clouds,
              {
                'fractalType': type.toDouble(),
                'noiseInverted': (past % 2).toDouble(),
                'noiseOverflow': past.toDouble(),
                'noiseContrast': 250,
                'noiseBrightness': 20,
                'noiseScale': 30,
                'complexity': 2.5 + type,
                'evolution': 100.0 * type - 200,
                'randomSeed': 7.0 * past,
              },
              0,
            ),
        ('cells as they are added', cells, const {}, 0),
        for (var of = 0; of < 5; of += 1)
          for (final (disperse, size) in const [(0.1, 9.0), (1.0, 33.3), (1.5, 20.0)])
            (
              'cells of kind $of, $size wide and $disperse apart',
              cells,
              {
                'cellKind': of.toDouble(),
                'cellInverted': (of % 2).toDouble(),
                'cellOverflow': (of % 3).toDouble(),
                'cellContrast': 100 + 40.0 * of,
                'cellDisperse': disperse,
                'cellSize': size,
                'evolution': 500.0 * of - 700,
                'cycleEvolution': (of % 2).toDouble(),
                'cycle': 1.0 + of,
                'randomSeed': 11.0 * of,
              },
              0,
            ),
        ('a halftone as it is added', halftone, const {}, 0),
        for (var shape = 0; shape < 3; shape += 1)
          for (final (ink, size) in const [(0, 2.0), (1, 23.7), (2, 9.0)])
            (
              'a halftone of shape $shape and inks $ink, $size wide',
              halftone,
              {
                'halftoneShape': shape.toDouble(),
                'halftoneInk': ink.toDouble(),
                'halftoneSize': size,
                'halftoneAngle': 20.0 * shape - 77,
                'dotColor': 4280303808.0, // 0xFF2040C0
                'groundColor': 4293970080.0, // 0xFFF0C8A0
              },
              0,
            ),
        for (final (count, size, taper) in const [
          (37.0, 20.0, 0.0),
          (300.0, 10.0, 90.0),
          (5000.0, 25.0, 700.0),
        ])
          (
            '$count lines round an ellipse of $size, grown by $taper',
            round,
            {
              ...thrown,
              'linesCount': count,
              'linesWidth': size,
              'linesHeight': 1.5 * size,
              'lineTaper': taper,
              'lineThickness': 90,
              'evolution': count,
              'randomSeed': taper,
            },
            0,
          ),
        for (final (angle, long, high, taper) in const [
          (0.0, 800.0, 24.0, 100.0),
          (20.0, 90.0, 6.5, 0.0),
          (-130.0, 30.0, 14.0, 50.0),
        ])
          (
            'lines $long long and $high apart along $angle, grown by $taper',
            along,
            {
              ...thrown,
              'linesAngle': angle,
              'linesLength': long,
              'linesSpacing': high,
              'lineTaper': taper,
              'lineThickness': 90,
              'evolution': 100 * high,
              'cycleEvolution': 1,
              'cycle': 3,
            },
            0,
          ),
        (
          'clouds stretched, turned, moved and coming round',
          clouds,
          const {
            'noiseUniformScaling': 0,
            'noiseScaleWidth': 80,
            'noiseScaleHeight': 20,
            'noiseRotation': 33,
            'perspectiveOffset': 1,
            'subInfluence': 120,
            'subScaling': 71,
            'subRotation': -20,
            'evolution': 1000,
            'cycleEvolution': 1,
            'cycle': 2,
          },
          0,
        ),
      ]) {
    test('$name: what the engine lays is what the eyedropper reads', () async {
      final cel = BitmapSurface(
        canvasSize: canvas,
        tileSize: side,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: side,
            pixels: Uint8List.fromList(was),
          ),
        },
      );
      for (final share in [100.0, 40.0]) {
        final effect = fx(
          kind,
          {...lanes, 'effectOpacity': share},
          points: {
            if (kind == cells) 'cellOffset': CanvasPoint(x: 33.5, y: 70),
            if (kind == halftone) 'halftoneOffset': CanvasPoint(x: 9.2, y: 8),
            if (kind == round) 'linesCenter': CanvasPoint(x: 100.3, y: 77.8),
            if (kind == along) 'linesOffset': CanvasPoint(x: -3.6, y: 41.2),
            if (kind == clouds) ...{
              'turbulenceOffset': CanvasPoint(x: 20, y: 90),
              'subOffset': CanvasPoint(x: 7, y: -3),
            },
          },
          frame: frame,
        );
        final laid = await aRowLaidOnTheEngine(composite, letters, cel, [
          effect,
        ]);
        var changed = 0;
        for (var at = 0; at < laid.length; at += 4) {
          final (x, y) = (at ~/ 4 % side, at ~/ 4 ~/ side);
          final read = pixelThroughChain(
            [effect],
            on: (paper: canvas, x: x, y: y),
            red: was[at],
            green: was[at + 1],
            blue: was[at + 2],
            alpha: was[at + 3],
          );
          final said =
              '($x, $y) ${was.sublist(at, at + 4)} at $share laid '
              '${laid.sublist(at, at + 4)}, read $read';
          // Lines lie where there is no picture, too.
          final mixed = share != 100 || kind == round || kind == along;
          final there = read.alpha;
          expect(
            (laid[at + 3] - there).abs(),
            lessThanOrEqualTo(mixed && there != was[at + 3] ? 1 : 0),
            reason: said,
          );
          if (there == 0) {
            continue;
          }
          // A mix is rounded once more, and a pixel a third there holds a
          // colour to a byte and a half.
          final off = there == 255
              ? (mixed ? 1 : 0)
              : (127.5 / there + 0.5).ceil();
          for (final (c, channel) in [
            read.red,
            read.green,
            read.blue,
          ].indexed) {
            expect(
              (laid[at + c] - channel.round()).abs(),
              lessThanOrEqualTo(off),
              reason: said,
            );
          }
          if (laid[at] != was[at]) {
            changed += 1;
          }
        }
        expect(
          changed,
          // Of a screen in its own colours the dots are as they were, and
          // lines leave what is between them.
          greaterThan(
            side *
                side *
                switch (kind) {
                  round || along => 5,
                  halftone when lanes['halftoneInk'] == 1 => 30,
                  _ => 60,
                } ~/
                100,
          ),
          reason: '⛔premise: another colour over what is there',
        );
      }
    });
  }
}
