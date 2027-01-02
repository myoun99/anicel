import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';

/// What the pasteboard's wall cuts of a cel can be on the paper: a row moved
/// brings it there. The cut it is in is the one it was, so nothing but the
/// step says its small pictures are others.
///
/// ↩️It said nothing: a panel kept showing what the wall had cut, and after
/// an undo went on without it, till the cut was drawn on (2027-01-02, the
/// count of every step that changes a cel's picture — card
/// a-file-that-lost-a-linked-rows-pictures-gives-them-back).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('🎯the pasteboard taken away, back, and away again: the pictures of '
      'the cut it takes ink from are drawn anew, and no other cut\'s', () {
    late LayerId row;
    final s = sessionOf((s) => row = drawingRow(s, const [0]));
    final cut = s.requireActiveCut;
    final key = s.brushFrameKeyForCut(
      cut,
      row,
      PictureId.first(shownRow(s, row).frames.first.id),
    );
    final store = s.renderCaches.brushFrameStore;
    final inked = aCelFilled(cut.canvasSize, const [90, 0, 0, 255]);
    final past = TileCoord(
      x: cut.canvasSize.width ~/ inked.tileSize + 1,
      y: 0,
    );
    store.storeBakedSurface(
      key,
      inked.putTiles([(coord: past, tile: inked.tiles.values.single)]),
    );
    s.cutVerbs.createCut();
    final pictures = StoryboardCutThumbnailStore(
      render: (_, _, _, _) => throw UnimplementedError(),
      originalSize: () => const Size(16, 9),
      links: () => s.renderCaches.links,
      invalidationHub: s.renderCaches.cacheInvalidationHub,
    );
    addTearDown(pictures.dispose);
    bool isCut() => store.bakedSurfaceOrNull(key)!.tileAt(past) == null;
    expect(isCut(), isFalse, reason: '⛔전제: past the paper, inside the wall');

    for (final (how, press, cutThere) in [
      ('off', () => s.projectSettings.setPasteboardInUse(false), true),
      ('undone', s.undo, false),
      ('redone', s.redo, true),
    ]) {
      final [before, beside] = [
        for (final Cut each in s.activeTrack.cuts)
          pictures.thumbnails.madeOf(each, 0),
      ];
      press();
      expect(isCut(), cutThere, reason: '⛔전제: $how');
      final [now, besideNow] = [
        for (final Cut each in s.activeTrack.cuts)
          pictures.thumbnails.madeOf(each, 0),
      ];
      expect(now, isNot(before), reason: how);
      expect(besideNow, beside, reason: how);
    }
  });
}
