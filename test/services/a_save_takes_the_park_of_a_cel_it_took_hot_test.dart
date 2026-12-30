import 'dart:io';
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
import 'package:anicel/src/services/import/raster_cel_import.dart';
import 'package:anicel/src/services/persistence/compress_in_worker.dart';
import 'package:anicel/src/services/persistence/scratch_file.dart';

import '../helpers/a_room_that_refuses.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/shells_with_no_bytes.dart';

/// 🔬A save pressed each hot cel it wrote, and the parking behind
/// (`parkBehind`) pressed the same unsaved cels, each not knowing of the
/// other: a TVPaint project of 258 MB, 393 cels, saved the moment it
/// opened took 23.5 s, and 0.58 s once its parks had settled (15.1 s;
/// Surface, no window, 2026-12-04, card
/// keep-every-save-light-and-every-file-small). The save takes the park
/// of a cel it took hot ([BrushFrameStore.parkedForSave]) — one press a
/// cel.
///
/// The save's side, the file it writes from those parks, is
/// a_save_writes_the_parks_of_the_cels_an_import_lands_test.dart's.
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

  /// A cel of one tile, drawn on: not of one colour, so its bytes weigh.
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

  late BrushFrameStore store;
  late Map<BrushFrameKey, int> presses;

  setUp(() {
    store = BrushFrameStore(shells: ShellsWithNoBytes()..holds = false);
    final atOnce = BrushFrameStore.parksAtOnce;
    addTearDown(() => BrushFrameStore.parksAtOnce = atOnce);
    presses = {};
    debugPressing = (pressed) => presses[pressed] = (presses[pressed] ?? 0) + 1;
    addTearDown(() => debugPressing = null);
  });

  void land(String frame, int seed) =>
      landImportedCel(store, key(frame), ink(seed));

  test('🚨a save that took a cel hot while it was parked joins that park: '
      'one press, and its file kept for the save till it lets go', () async {
    land('f', 4);
    expect(store.isBeingParked(key('f')), isTrue, reason: '⛔premise');
    final snapshot = store.bakedSnapshotForSave();
    expect(snapshot.hot.containsKey(key('f')), isTrue, reason: '⛔premise');

    final parked = await store.parkedForSave(
      key('f'),
      dirtyTicksAtSnapshot: snapshot.dirtyTicks,
    );

    expect(parked, isNotNull);
    expect(presses, {key('f'): 1});
    // A picture stored over the cel lets its park go — but not the file
    // this save is to read.
    store.storeBakedSurface(key('f'), ink(9));
    await ScratchFile.lettingGo;
    expect(File(parked!.ref.filePath).existsSync(), isTrue);

    parked.letGo();
    await ScratchFile.lettingGo;

    expect(File(parked.ref.filePath).existsSync(), isFalse);
    await store.drainTiering();
  });

  test('one the parking behind has yet to reach is parked by the save as a '
      'lane parks it — its bytes let go — and pressed no more', () async {
    BrushFrameStore.parksAtOnce = 1;
    land('f', 4);
    land('g', 5);
    expect(store.isBeingParked(key('f')), isTrue, reason: '⛔premise');
    expect(store.isBeingParked(key('g')), isFalse, reason: '⛔premise');

    final parked = await store.parkedForSave(
      key('g'),
      dirtyTicksAtSnapshot: store.bakedSnapshotForSave().dirtyTicks,
    );
    await store.drainTiering();

    expect(parked, isNotNull);
    expect(store.isCelCold(key('g')), isTrue);
    expect(store.hotBakedSurfaceOrNull(key('g')), isNull);
    expect(presses, {key('f'): 1, key('g'): 1});
  });

  test('🚨one no lane would press is the save\'s to press: nothing goes to '
      'the room for the everyday save', () async {
    BrushFrameStore.parksAtOnce = 0;
    land('f', 4);
    expect(store.isBeingParked(key('f')), isFalse, reason: '⛔premise');

    final parked = await store.parkedForSave(
      key('f'),
      dirtyTicksAtSnapshot: store.bakedSnapshotForSave().dirtyTicks,
    );

    expect(parked, isNull);
    expect(presses, isEmpty);
    expect(store.coldBakedBytes, 0);
  });

  test('🚨a cel drawn on after the save took it gives the save no park: the '
      'park is the new picture, and the save presses what it took', () async {
    land('f', 4);
    final ticks = store.bakedSnapshotForSave().dirtyTicks;
    store.storeBakedSurface(key('f'), ink(9));
    await store.drainTiering();
    expect(store.isCelParked(key('f')), isTrue, reason: '⛔premise: parked');

    expect(
      await store.parkedForSave(key('f'), dirtyTicksAtSnapshot: ticks),
      isNull,
    );
  });

  test('a cel drawn on while the park the save waits for is pressed gives '
      'the save no park', () async {
    land('f', 4);
    final ticks = store.bakedSnapshotForSave().dirtyTicks;
    final asked = store.parkedForSave(key('f'), dirtyTicksAtSnapshot: ticks);
    store.storeBakedSurface(key('f'), ink(9));

    expect(await asked, isNull);
    await store.drainTiering();
  });

  test('a cel the store let go of after the save took it — the whole store '
      'laid anew under the save — gives it no park', () async {
    BrushFrameStore.parksAtOnce = 1;
    land('f', 4);
    land('g', 5);
    final ticks = store.bakedSnapshotForSave().dirtyTicks;
    parkCold(store, {key('next'): ink(7)});
    expect(store.isBeingParked(key('f')), isTrue, reason: '⛔premise: a lane');
    expect(store.hotBakedSurfaceOrNull(key('g')), isNull, reason: '⛔premise');

    expect(
      await store.parkedForSave(key('g'), dirtyTicksAtSnapshot: ticks),
      isNull,
    );
    expect(presses.containsKey(key('g')), isFalse);
    await store.drainTiering();
  });

  test('a room that refused is asked no more by a save either — no lane '
      'runs: no park, no press', () async {
    refuseTheRoom();
    BrushFrameStore.parksAtOnce = 1;
    land('f', 4);
    await store.drainTiering();
    expect(store.isCelParked(key('f')), isFalse, reason: '⛔premise');
    expect(presses, {key('f'): 1}, reason: '⛔premise: the refused park');

    expect(
      await store.parkedForSave(
        key('f'),
        dirtyTicksAtSnapshot: store.bakedSnapshotForSave().dirtyTicks,
      ),
      isNull,
    );
    expect(presses, {key('f'): 1});
  });
}
