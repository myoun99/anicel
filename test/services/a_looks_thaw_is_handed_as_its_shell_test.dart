import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/cel_looks.dart';

import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/shells_with_no_bytes.dart';

/// 🚨Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
/// (관제 2026-12-03, D′): what a look thaws of a kept cel off the UI thread
/// (`BrushFrameStore.lookAhead`) is handed as the shell the engine stored
/// of it — its bytes given back by hand, no byte of it here — where the
/// engine stores it; adopted as ever where it does not. How the engine's
/// ledger stores it is the ledger's
/// (a_looks_thaw_stored_as_a_shell_gives_its_blocks_back_test.dart).
///
/// Here a keeper whose shells hold no bytes: a tile of one reads what the
/// engine holds of it, or — its slot gone — its cel's kept bytes again.
void main() {
  const canvasSize = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );
  final origin = TileCoord(x: 0, y: 0);

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  /// A cel of one tile, drawn on: not of one colour, so it is laid in a
  /// block.
  BitmapSurface ink(int seed) {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = (seed * 20 + i ~/ 4) % 251;
      pixels[i + 3] = 255;
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: defaultCelTileSize,
      tiles: {origin: BitmapTile(size: defaultCelTileSize, pixels: pixels)},
    );
  }

  Uint8List pixelsOf(int seed) => ink(seed).tiles[origin]!.pixels;

  late ShellsWithNoBytes engine;
  late BrushFrameStore store;

  setUp(() {
    engine = ShellsWithNoBytes()..storesLaid = true;
    store = BrushFrameStore(shells: engine);
    keepInAFile(store, {key('f'): ink(4)});
  });

  Future<BitmapSurface> aLookAt(String frame) async =>
      (await store.lookAhead(key(frame), canvasSize: canvasSize))!;

  test('🚨a look\'s thaw is the shell the engine stored of it — no byte of '
      'it here, its pixels the cel\'s', () async {
    final looked = await aLookAt('f');

    expect(engine.storedLaid, [1]);
    final tile = looked.tiles[origin]!;
    expect(tile.hasItsBytesHere, isFalse);
    expect(tile.isOnEngine, isTrue);
    expect(tile.pixels, pixelsOf(4));
    expect(engine.readsOfTheKept, 0, reason: 'read from its slot');
    expect(store.hotBakedSurfaceOrNull(key('f')), isNull, reason: 'a look');
  });

  test('where the engine stores none of it, it is adopted as ever', () async {
    engine.takes = false;

    final looked = await aLookAt('f');

    expect(engine.storedLaid, isEmpty);
    expect(looked.tiles[origin]!.hasItsBytesHere, isTrue);
    expect(looked.tiles[origin]!.pixels, pixelsOf(4));
  });

  // 🔬The Surface, a copy of S5_BA v41 opened (캔버스 베이스 2026-12-04):
  // looks that ran before the engine's ledger was opened had their tiles
  // laid in place and copied each on the UI thread as it was adopted.
  test('🚨where the engine stores no laid tile of its size, it is thawed as '
      'a use is — handed to the engine not at all, its tiles adopted',
      () async {
    engine.storesLaid = false;

    final looked = await aLookAt('f');

    expect(engine.laidHandedOver, 0);
    expect(looked.tiles[origin]!.hasItsBytesHere, isTrue);
    expect(looked.tiles[origin]!.pixels, pixelsOf(4));
    expect(store.hotBakedSurfaceOrNull(key('f')), isNull, reason: 'a look');
  });

  group('🚨a slot of it the engine lets go', () {
    test('leaves no other look handed it where it is whole no more: the '
        'next thaws the cel again', () async {
      final looked = await aLookAt('f');
      engine.whole = false;

      engine.losts.last();

      expect(await aLookAt('f'), isNot(same(looked)));
      expect(engine.storedLaid, [1, 1]);
    });

    test('and one whole still is handed it, as before', () async {
      final looked = await aLookAt('f');

      engine.losts.last();

      expect(await aLookAt('f'), same(looked));
      expect(engine.storedLaid, [1]);
    });
  });

  group('🚨the looks stand on what they hold', () {
    bool standsOn(CelLooks looks, BitmapTile tile) => engine.stands.any(
      (stand) =>
          identical(stand.looks, looks) &&
          stand.tiles().any((each) => identical(each, tile)),
    );

    test('what a frame reads ahead, for as long as that frame holds it — '
        'the looks gone on two frames', () async {
      final looks = CelLooks(store);
      final mine = await looks.ahead([key('f')], canvasSize: canvasSize);
      final tile = mine.surfaces.single.tiles[origin]!;

      looks
        ..nextFrame()
        ..nextFrame();

      expect(standsOn(looks, tile), isTrue);
      expect(mine.surfaces, isNotEmpty, reason: 'the frame holds it still');
    });

    test('this frame\'s and the frame before\'s, and none it let go', () {
      final looks = CelLooks(store);
      final tile = looks
          .surfaceOf(key('f'), canvasSize: canvasSize)!
          .tiles[origin]!;
      expect(standsOn(looks, tile), isTrue);

      looks.nextFrame();
      expect(standsOn(looks, tile), isTrue, reason: 'the frame before\'s');

      looks.nextFrame();
      expect(standsOn(looks, tile), isFalse);
    });
  });

  test('🚨a use takes it as its shell, its tile written down: the cel drawn '
      'on after, the tile still reads what it was', () async {
    final looked = await aLookAt('f');
    final tile = looked.tiles[origin]!;

    expect(store.bakedSurfaceOrNull(key('f')), same(looked));
    expect(store.tilesWrittenDown, 1);

    store.storeBakedSurface(key('f'), ink(9));
    engine.slots = false;

    expect(tile.pixels, pixelsOf(4), reason: 'held on in the room');
    expect(tile.hasItsBytesHere, isFalse);
  });
}
