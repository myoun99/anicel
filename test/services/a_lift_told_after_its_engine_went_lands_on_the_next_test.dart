// The first lift compiles the kernels and the pool's, and the next engine
// compiles them again: tens of seconds each on a machine this busy.
@Timeout(Duration(minutes: 5))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuStampPicture;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_lift.dart';

import '../helpers/poll_until.dart';
import '../helpers/surface_rgba_in_place.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🎯A LIFT TOLD AFTER THE APP LET ITS ENGINE GO LANDS ON THE NEXT ONE, as
/// the one a press lifts (H108, 브러시/렌더링 2026-12-01 11:36):
/// `buildSelectionLiftDabsOnceTold` waits for the GPU's word that its
/// gather took — and the app may let that engine go and open the next
/// meanwhile. ↩️Its picture was put with the next engine's then, and what
/// laid the stamp there was refused: a job on one engine named what
/// another made. 🔬A device lost on the Surface under a box at rest
/// showed that refusal (S5_BA cut 352, 2026-12-01 08:4x).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;
  const canvas = CanvasSize(width: 512, height: 512);

  BitmapTile tileOf(int seed) {
    final bytes = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i += 1) {
      final o = i * 4;
      bytes
        ..[o] = (i * 31 + seed) % 256
        ..[o + 1] = (i * 17) % 256
        ..[o + 2] = (i * 13 + 5) % 256
        ..[o + 3] = 255;
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  BitmapSurface artwork() => BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {
      TileCoord(x: 0, y: 0): tileOf(0),
      TileCoord(x: 1, y: 0): tileOf(3),
    },
  );

  /// [dab] landed on a bare surface, waited for, read here.
  List<int?> landedAlone(BrushDab dab) {
    final landed = materializeBrushDabSequenceOnBitmapSurface(
      surface: BitmapSurface(canvasSize: canvas, tileSize: side),
      sequence: BrushDabSequence([dab]),
    ).surface;
    return [
      for (var y = 80; y < 180; y += 1)
        for (var x = 80; x < 180; x += 1) surfaceRgbaInPlace(landed, x, y),
    ];
  }

  test('🎯a lift told after the app let its engine go lands on the next '
      'engine as the one a press lifts', () async {
    final region = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 100, top: 100, right: 160, bottom: 160),
    );
    final press = buildSelectionLiftDabs(
      region: region,
      surface: artwork(),
      liftId: 'press',
    )!;
    final pressed = landedAlone(press.stampDab);
    expect(pressed.whereType<int>().isNotEmpty, isTrue, reason: '⛔premise');

    final told = buildSelectionLiftDabsOnceTold(
      region: region,
      surface: artwork(),
      liftId: 'ahead',
    );
    // In turn behind the gather handed above: the engine has taken it by
    // this read's end, and its word waits for this turn to end.
    GpuStampPicture(appGpuEngine, Uint8List(4), 1, 1).pixels();
    theAppsEngineLostAndLetGo();

    final lift = await patiently(told);
    expect(lift, isNotNull, reason: '⛔premise: it took before the loss');
    expect(landedAlone(lift!.stampDab), pressed);
  });
}
