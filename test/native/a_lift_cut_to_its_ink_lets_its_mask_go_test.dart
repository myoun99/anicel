@Tags(['gc'])
// The first lift compiles the selection's kernels and the lift's, and the
// last test compiles them again on the next engine: tens of seconds apiece
// on a machine this busy.
@Timeout(Duration(minutes: 5))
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
import '../helpers/the_apps_engine_let_go.dart';

/// 🎯A LIFT OF WHOLE TILES CUT TO THEIR INK GATHERS UNDER A MASK OF ITS OWN
/// AND KEEPS NONE (H108, 브러시/렌더링 2026-12-01 07:4x ㉠): the engine's
/// lift gathers over its mask's box, so the cut box asks a mask over it —
/// every pixel whole ([SelectionClip.whole]) — and lets it go once the
/// gather is handed on. What keeps the stamp — its picture's maker, a
/// confirm's record of it — keeps the box alone, and the next engine makes
/// the mask again (② of the same reply: the lift taken there is the one
/// taken here, byte for byte).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => debugSelectionLiftInDart = false);

  const side = 128;

  /// One tile inked only over `[20, 91)` each way, knowing its ink: clear
  /// past it, so a lift of it cuts its stamp short of the selection's box.
  BitmapSurface artwork() {
    final bytes = Uint8List(side * side * 4);
    for (var y = 20; y < 91; y += 1) {
      for (var x = 20; x < 91; x += 1) {
        final o = (y * side + x) * 4;
        bytes
          ..[o] = (x * 3) % 256
          ..[o + 1] = (y * 5) % 256
          ..[o + 2] = 200
          ..[o + 3] = (x + y) % 2 == 0 ? 255 : 128;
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
    return surface;
  }

  final region = CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(left: -40, top: -30, right: 230, bottom: 250),
  );

  BrushStampImage liftOf(BitmapSurface surface, String id) =>
      liftTakingWholeTiles(
        region: region,
        surface: surface,
        liftId: id,
      )!.lift!.stampDab.stamp!;

  // First: what an earlier test left for the collector would bring the
  // count under what this one starts from.
  test('🎯the mask a lift cut to its ink gathers under goes once the gather '
      'is handed on — its stamp kept', () async {
    final surface = artwork();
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
      final stamp = liftOf(surface, 'kept');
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

  test('a clip of every pixel of a box takes each of them whole — on the '
      'engine and here', () {
    const box = (left: -7, top: 13, width: 45, height: 30);
    final clip = SelectionClip.whole(box);

    expect(clip.box, box);
    expect(clip.readsHere, isTrue);
    expect(
      clip.maskOnEngine().read(),
      Uint8List(45 * 30)..fillRange(0, 45 * 30, 255),
      reason: 'the engine makes 255 over the box, to its last pixel',
    );
    // A window reaching a pixel past the box each way.
    final window = clip.maskFor(left: -8, top: 12, width: 47, height: 32);
    for (var y = 0; y < 32; y += 1) {
      for (var x = 0; x < 47; x += 1) {
        final inside = x >= 1 && x < 46 && y >= 1 && y < 31;
        expect(window[y * 47 + x], inside ? 255 : 0, reason: '($x, $y)');
      }
    }
  });

  // Last: the engine it loses is the app's for the rest of the process.
  test('🎯a lift cut to its ink is taken again on the next engine as it was '
      'taken — its mask made there again', () {
    final surface = artwork();
    debugSelectionLiftInDart = true;
    final asItWas = liftOf(surface, 'in-dart').rgba;
    debugSelectionLiftInDart = false;
    expect(
      asItWas.any((byte) => byte != 0),
      isTrue,
      reason: '⛔premise: it takes ink',
    );
    final stamp = liftOf(surface, 'kept');
    final first = EngineStampPictures.of(stamp);

    theAppsEngineLostAndLetGo();

    expect(identical(EngineStampPictures.of(stamp), first), isFalse);
    expect(stamp.rgba, asItWas);
  });
}
