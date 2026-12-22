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
import 'package:anicel/src/services/composite_effect_paint.dart'
    show pixelThroughChain;

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// 🚨fx Noise is written twice — the engine's `noise.wgsl` over a picture,
/// `ColorNoise.through` over the one pixel the eyedropper reads — in
/// integers, from the same words: the number the one throws a pixel by is
/// the number the other does, or the eyedropper picks a colour that is
/// nowhere on the screen.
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

  for (final (name, lanes, frame) in <(String, Map<String, double>, int)>[
    ('a fifth of it', const {'noiseAmount': 20}, 0),
    ('all of it, at a later frame', const {'noiseAmount': 100}, 4321),
    (
      'in greys, round past the ends',
      const {'noiseAmount': 60, 'useColorNoise': 0, 'clipResultValues': 0},
      7,
    ),
    (
      'in colours, round past the ends',
      const {'noiseAmount': 33.3, 'clipResultValues': 0},
      1,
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
        final of = fx(EffectKind.noise, lanes);
        final effect = ResolvedLayerEffect(
          kind: of.kind,
          values: [...of.values, share],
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
          expect(laid[at + 3], was[at + 3], reason: said);
          if (was[at + 3] == 0) {
            continue;
          }
          // A mix is rounded once more, and a pixel a third there holds a
          // colour to a byte and a half.
          final off = was[at + 3] == 255 ? (share == 100 ? 0 : 1) : 2;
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
          greaterThan(side * side * 6 ~/ 10),
          reason: '⛔premise: grain over what is there',
        );
      }
    });
  }
}
