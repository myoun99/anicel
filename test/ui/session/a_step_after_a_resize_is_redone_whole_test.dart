import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// A step that laid a picture on a cut after a resize of it, undone with the
/// resize and redone with it, shows the picture it laid (2026-12-31, found
/// by verbs in any order: the picture was gone, and from the file with the
/// next save — `BrushFrameStore.restoreBakedForCut`).
void main() {
  const small = CanvasSize(width: 320, height: 180);
  const large = CanvasSize(width: 3200, height: 1800);

  /// What every row of the cut stood on shows, by row and frame.
  Map<(LayerId, int), BitmapSurface?> shown(EditorSessionManager s) => {
    for (final row in s.layers)
      for (final MapEntry(key: frame, value: block) in row.timeline.entries)
        if (block.frameId case final cel?)
          (row.id, frame): s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
            s.brushFrameKeyForCut(
              s.requireActiveCut,
              row.id,
              PictureId.first(cel),
            ),
            read: CelRead.look,
          ),
  };

  final laying = <String, void Function(EditorSessionManager s)>{
    'a block copied': (s) => s.frameVerbs.duplicateActiveBlock(linked: false),
    'a row copied': (s) => s.layerVerbs.duplicateActiveLayer(),
    'a row pasted': (s) {
      copyRowsWithThePill(s);
      pasteWithThePill(s);
    },
  };

  for (final MapEntry(key: name, value: lay) in laying.entries) {
    for (final anchor in [
      CanvasResizeAnchor.topLeft,
      CanvasResizeAnchor.bottomRight,
    ]) {
      for (final cooled in [false, true]) {
        test('🎯$name on a paper grown from its ${anchor.name}'
            '${cooled ? ', its pictures let go of memory' : ''}', () async {
          late LayerId row;
          final s = sessionOf((s) => row = drawingRow(s, [2]));
          final cut = s.requireActiveCut.id;

          /// The canvas at the cut's paper, as its host stands it after each
          /// press (`MainCanvasBrushHost.didUpdateWidget`).
          void canvasFollows() => s.pixelEditing.coordinator!.resizeCanvas(
            s.requireActiveCut.canvasSize,
            cutId: cut,
          );
          s.cutVerbs.resizeActiveCutCanvas(
            small,
            anchor: CanvasResizeAnchor.topLeft,
          );
          canvasFollows();
          final from = s.historyManager.undoCount;
          final before = shown(s);
          s.cutVerbs.resizeActiveCutCanvas(large, anchor: anchor);
          canvasFollows();

          // Ink past what the small paper's pasteboard holds.
          s
            ..selectLayer(row)
            ..selectFrameIndex(2);
          final key = s.brushFrameKeyForCut(
            s.requireActiveCut,
            row,
            PictureId.first(shownRow(s, row).timeline[2]!.frameId!),
          );
          final store = s.renderCaches.brushFrameStore;
          final near = store.bakedSurfaceOrNull(key)!;
          final far = near.putTiles([(
            coord: TileCoord(x: large.width ~/ near.tileSize - 1, y: 1),
            tile: near.tiles.values.first,
          )]);
          store.storeBakedSurface(key, far);
          lay(s);
          canvasFollows();
          store.storeBakedSurface(key, near);
          final to = s.historyManager.undoCount;
          final laid = shown(s);
          expect(
            laid.values.where((picture) => picture == far),
            hasLength(1),
            reason: '⛔전제: the copy holds the far ink',
          );

          for (var again = 0; again < 2; again += 1) {
            if (cooled) {
              await letGoOfMemory(s);
              expect(store.coldBakedBytes, greaterThan(0), reason: '⛔전제');
            }
            while (s.historyManager.undoCount > from) {
              s.undo();
              canvasFollows();
            }
            expect(shown(s), before);
            while (s.historyManager.undoCount < to) {
              s.redo();
              canvasFollows();
            }
            expect(shown(s), laid);
          }

          // What the later step drew steps aside, and nothing else — and
          // nothing waits for a redo there is not.
          List<BrushFrameKey> aside() =>
              store.celKeysOfCut(const CutId('aside'));
          while (s.historyManager.undoCount > from) {
            s.undo();
          }
          expect(aside(), hasLength(laid.length - before.length));
          s.cutVerbs.renameActiveCut('another step');
          expect(s.historyManager.canRedo, isFalse, reason: '⛔전제');
          expect(aside(), isEmpty);
        });
      }
    }
  }
}
