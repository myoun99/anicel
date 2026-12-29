import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';

/// R7q2 (유저 08-18: 「치유가 가볍게 가능하다면 해도 됨」): opening a file
/// heals cels whose stored canvas size disagrees with their cut — the
/// pre-R7 resize could leave 겸용 or unselected cuts' cels at a stale
/// size, and a save preserved the mismatch (which displays as EMPTY and
/// turns into permanent loss on the first stroke). A healthy file walks
/// one map and pays nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a load crops mismatched cels to their cut size and marks the '
      'session unsaved; a healthy file loads untouched', () async {
    final dir = Directory.systemTemp.createTempSync('anicel-load-heal');
    deleteAfterSessionEnds(dir);
    final path = '${dir.path}/heal.anicel';

    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    // A picture its row lists — one no row lists is not written (keep
    // card -Q3).
    s.createDrawingAtCurrentFrame();
    final cut = s.requireActiveCut;
    final originalSize = cut.canvasSize;
    final selection = s.editingCanvas.activeBrushEditorSelection!;
    final key = s.brushFrameKeyForCut(
      cut,
      selection.layerId,
      selection.pictureId,
    );
    const tileSide = defaultCelTileSize;
    final pixels = Uint8List(BitmapTile.bytesFor(tileSide));
    pixels[3] = 255;
    s.renderCaches.brushFrameStore.storeBakedSurface(
      key,
      BitmapSurface(canvasSize: originalSize, tileSize: tileSide).putTiles([
        (
          coord: TileCoord(x: 0, y: 0),
          tile: BitmapTile(size: tileSide, pixels: pixels),
        ),
      ]),
    );
    // The corruption vector: a DIRECT model-size write (what the pre-R7
    // split effectively did to cuts whose raster half was skipped).
    s.repository.updateCutCanvasSize(
      cutId: cut.id,
      canvasSize: const CanvasSize(width: 640, height: 360),
    );
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);

    final loaded = await openedSession(path);
    addTearDown(loaded.dispose);

    final healed = loaded.renderCaches.brushFrameStore.bakedSurfaceOrNull(key)!;
    expect(
      healed.canvasSize,
      const CanvasSize(width: 640, height: 360),
      reason: 'the load applied the resize\'s own cut-scoped crop — the '
          'cel no longer displays as EMPTY and cannot be silently '
          'overwritten by a blank-seeded first stroke',
    );
    expect(
      loaded.projectFile.hasUnsavedChanges,
      isTrue,
      reason: 'the repaired truth differs from the file — it wants a save',
    );

    // A healthy round-trip stays untouched and clean.
    await loaded.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    final clean = await openedSession(path);
    addTearDown(clean.dispose);
    expect(clean.projectFile.hasUnsavedChanges, isFalse);
  });

  /// A project saved with one drawing kept at a size its cut no longer has:
  /// where it is, and the drawing.
  Future<({String path, BrushFrameKey cel})> savedStale() async {
    final dir = Directory.systemTemp.createTempSync('anicel-load-heal');
    deleteAfterSessionEnds(dir);
    final path = '${dir.path}/heal.anicel';
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.createDrawingAtCurrentFrame();
    final cut = s.requireActiveCut;
    final selection = s.editingCanvas.activeBrushEditorSelection!;
    final cel = s.brushFrameKeyForCut(
      cut,
      selection.layerId,
      selection.pictureId,
    );
    s.renderCaches.brushFrameStore.storeBakedSurface(
      cel,
      aCelOfManyColours(cut.canvasSize, 5),
    );
    s.repository.updateCutCanvasSize(
      cutId: cut.id,
      canvasSize: const CanvasSize(width: 640, height: 360),
    );
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    return (path: path, cel: cel);
  }

  test('🚨one torn past its head stops no open: it is told unread', () async {
    final (:path, :cel) = await savedStale();
    final entry = parseAnicelZipLayoutFile(
      path,
    ).entryNamed(anicelCelEntryName(cel))!;
    final bytes = File(path).readAsBytesSync();
    final head = AnicelCelBlob.headerLengthOf(
      Uint8List.sublistView(bytes, entry.dataOffset),
    );
    File(path).writeAsBytesSync(
      bytes..fillRange(
        entry.dataOffset + head,
        entry.dataOffset + entry.length,
        0,
      ),
    );

    // ⛔Mutation: the refusal let out of the pass → the whole project does
    // not open for one drawing.
    final loaded = await openedSession(path);
    addTearDown(loaded.dispose);

    final store = loaded.renderCaches.brushFrameStore;
    expect(store.celsRefusedThisMoment, [cel]);
    expect(store.unreadNow(cel).why, CelReadMiss.torn);
  });

  // ⛔Mutation: passed over as a torn one is → read a moment later at the
  // size its cut no longer has, blank, and lost to the first stroke (D5).
  test('⛔one its file refuses this moment stops the open, as a file that '
      'would not read does', () async {
    final (:path, cel: _) = await savedStale();
    // The open's own reads are a worker's: what is refused is the heal's.
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    AppFile.debugWaitsHere = (asked) {
      if (asked == path) {
        throw FileSystemException('held by another program', asked);
      }
    };
    addTearDown(() => AppFile.debugWaitsHere = null);

    await expectLater(
      openedSession(path),
      throwsA(isA<CelUnreadableNow>()),
    );
  });
}
