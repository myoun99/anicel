import 'dart:typed_data';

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
import 'package:flutter_test/flutter_test.dart';

import '../helpers/cels_kept_in_a_file.dart';

/// A cel re-keyed away and back — a linked cut deleted and the delete
/// undone, a block carried to another row and back — holding again the
/// very ref it left with, is the cel the file holds under its name: clean,
/// as it was ([BrushFrameStore.rekeyFrames]).
///
/// 🔬Three cuts of S5_BA duplicated, the copies deleted and both undone
/// (card keep-every-save-light-and-every-file-small, 2026-12-13): 124 cels
/// came back dirty, and the save after rewrote them and wrote 61 copies
/// undone besides — the file 199.6 → 246.4 MB, the save 556 ms. With them
/// clean again: 197.4 → 197.4 MB, 47 ms.
void main() {
  const tileSide = defaultCelTileSize;
  const canvas = CanvasSize(width: 2 * tileSide, height: 2 * tileSide);

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  BitmapSurface ink(int shade) => BitmapSurface(
    canvasSize: canvas,
    tileSize: tileSide,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: tileSide,
        // Of two colours: a tile of one holds no block.
        pixels: Uint8List(BitmapTile.bytesFor(tileSide))
          ..fillRange(0, BitmapTile.bytesFor(tileSide), shade)
          ..[1] = shade + 1,
      ),
    },
  );

  test('🎯a cel kept in the file, re-keyed away and back, is clean again '
      'on the ref it left with — the key it visited is the save\'s still', () {
    final store = BrushFrameStore();
    final home = key('home');
    final away = key('away');
    final kept = keepInAFile(store, {home: ink(7)});
    expect(store.dirtyCelKeysSinceSave, isEmpty, reason: '⛔premise');

    store.rekeyFrames([(home, away)]);
    expect(
      store.dirtyCelKeysSinceSave,
      containsAll([home, away]),
      reason: 'away, the file labels its bytes with the name it left',
    );
    store.rekeyFrames([(away, home)]);

    expect(store.dirtyCelKeysSinceSave, {away});
    expect(store.bakedSnapshotForSave().fileRefs[home], same(kept[home]));
  });

  test('a cel drawn on while it was away comes back unsaved', () {
    final store = BrushFrameStore();
    final home = key('home');
    final away = key('away');
    keepInAFile(store, {home: ink(7)});

    store.rekeyFrames([(home, away)]);
    store.storeBakedSurface(away, ink(20));
    store.rekeyFrames([(away, home)]);

    expect(store.dirtyCelKeysSinceSave, contains(home));
  });

  test('another cel re-keyed onto it is not it — its ref names that cel\'s '
      'entry, at the same offset of another file', () {
    final store = BrushFrameStore();
    final home = key('home');
    final away = key('away');
    final other = key('other');
    final kept = keepInAFile(store, {home: ink(7), other: ink(20)});
    expect(
      kept[other]!.dataOffset,
      kept[home]!.dataOffset,
      reason: '⛔premise: the same offset',
    );

    store.rekeyFrames([(home, away)]);
    store.rekeyFrames([(other, home)]);

    expect(store.dirtyCelKeysSinceSave, contains(home));
  });

  test('a copy re-keyed away and back stays unsaved: the ref it holds is '
      'its source\'s entry', () {
    final store = BrushFrameStore();
    final source = key('source');
    final copy = key('copy');
    final away = key('away');
    keepInAFile(store, {source: ink(7)});
    store.copyCel(source, copy);
    expect(store.isCelFileBacked(copy), isTrue, reason: '⛔premise');

    store.rekeyFrames([(copy, away)]);
    store.rekeyFrames([(away, copy)]);

    expect(store.dirtyCelKeysSinceSave, contains(copy));
  });

  test('a cel that went away while a save wrote the file anew comes back '
      'unsaved: the ref it left with reads the file from before', () {
    final store = BrushFrameStore();
    final home = key('home');
    final away = key('away');
    keepInAFile(store, {home: ink(7)});

    final snapshot = store.bakedSnapshotForSave();
    store.rekeyFrames([(home, away)]);
    store.adoptSavedFile({
      for (final cel in snapshot.fileRefs.keys)
        cel: const AnicelCelFileRef(
          filePath: 'written-anew.anicel',
          dataOffset: 0,
          length: 1,
          canvasSize: canvas,
          tileSize: tileSide,
          photoPaths: [],
          showsSomething: true,
        ),
    }, dirtyTicksAtSnapshot: snapshot.dirtyTicks);
    store.rekeyFrames([(away, home)]);

    expect(store.dirtyCelKeysSinceSave, contains(home));
  });

  // 🔬관제 12-16 (card an-edit-can-start-from-an-empty-cel-when-its-room-
  // file-misses-a-read): a rename moves both of a cel's places, so the one
  // it lands on could be kept in the room and the file at once — and a
  // save would read the room while saying the file was lost. It lets what
  // the name kept go first, so the one order ([CelKeptIn.of]) says only
  // where it is kept.
  group('a cel renamed onto one kept elsewhere is kept where it was alone',
      () {
    /// [store] with a cel kept in the file ('file') and one parked in the
    /// run's room ('room'), drawn on — and one drawn after it, kept hot.
    Future<BrushFrameStore> keptBoth() async {
      final store = BrushFrameStore();
      keepInAFile(store, {key('file'): ink(7), key('room'): ink(9)});
      store
        ..hotCelByteBudget = 0
        ..storeBakedSurface(key('room'), ink(11))
        ..storeBakedSurface(key('last'), ink(13));
      await store.drainCooling();
      return store;
    }

    /// Where [cel] is kept in [store]: in the room, in the file.
    (bool, bool) keptAt(BrushFrameStore store, BrushFrameKey cel) {
      final kept = store.bakedSnapshotForSave();
      return (kept.cold.containsKey(cel), kept.fileRefs.containsKey(cel));
    }

    test('a park renamed onto a stretch of the file', () async {
      final store = await keptBoth();
      expect(keptAt(store, key('room')), (true, false), reason: '⛔premise');
      expect(keptAt(store, key('file')), (false, true), reason: '⛔premise');

      store.rekeyFrames([(key('room'), key('file'))]);

      expect(keptAt(store, key('file')), (true, false));
      expect(keptAt(store, key('room')), (false, false));
    });

    test('a stretch of the file renamed onto a park', () async {
      final store = await keptBoth();
      expect(keptAt(store, key('room')), (true, false), reason: '⛔premise');
      expect(keptAt(store, key('file')), (false, true), reason: '⛔premise');

      store.rekeyFrames([(key('file'), key('room'))]);

      expect(keptAt(store, key('room')), (false, true));
      expect(keptAt(store, key('file')), (false, false));
    });
  });
}
