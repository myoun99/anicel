// The first scan compiles its kernel: tens of seconds on a machine this
// busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart';
import 'package:anicel/src/services/brush_frame_store.dart';

import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/poll_until.dart';

/// 🚨THE BOX OF A CEL FROM THE FILE WAITS FOR NO GPU HERE (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places, the ink box): what a
/// transform frames ([bitmapSurfaceContentBounds]) is known of a cel taken
/// up before it is asked — its worker found it as it laid the cel, or the
/// engine was asked as a use took up what a look had thawed. ↩️The first to
/// ask had the engine scan every tile of it, the UI's thread waiting.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * side, height: side);
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );

  BitmapTile inkedAt(int x, int y) => BitmapTile(
    size: side,
    pixels: Uint8List(BitmapTile.bytesFor(side))
      ..[(y * side + x) * 4] = 90
      ..[(y * side + x) * 4 + 3] = 255,
  );
  const box = (
    left: 5,
    top: 7,
    rightExclusive: side + 12,
    bottomExclusive: 31,
  );

  late BrushFrameStore store;

  setUp(() {
    EngineTileLedger.instance;
    store = BrushFrameStore();
    keepInAFile(store, {
      key: BitmapSurface(
        canvasSize: canvasSize,
        tileSize: side,
        tiles: {
          TileCoord(x: 0, y: 0): inkedAt(5, 30),
          TileCoord(x: 1, y: 0): inkedAt(11, 7),
        },
      ),
    });
  });

  /// [surface]'s box, asked with no scan and no wait for the GPU here.
  void expectItsBoxIsKnown(BitmapSurface surface) {
    final ledger = EngineTileLedger.instance;
    final (scans, waits) = (ledger.debugInkScans, debugWaitsHere);
    expect(bitmapSurfaceContentBounds(surface), box);
    expect(ledger.debugInkScans - scans, 0, reason: 'no scan asked');
    expect(debugWaitsHere - waits, 0, reason: 'nothing waited for');
  }

  test('a cel thawed for a use on a worker comes home knowing it', () async {
    await store.thawAhead(key, canvasSize: canvasSize);

    expectItsBoxIsKnown(store.hotBakedSurfaceOrNull(key)!);
  });

  test('a cel a use took up from a look knows it once the engine has said, '
      'the use itself waiting for nothing', () async {
    final looked = (await store.lookAhead(key, canvasSize: canvasSize))!;
    expect(
      looked.tiles.values.any((tile) => tile.inkBoundsKnown),
      isFalse,
      reason: '⛔premise: a look asks none',
    );

    final waits = debugWaitsHere;
    final used = store.bakedSurfaceOrNull(key)!;
    expect(debugWaitsHere - waits, 0);
    expect(used.tiles.values, looked.tiles.values, reason: '⛔premise: its own');
    expect(
      await pollUntil(
        () => used.tiles.values.every((tile) => tile.inkBoundsKnown),
      ),
      isTrue,
    );

    expectItsBoxIsKnown(used);
  });
}
