import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/an_effect_sampled.dart';

/// fx Fast Box Blur by its lanes, from a cel to the engine's pixels: how wide
/// a box, how many of them and which way — the box's own sums are the
/// engine's pins (rust/src/kernels/effects/blur/boxed_tests.rs).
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

  // One white pixel, clear of every edge.
  const at = 60;
  final ink = BitmapSurface(
    canvasSize: const CanvasSize(width: side, height: side),
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: side,
        pixels: Uint8List(side * side * 4)
          ..fillRange((at * side + at) * 4, (at * side + at) * 4 + 4, 255),
      ),
    },
  );

  /// The alphas of the pixels four either side of the lit one: along its
  /// row, then down its column.
  Future<List<List<int>>> laid(Map<String, double> lanes) async {
    final bytes = await aRowLaidOnTheEngine(composite, letters, ink, [
      fx(EffectKind.fastBoxBlur, lanes),
    ]);
    int alpha(int x, int y) => bytes[(y * side + x) * 4 + 3];
    return [
      [for (var by = -4; by <= 4; by += 1) alpha(at + by, at)],
      [for (var by = -4; by <= 4; by += 1) alpha(at, at + by)],
    ];
  }

  const spot = [0, 0, 0, 0, 255, 0, 0, 0, 0];

  test('each lane is its box\'s', () async {
    expect(
      await laid({'blurRadius': 1, 'iterations': 1, 'blurDimensions': 1}),
      [
        [0, 0, 0, 85, 85, 85, 0, 0, 0],
        [0, 0, 0, 0, 85, 0, 0, 0, 0],
      ],
    );
    expect(
      await laid({'blurRadius': 2.25, 'iterations': 1, 'blurDimensions': 2}),
      [
        [0, 0, 0, 0, 46, 0, 0, 0, 0],
        [0, 12, 46, 46, 46, 46, 46, 12, 0],
      ],
    );
    // Three of three across, and as many down over those: 66 of 255 of 66.
    final [across, down] = await laid({'blurRadius': 1});
    expect(across, down);
    expect(across, [0, 2, 7, 15, 17, 15, 7, 2, 0]);
  });

  test('no radius is no blur', () async {
    expect(await laid({}), [spot, spot]);
  });
}
