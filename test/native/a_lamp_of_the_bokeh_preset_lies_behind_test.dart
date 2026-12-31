import 'dart:typed_data';

import 'package:anicel/src/models/app_fx_preset.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_row_laid_on_the_engine.dart';

/// 🗣️A lamp of the app's 玉ボケ is one behind what is looked at (유저
/// 2026-12-31, board the-tamaboke-rim-is-red-where-a-background-is-greenish),
/// and a lens gives that one blue's circle the largest and red's the
/// smallest: held to the pixels it is drawn by, not to the preset's number.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a white lamp under it ends in blue, and red ends first', () async {
    const side = 128;
    const middle = 64;
    final pixels = Uint8List(side * side * 4);
    for (var y = 0; y < side; y += 1) {
      for (var x = 0; x < side; x += 1) {
        final isLit = (x - middle).abs() < 3 && (y - middle).abs() < 3;
        final at = 4 * (y * side + x);
        pixels.fillRange(at, at + 3, isLit ? 255 : 0);
        pixels[at + 3] = 255;
      }
    }
    final composite = GpuComposite(appGpuEngine);
    addTearDown(composite.free);
    final out = await aRowLaidOnTheEngine(
      composite,
      await EngineLetters.open(composite),
      BitmapSurface(
        canvasSize: const CanvasSize(width: side, height: side),
        tileSize: side,
        tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
      ),
      [
        for (final effect in AppFxPreset.bokeh.effects)
          sampleLayerEffectAt(effect, frameIndex: 0, blocks: null, worn: null),
      ],
    );

    // How far to the right of its middle there is any of each colour.
    final [red, green, blue] = [
      for (var channel = 0; channel < 3; channel += 1)
        [
          for (var far = 0; far < middle; far += 1)
            if (out[4 * (middle * side + middle + far) + channel] > 8) far,
        ].last,
    ];
    expect(red, greaterThan(30), reason: '⛔premise: a circle of its light');
    expect(green, greaterThan(red));
    expect(blue, greaterThan(green));
  });
}
