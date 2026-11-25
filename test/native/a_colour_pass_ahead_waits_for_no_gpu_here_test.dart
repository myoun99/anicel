// The first pass compiles the verbs' kernels and the pool's: tens of seconds
// on a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart'
    show GpuCelValue, GpuRefused, debugWaitsHere;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_cel_pixels.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/canvas_selection.dart'
    show CanvasSelectionShape, SelectionMaskOptions;
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/services/selection_clip.dart';

/// 🚨★색 편집'S PASS TOLD WAITS FOR NO GPU HERE (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places W3 「색 편집 패스」,
/// 공통 2026-11-25): its counts and its runs are read on the engine's
/// thread and its cel landed once it is told ([overwriteCelPixelsOnceTold]
/// — `GpuCelPixels.ran`) — what the work ahead runs a cel at a time
/// (`CelPixelOverwriteCommand.workAhead`, F-615). ↩️Each cel stood the
/// UI's turn for the GPU twice. ⚠️What is read in the turn it is asked
/// still waits there ([overwriteCelPixels]; the card's -Q1 law): a step the
/// work ahead did not reach, the preview.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;
  const canvas = CanvasSize(width: 512, height: 512);

  /// A tile of colours and alphas of its own, by [seed]: some pixels with
  /// no ink, which a colour verb leaves.
  BitmapTile tileOf(int seed) {
    final bytes = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i += 1) {
      final o = i * 4;
      if ((i ~/ 61 + seed) % 5 == 0) {
        continue;
      }
      bytes
        ..[o] = (i * 31 + seed) % 256
        ..[o + 1] = (i * 17) % 256
        ..[o + 2] = (i * 13 + 5) % 256
        ..[o + 3] = 40 + (i * 7 + seed) % 216;
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  final tiles = [TileCoord(x: 0, y: 0), TileCoord(x: 1, y: 0)];
  BitmapSurface artwork() => BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {tiles[0]: tileOf(0), tiles[1]: tileOf(3)},
  );
  final wall = BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
  ).pasteboard;
  final walks = <String, CelPixelWalk>{
    'every pixel': (tiles: tiles, clip: null),
    'under an ellipse over the tiles\' edge': (
      tiles: tiles,
      clip: SelectionClip.of(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.ellipse(
            left: 90.5,
            top: 10.25,
            right: 170.75,
            bottom: 70.5,
          ),
        ),
        wall: wall,
        options: SelectionMaskOptions.none,
      ),
    ),
  };
  final colour = Uint8List.fromList([12, 140, 230]);

  Map<TileCoord, List<int>> bytesOf(BitmapSurface surface) => {
    for (final entry in surface.tiles.entries)
      entry.key: entry.value.readPixels((_, view) => List<int>.of(view)),
  };

  List<int>? recipeOf(CelPixelRestore? restore) => restore == null
      ? null
      : [restore.touchedPixelCount, ...restore.expand(3)];

  for (final MapEntry(key: name, value: walk) in walks.entries) {
    test('🚨a cel\'s pass and its undo are told with no wait for the GPU '
        'here, and leave what the waited pass leaves — $name', () async {
      final surface = artwork();
      final waited = overwriteCelPixels(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk,
        value: colour,
      );
      final waitedBack = overwriteCelPixels(
        surface: waited.surface,
        channel: CelPixelChannel.colour,
        walk: walk,
        restore: waited.restore,
      );
      final waits = debugWaitsHere;

      final told = await overwriteCelPixelsOnceTold(
        surface: surface,
        channel: CelPixelChannel.colour,
        walk: walk,
        value: colour,
      );
      final toldBack = await overwriteCelPixelsOnceTold(
        surface: told.surface,
        channel: CelPixelChannel.colour,
        walk: walk,
        restore: told.restore,
      );

      expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
      expect(bytesOf(told.surface), bytesOf(waited.surface));
      expect(recipeOf(told.restore), recipeOf(waited.restore));
      expect(bytesOf(toldBack.surface), bytesOf(waitedBack.surface));
      expect(
        bytesOf(told.surface),
        isNot(bytesOf(surface)),
        reason: 'LIVENESS: the pass changed the cel',
      );
      expect(bytesOf(toldBack.surface), bytesOf(surface));
    });
  }

  test('🚨the tiles a pass reads are held till it is told — a slot let go '
      "between its steps would be another tile's by the next", () async {
    final ledger = EngineTileLedger.instance;
    final holds = ledger.debugHoldCount;

    final told = overwriteCelPixelsOnceTold(
      surface: artwork(),
      channel: CelPixelChannel.colour,
      walk: walks['every pixel']!,
      value: colour,
    );

    expect(ledger.debugHoldCount, holds + 1, reason: 'held as it is asked');
    await told;
    expect(ledger.debugHoldCount, holds, reason: 'let go once told');
  });

  test('a pass the kernel refuses is told as refused', () async {
    final ledger = EngineTileLedger.instance;
    final tile = tileOf(0);

    final passed = ledger.heldTill(
      (hold) => EngineCelPixels.pass.ran(
        ledger.pool,
        0,
        0,
        1,
        1,
        hold.slotsOf(BrushFrameKey.noCel, [tile]),
        channel: (bytes: 4, base: 0, stride: 1, takesEmpty: false),
        incoming: GpuCelValue(Uint8List(4)),
      ),
    );

    await expectLater(
      passed,
      throwsA(
        isA<GpuRefused>().having(
          (refused) => refused.message,
          'message',
          contains('a colour pass failed'),
        ),
      ),
    );
  });

  test('⚠️what is read in the turn it is asked still waits there — the '
      'counter counts this pass\'s waits', () {
    final surface = artwork();
    // ⛔premise: the kernels compiled and the pool's pages made.
    overwriteCelPixels(
      surface: surface,
      channel: CelPixelChannel.colour,
      walk: walks['every pixel']!,
      value: colour,
    );
    final waits = debugWaitsHere;

    overwriteCelPixels(
      surface: surface,
      channel: CelPixelChannel.colour,
      walk: walks['every pixel']!,
      value: colour,
    );

    expect(debugWaitsHere, greaterThan(waits));
  });
}
