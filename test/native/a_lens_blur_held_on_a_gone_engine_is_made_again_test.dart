import 'dart:typed_data';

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
import '../helpers/an_effect_sampled.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🗣️lens-blur-sends-every-band-in-one-submit-Q2 a (유저 2026-12-18): what a
/// lens blur's step made is held on the engine as it made it, unrounded,
/// and kept on the cel it read as a plug-in's step is — with no copy off
/// the engine. So the device it was made on gone, it is made again on the
/// next (`StepMade.stands`), not put in a plan of another engine.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  const canvas = CanvasSize(width: side, height: side);

  test('a lens blur kept on its cel is made again on the next engine as it '
      'was made on the one gone', () async {
    final pixels = Uint8List(side * side * 4);
    for (var at = 0; at < pixels.length; at += 4) {
      final pixel = at ~/ 4;
      final lit = (pixel % side) ~/ 16 + (pixel ~/ side) ~/ 16;
      final rgba = lit.isEven ? const [230, 40, 20, 255] : const [0, 0, 0, 0];
      pixels.setAll(at, rgba);
    }
    final cel = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels),
      },
    );
    final lens = [
      fx(EffectKind.cameraLensBlur, {'blurRadius': 6, 'irisShape': 3}),
    ];
    Future<Uint8List> laid() async {
      final composite = GpuComposite(appGpuEngine);
      try {
        final letters = await EngineLetters.open(composite);
        return await aRowLaidOnTheEngine(composite, letters, cel, lens);
      } finally {
        composite.free();
      }
    }

    final before = GpuPluginMade.liveBytes;
    final made = await laid();
    final held = GpuPluginMade.liveBytes;
    expect(held, greaterThan(before), reason: '⛔premise: held as made');
    expect(await laid(), made);
    expect(GpuPluginMade.liveBytes, held, reason: '⛔premise: kept, not run');

    theAppsEngineLostAndLetGo();

    expect(await laid(), made);
  });
}
