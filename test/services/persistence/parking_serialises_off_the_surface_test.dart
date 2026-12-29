import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:anicel/src/services/persistence/compress_in_worker.dart';

import '../../helpers/a_cels_stream.dart';
import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/cel_text_fixture.dart';

/// 🚨★★★**PARKING IS WHAT MEMORY PRESSURE DOES, SO IT MUST NOT ASK FOR
/// MEMORY.** The park and cool paths built an `AnicelCelEntry` first — a
/// defensive `tile.pixels` copy per tile — and sent that object graph
/// into the isolate. Serialising straight off the surface removes the
/// per-tile copy, and it is the only shape that CAN send flat bytes:
/// `BitmapTile` is `Finalizable` and cannot cross an isolate boundary at
/// all.
///
/// ⚠️**THE SPEED-UP IS NOT A "MOVE".** `TransferableTypedData.fromList`
/// copies its lists into one external buffer and the caller's list stays
/// readable — I asserted the opposite here first and the probe said no.
/// What it buys is the crossing (see `pressedBlobOnAWorker` for the
/// table). That is a timing property, so it is documented there rather
/// than pinned as a test; what IS pinned here is that the blob the worker
/// hands back is the one made here — pressed: what crosses is the cel's
/// size in the file, not its tiles' (card
/// incremental-save-holds-every-dirty-cel-at-once, 2026-11-21).
///
/// ↩️It also pinned that the stream off the surface was the one an entry
/// wrote: that second writer went with format 29 (2026-10-24), when every
/// blob came to be made from a picture.
///
/// ↩️The stream was made here and only compressed on the worker; the worker
/// makes it now, of tiles handed to it a batch at a time (card
/// `the-cooling-serialises-each-hot-cel-on-the-ui-isolate`, 2026-11-13) —
/// each pressed as it comes, the stream held nowhere (card
/// `saving-one-big-picture-asks-for-three-to-four-times-its-size`,
/// 2026-12-26).
void main() {
  const tileSize = 128;
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );

  BitmapSurface celOf(int tileCount) {
    final tiles = <TileCoord, BitmapTile>{};
    for (var i = 0; i < tileCount; i += 1) {
      final pixels = Uint8List(BitmapTile.bytesFor(tileSize));
      for (var p = 3; p < pixels.length; p += 4) {
        pixels[p] = (p + i) & 0xFF;
      }
      tiles[TileCoord(x: i % 4, y: i ~/ 4)] =
          BitmapTile(size: tileSize, pixels: pixels);
    }
    return BitmapSurface(
      canvasSize: const CanvasSize(width: 1024, height: 1024),
      tileSize: tileSize,
      tiles: tiles,
    );
  }

  test('the blob a worker hands back is byte-identical to one made here — '
      'pressed, smaller than the stream it was made of', () async {
    // The road production takes: a worker of its own.
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final surface = celOf(2);
    final inline = AnicelCelBlob.ofSurface(key, surface);
    // Anti-vacuity: this is a real payload, not an empty buffer.
    final stream = celStreamOf(key, surface);
    expect(stream.length, greaterThan(2 * BitmapTile.bytesFor(tileSize)));

    final crossed = await pressedBlobOnAWorker(key, surface);
    final assembled = AnicelCelBlob(crossed.materialize().asUint8List());

    expect(assembled.bytes, inline.bytes);
    expect(
      assembled.bytes.length,
      lessThan(stream.length),
      reason: 'what crosses is the cel pressed, not its stream',
    );
    expect(assembled.codec, inline.codec);
    // And it still reads back as the same picture.
    expect(assembled.decoded((back) => back.tiles.length), surface.tiles.length);
  });

  test('so is one that carries texts, photos and where a file lies: its '
      'plates\' tiles come after the drawing\'s', () async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final ink = tileOf({
      (3, 4): [1, 2, 3, 255],
    });
    final letters = tileOf({
      (9, 9): [7, 7, 7, 128],
    });
    final picture = BitmapSurface(
      canvasSize: celTextTestCanvas,
      tileSize: celTextTestTileSize,
      tiles: {TileCoord(x: 1, y: 1): ink, TileCoord(x: 0, y: 2): letters},
      laidBounds: DirtyRegion(
        left: -5,
        top: 0,
        rightExclusive: 300,
        bottomExclusive: 200,
      ),
    ).withTexts([
      // A plate of a tile the drawing has, and of one of its own.
      textOf(3, words: '글자', plate: {
        TileCoord(x: 0, y: 0): ink,
        TileCoord(x: 1, y: 0): tileOf({
          (0, 0): [9, 8, 7, 255],
        }),
      }),
      textOf(4, words: 'second'),
    ]).withPhotos([photoOf(1, path: 'C:/pool/a.png')]);

    final crossed = await blobPressedOnAWorker(celTextTestKey, picture);

    expect(crossed.bytes, AnicelCelBlob.ofSurface(celTextTestKey, picture).bytes);
    expect(crossed.photoPaths, ['C:/pool/a.png']);
    expect(crossed.toSurface(), picture);
  });
}
