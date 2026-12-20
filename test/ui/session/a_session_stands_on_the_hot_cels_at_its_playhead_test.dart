import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show coveringDrawingBlockAt;
import 'package:anicel/src/native/tiles_stood_on.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/an_empty_drawing_row.dart';

/// 🚨THE HOT CELS OF THE FRAME A PROJECT'S CANVAS STANDS ON ARE WHAT IT
/// STANDS ON (card cel-originals-are-held-twice-in-ram-and-on-the-gpu,
/// 2026-11-20 — `TilesStoodOn` has why): every cel the picture it shows is
/// stacked of, its ghosts among them where they lie in place, where that cel
/// is hot — read where the playhead is when it is asked, whatever showed the
/// frame, and no more once the project is closed.
///
/// What a full pool does with the answer is the ledger's
/// (a_full_pool_leaves_the_tiles_stood_on_their_slots_test.dart), and what
/// the hot budget does the store's
/// (a_cel_a_canvas_stands_on_is_not_cooled_test.dart).
void main() {
  // The app's own list: other projects of this isolate may stand in it, so
  // each tile is asked for by name.
  bool stoodOn(BitmapTile tile) =>
      TilesStoodOn.app.keysNow().contains(tile.pixelsKey);

  FrameId celAt(EditorSessionManager session, LayerId layerId, int frame) =>
      coveringDrawingBlockAt(
        session.requireActiveCut.layers.byId(layerId)!.timeline,
        frame,
      )!.frameId;

  /// The one tile of the cel of [layerId] at [frame], made hot — one pixel
  /// of it inked by [alpha].
  BitmapTile hotAt(
    EditorSessionManager session,
    LayerId layerId,
    int frame, {
    int alpha = 255,
  }) {
    final cut = session.requireActiveCut;
    final tile = aTileOfTheAppsSide((bytes) => bytes[3] = alpha);
    session.renderCaches.brushFrameStore.storeBakedSurface(
      session.brushFrameKeyForCut(
        cut,
        layerId,
        PictureId.first(celAt(session, layerId, frame)),
      ),
      BitmapSurface(
        canvasSize: cut.canvasSize,
        tiles: {TileCoord(x: 0, y: 0): tile},
      ),
    );
    return tile;
  }

  /// A project whose row A holds cels at 0 and 3 (a frame long each) and
  /// whose row B, above it, holds one at 3 — every one hot; standing on A
  /// at 0.
  ({
    EditorSessionManager session,
    BitmapTile a0,
    BitmapTile a3,
    BitmapTile b3,
  })
  threeHotCels() {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    session.createDrawingAtCurrentFrame();
    final a = session.activeLayer!.id;
    session.selectFrameIndex(3);
    session.createDrawingAtCurrentFrame();
    addAnEmptyDrawingRow(session);
    final b = session.activeLayer!.id;
    session.createDrawingAtCurrentFrame();
    session.selectLayer(a);
    final cels = (
      session: session,
      a0: hotAt(session, a, 0),
      a3: hotAt(session, a, 3),
      b3: hotAt(session, b, 3),
    );
    session.selectFrameIndex(0);
    return cels;
  }

  test('🚨a project stands on the hot cels its frame shows — every row\'s, '
      'and no other frame\'s', () {
    final (:session, :a0, :a3, :b3) = threeHotCels();
    addTearDown(session.dispose);

    expect([stoodOn(a0), stoodOn(a3), stoodOn(b3)], [true, false, false]);
  });

  test('🚨gone to another frame it stands on that one\'s, with no word to '
      'anyone — and on none where the frame shows no cel', () {
    final (:session, :a0, :a3, :b3) = threeHotCels();
    addTearDown(session.dispose);

    session.selectFrameIndex(3);
    expect([stoodOn(a0), stoodOn(a3), stoodOn(b3)], [false, true, true]);

    session.selectFrameIndex(1);
    expect([stoodOn(a0), stoodOn(a3), stoodOn(b3)], [false, false, false]);
  });

  // Card a-stroke-stalls-a-tenth-of-a-second-at-the-lowest-allowance
  // (2026-12-20): a stroke's step is patched into the picture that holds the
  // ghosts too, and asks for every tile under it.
  test('🚨the ghosts laid in its frame\'s picture are stood on as the rows '
      'are — and not where they lie over it, a picture no step goes into', () {
    final (:session, :a0, :a3, :b3) = threeHotCels();
    addTearDown(session.dispose);
    session.onionSkin.toggleLayerOnionSkin(session.activeLayer!.id);
    expect(
      session.onionSkin.settings.value.placement,
      OnionSkinPlacement.inPlace,
      reason: '⛔premise',
    );

    expect([stoodOn(a0), stoodOn(a3), stoodOn(b3)], [true, true, false]);

    session.onionSkin.settings.value = session.onionSkin.settings.value
        .copyWith(placement: OnionSkinPlacement.onTop);
    expect([stoodOn(a0), stoodOn(a3), stoodOn(b3)], [true, false, false]);
  });

  test('a hidden row\'s cel is not stood on: no step is made of it, nor does '
      'a pen come down on it', () {
    final (:session, :a0, a3: _, b3: _) = threeHotCels();
    addTearDown(session.dispose);
    expect(stoodOn(a0), isTrue, reason: '⛔premise');

    session.layerSwitches.toggleLayerVisibility(session.activeLayer!.id);

    expect(stoodOn(a0), isFalse);
  });

  test('a cel with no ink left is stood on still: its tiles are what the next '
      'stroke lands over', () {
    final (:session, a0: _, a3: _, b3: _) = threeHotCels();
    addTearDown(session.dispose);

    final cleared = hotAt(session, session.activeLayer!.id, 0, alpha: 0);

    expect(stoodOn(cleared), isTrue);
  });

  test('a cel that is hot no more is stood on no more', () {
    final (:session, :a0, a3: _, b3: _) = threeHotCels();
    addTearDown(session.dispose);
    expect(stoodOn(a0), isTrue, reason: '⛔premise');

    final again = hotAt(session, session.activeLayer!.id, 0);

    expect([stoodOn(a0), stoodOn(again)], [false, true]);
  });

  test('🚨a project closed stands on nothing, and is asked no more', () {
    final (:session, :a0, a3: _, b3: _) = threeHotCels();
    final canvas = session.editingCanvas;
    expect(stoodOn(a0), isTrue, reason: '⛔premise');
    expect(TilesStoodOn.app.debugStands(canvas), isTrue);

    session.dispose();

    expect(stoodOn(a0), isFalse);
    // ⛔Not left to its emptied store to answer nothing: a full pool
    // would ask a closed project where it stands at every store.
    expect(TilesStoodOn.app.debugStands(canvas), isFalse);
  });
}
