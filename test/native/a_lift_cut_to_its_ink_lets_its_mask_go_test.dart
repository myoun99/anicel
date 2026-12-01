@Tags(['gc'])
// The first lift compiles the selection's kernels and the lift's: tens of
// seconds on a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuMask;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/canvas_selection.dart'
    show SelectionMaskOptions;
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/selection_lift.dart';

import '../helpers/collect_garbage.dart';

/// 🎯A LIFT OF WHOLE TILES CUT TO THEIR INK GATHERS UNDER A MASK OF ITS OWN
/// AND KEEPS NONE (H108, 브러시/렌더링 2026-12-01 07:4x ㉠): the engine's
/// lift gathers over its mask's box, so the cut box asks a mask over it —
/// every pixel whole ([SelectionClip.whole]) — and lets it go once the
/// gather is handed on. What keeps the stamp — its picture's maker, a
/// confirm's record of it — keeps the box alone. The lift's other pins
/// stay in the crowd: `a_lift_takes_whole_tiles_as_its_pixels_do_test`,
/// `a_lift_is_taken_again_off_its_cel_on_the_next_engine_test`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;

  test('🎯the mask a lift cut to its ink gathers under goes once the gather '
      'is handed on — its stamp kept', () async {
    // One tile inked only over [20, 91) each way, knowing its ink: clear
    // past it, so its stamp is cut short of the selection's box.
    final bytes = Uint8List(side * side * 4);
    for (var y = 20; y < 91; y += 1) {
      for (var x = 20; x < 91; x += 1) {
        final o = (y * side + x) * 4;
        bytes
          ..[o] = (x * 3) % 256
          ..[o + 1] = (y * 5) % 256
          ..[o + 2] = 200
          ..[o + 3] = 255;
      }
    }
    final surface = BitmapSurface(
      canvasSize: const CanvasSize(width: 256, height: 256),
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: bytes)},
    );
    for (final tile in surface.tiles.values) {
      tile.inkBounds;
    }
    final region = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: -40, top: -30, right: 230, bottom: 250),
    );
    // The selection's own mask, kept by its clip for as long as the
    // region: made first, so what is counted after is the lift's alone.
    SelectionClip.of(
      region,
      wall: surface.pasteboard,
      options: SelectionMaskOptions.none,
    ).maskOnEngine();
    final held = GpuMask.liveBytes;
    // In a call of its own: a mask is Finalizable, and one named here
    // would be kept alive to the end of this function.
    BrushStampImage liftAndAsk() {
      final stamp = liftTakingWholeTiles(
        region: region,
        surface: surface,
        liftId: 'kept',
      )!.lift!.stampDab.stamp!;
      EngineStampPictures.of(stamp);
      expect(
        GpuMask.liveBytes,
        greaterThan(held),
        reason: '⛔premise: the lift made a mask of its own',
      );
      return stamp;
    }

    final stamp = liftAndAsk();

    await collectGarbageUntil(() => GpuMask.liveBytes == held);
    expect(GpuMask.liveBytes, held, reason: 'its stamp keeps no mask');
    expect(EngineStampPictures.of(stamp), isNotNull);
  });
}
