import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart' show standUpTheCanvasOn;
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/pill_row_clipboard.dart';
import '../../helpers/tiles_on_the_engine.dart';

/// 🔎clipboard-held-pictures-uncounted (2026-09-26): a copy holds its cels'
/// pictures by value, and a picture the clipboard alone holds — its source
/// drawn over since — was in no row of the census, so the panel read it out
/// as the engine's.
void main() {
  // The census reads the image cache, and that needs a binding.
  TestWidgetsFlutterBinding.ensureInitialized();
  late EditorSessionManager session;
  late BrushFrameKey drawn;
  late BitmapSurface picture;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
    drawOnCurrentFrame(session);
    final selection = session.editingCanvas.activeBrushEditorSelection!;
    drawn = session.brushFrameKeyForCut(
      session.requireActiveCut,
      selection.layerId,
      selection.pictureId,
    );
    picture = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(drawn)!;
    // Its copy come, as once the hand rests: a tile the engine alone holds
    // weighs nothing here (`BitmapTile.ownBytes`), and these weigh what a
    // copy keeps.
    theCopiesComeOf([picture]);
  });

  int drawingsRow(List<EditorSessionManager> sessions) => collectMemoryCensus(
    sessions,
  ).items.firstWhere((item) => item.id == 'drawings').bytes;

  int storesHold(EditorSessionManager session) =>
      session.renderCaches.brushFrameStore.hotBakedBytes +
      session.renderCaches.brushFrameStore.reclaimableViewBytes;

  /// The source drawn over: every tile of [picture] replaced by one the
  /// clipboard does not hold.
  BitmapSurface drawOver() {
    final over = BitmapSurface(
      canvasSize: picture.canvasSize,
      tileSize: picture.tileSize,
      tiles: {
        for (final coord in picture.tiles.keys)
          coord: BitmapTile(
            size: picture.tileSize,
            pixels: Uint8List(picture.tileSize * picture.tileSize * 4)
              ..fillRange(0, 4, 0xFF),
          ),
      },
    );
    session.renderCaches.brushFrameStore.storeBakedSurface(drawn, over);
    return over;
  }

  test('a copy whose source stands untouched adds nothing — it shares every '
      'tile with it', () {
    copyRowsWithThePill(session);
    expect(
      session.appClipboard.heldPictures,
      contains(same(picture)),
      reason: 'fixture premise: the copy holds the picture',
    );

    expect(drawingsRow([session]), storesHold(session));
  });

  test('drawn over, the source lets go and the copy alone holds what it '
      'took — counted', () {
    copyRowsWithThePill(session);
    final over = drawOver();
    final kept = picture.bytesNotSharedWith(over);
    expect(kept, greaterThan(0), reason: 'fixture premise');

    expect(drawingsRow([session]), storesHold(session) + kept);
  });

  test('🗣️유저 2027-01-01, 「복사한 당시를 따로 드는게」: a pixel copy\'s pictures '
      'are weighed as the other boards\' are — nothing while the source '
      'stands, what it alone holds once drawn over', () {
    session.pixelEditing.coordinator ?? standUpTheCanvasOn(session, drawn);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    expect(
      session.appClipboard.heldPictures,
      [same(picture)],
      reason: '⛔premise',
    );
    expect(drawingsRow([session]), storesHold(session));

    final over = drawOver();

    expect(
      drawingsRow([session]),
      storesHold(session) + picture.bytesNotSharedWith(over),
    );
  });

  test('what is in hand, held by the app\'s one board for two open '
      'projects, is counted once', () {
    final other = EditorSessionManager(
      initialProject: createDefaultProject(),
      appClipboard: session.appClipboard,
    );
    addTearDown(other.dispose);
    copyRowsWithThePill(session);
    session.clipboard.copyFrameAtCurrentFrame();
    expect(
      session.appClipboard.heldPictures.where((held) => identical(
        held,
        picture,
      )),
      hasLength(1),
      reason: 'fixture premise: ONE copy is in hand — the frame copy let '
          'the rows go (I-77), where both boards used to hold the picture',
    );
    final over = drawOver();

    expect(
      drawingsRow([session, other]),
      storesHold(session) + storesHold(other) + picture.bytesNotSharedWith(over),
    );
  });

  /// Handwriting under the block in hand, on the conte: [written]'s way
  /// back to it, the block's own drawing beside it untouched.
  ({BrushFrameKey key, BitmapSurface written}) writeUnderTheBlock() {
    final cut = session.requireActiveCut;
    final layer = cut.layers.firstWhere(
      (layer) => layer.id == session.activeLayerId,
    );
    session.cutCommandCoordinator.updateExposureMemo(
      cutId: cut.id,
      layerId: layer.id,
      blockStartIndex: layer.timeline.keys.first,
      memo: const ExposureMemo(inkId: 'ink'),
    );
    final key = conteInkRowKey(cut.id, 'ink');
    final written = BitmapSurface(
      canvasSize: picture.canvasSize,
      tileSize: picture.tileSize,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: picture.tileSize,
          pixels: Uint8List(picture.tileSize * picture.tileSize * 4)
            ..fillRange(0, 4, 0xFF),
        ),
      },
    );
    session.renderCaches.conteInkRowStore.storeBakedSurface(key, written);
    return (key: key, written: written);
  }

  /// Copies the block in hand, SELECTED: standing on it copies a comma of
  /// its drawing, which brings no handwriting (F-152).
  void copyTheBlock() {
    final row = session.activeLayer!;
    final block = row.timeline.entries.first;
    session.frameRangeSelection.value = TimelineFrameRangeSelection(
      layerId: row.id,
      startIndex: block.key,
      endIndexExclusive: block.key + block.value.length!,
    );
    session.clipboard.copyFrameAtCurrentFrame();
  }

  for (final (of, copy, letGo) in [
    (
      'a block',
      copyTheBlock,
      () => session.appClipboard.frames.letGo(),
    ),
    (
      'a row',
      () => copyRowsWithThePill(session),
      () => session.appClipboard.layers.letGo(),
    ),
  ]) {
    test('🚨the handwriting under $of, wiped since, is held by the copy '
        'alone — counted', () {
      final (:key, :written) = writeUnderTheBlock();
      copy();
      session.renderCaches.conteInkRowStore.storeBakedSurface(
        key,
        BitmapSurface(
          canvasSize: written.canvasSize,
          tileSize: written.tileSize,
        ),
      );

      final held = drawingsRow([session]);
      letGo();

      expect(
        held - drawingsRow([session]),
        BitmapTile.bytesFor(picture.tileSize),
      );
    });
  }

  test('⛔handwriting is no picture for the other programs — a block with '
      'nothing drawn on it has none', () {
    writeUnderTheBlock();
    final wiped = BitmapSurface(
      canvasSize: picture.canvasSize,
      tileSize: picture.tileSize,
    );
    // Both, as an edit that wipes a cel lands.
    session.renderCaches.brushFrameStore
      ..storeRebuiltDisplayCache(key: drawn, previewSurface: wiped)
      ..storeBakedSurface(drawn, wiped);
    copyTheBlock();

    expect(session.appClipboard.heldPictures, isNotEmpty);
    expect(session.appClipboard.frames.pictureForOthers, isNull);
  });

  test('🚨a tile of one colour the copy alone holds adds nothing — it '
      'holds no block of its own (`BitmapTile.ownBytes`)', () {
    final store = session.renderCaches.brushFrameStore;
    final free = [
      for (var x = 0; x < 8; x += 1) TileCoord(x: x, y: 0),
    ].firstWhere((coord) => !picture.tiles.containsKey(coord));
    store.storeBakedSurface(
      drawn,
      picture.putTiles([
        (
          coord: free,
          tile: BitmapTile.ofOneColour(
            size: picture.tileSize,
            word: 0x00ffffff,
          ),
        ),
      ]),
    );
    picture = store.bakedSurfaceOrNull(drawn)!;
    copyRowsWithThePill(session);
    final over = drawOver();
    final kept = picture.bytesNotSharedWith(over);
    expect(
      kept,
      (picture.tiles.length - 1) * BitmapTile.bytesFor(picture.tileSize),
      reason: 'fixture premise: every tile but the one of one colour',
    );

    expect(drawingsRow([session]), storesHold(session) + kept);
  });
}
