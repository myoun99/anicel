import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart';
import 'package:anicel/src/services/persistence/compress_in_worker.dart';
import 'package:anicel/src/services/persistence/scratch_file.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🔬A save begun while an import's cels were parked behind pressed each
/// cel it took hot, and the parking behind pressed the same cels again: a
/// TVPaint project of 258 MB, 393 cels, saved the moment it opened took
/// 23.5 s, and 0.58 s once its parks had settled (15.1 s; Surface, no
/// window, 2026-12-04, card keep-every-save-light-and-every-file-small).
/// The save writes the park of each — one press a cel, by whichever road
/// the save writes.
///
/// The store's side, which park is the save's, is
/// a_save_takes_the_park_of_a_cel_it_took_hot_test.dart's.
void main() {
  // The session warms playback's rows in the quiet the save leaves it, and
  // a row asks the binding for the quiet it takes its turn in.
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (:road, :savedBefore) in [
    (road: 'the whole write of a first save', savedBefore: false),
    (road: 'an append onto its file', savedBefore: true),
  ]) {
    test('🚨a save begun as an import lands its cels presses each once — '
        '$road writes the parks the parking behind presses', () async {
      final atOnce = BrushFrameStore.parksAtOnce;
      addTearDown(() => BrushFrameStore.parksAtOnce = atOnce);
      BrushFrameStore.parksAtOnce = 1;
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final store = s.renderCaches.brushFrameStore;
      final path = '${_scratch().path}/landed.anicel';
      final cels = [for (var i = 0; i < 6; i += 1) _celInANewCut(s)];
      if (savedBefore) {
        await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
        await store.drainTiering();
      }
      final canvasSize = s.requireActiveCut.canvasSize;
      final presses = <BrushFrameKey, int>{};
      var saving = false;
      final pressedWhileSaving = <BrushFrameKey>{};
      debugPressing = (key) {
        presses[key] = (presses[key] ?? 0) + 1;
        if (saving) {
          pressedWhileSaving.add(key);
        }
      };
      addTearDown(() => debugPressing = null);
      for (final (seed, cel) in cels.indexed) {
        landImportedCel(store, cel, _ink(canvasSize, seed + 3));
      }

      saving = true;
      await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
      saving = false;
      await store.drainTiering();

      expect(
        pressedWhileSaving,
        isNotEmpty,
        reason: '⛔premise: the parking behind was not done as the save began',
      );
      expect(presses.keys, containsAll(cels));
      expect(presses.values.toSet(), {1}, reason: 'one press a cel');
      for (final cel in cels) {
        expect(store.isCelFileBacked(cel), isTrue);
        expect(store.dirtyCelKeysSinceSave, isNot(contains(cel)));
      }
      await ScratchFile.lettingGo;
      expect(
        store.coldBakedBytes,
        0,
        reason: 'the parks the save wrote are the file\'s now, and go',
      );
      final reopened = await openedSession(path);
      addTearDown(reopened.dispose);
      for (final (seed, cel) in cels.indexed) {
        expect(
          reopened.renderCaches.brushFrameStore
              .bakedSurfaceOrNull(cel, read: CelRead.look)
              ?.tiles[_origin]
              ?.pixels,
          _ink(canvasSize, seed + 3).tiles[_origin]!.pixels,
          reason: 'cel $seed, as it landed',
        );
      }
    });
  }
}

final _origin = TileCoord(x: 0, y: 0);

Directory _scratch() {
  final folder = Directory.systemTemp.createTempSync('save-writes-parks');
  deleteAfterSessionEnds(folder);
  return folder;
}

/// A new cut with a drawing on its current frame — the cel's key.
BrushFrameKey _celInANewCut(EditorSessionManager s) {
  s.cutVerbs.createCut();
  s.createDrawingAtCurrentFrame();
  final selection = s.editingCanvas.activeBrushEditorSelection!;
  return s.brushFrameKeyForCut(
    s.requireActiveCut,
    selection.layerId,
    selection.pictureId,
  );
}

/// A cel of one tile, drawn on: not of one colour, so its bytes weigh.
BitmapSurface _ink(CanvasSize canvasSize, int seed) {
  final pixels = Uint8List(BitmapTile.bytesFor(defaultCelTileSize));
  for (var i = 0; i < pixels.length; i += 4) {
    pixels[i] = (seed * 20 + i ~/ 4) % 251;
    pixels[i + 3] = 255;
  }
  return BitmapSurface(
    canvasSize: canvasSize,
    tileSize: defaultCelTileSize,
    tiles: {
      _origin: BitmapTile(size: defaultCelTileSize, pixels: pixels),
    },
  );
}
