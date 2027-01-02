import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/give_cel_pictures_command.dart';
import 'package:anicel/src/services/playback/editor_cache_invalidation_hub.dart';

import '../../helpers/a_cel_of_one_tile.dart';

/// A picture two rows lost goes to both: the one there is moves to the last
/// that asks and is copied to the others, and an undo has it where it was.
void main() {
  BrushFrameKey key(String row, String cel) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(row),
    pictureId: PictureId.first(FrameId(cel)),
  );

  test('🎯each that asks for it has it, on its own paper', () {
    const small = CanvasSize(width: 320, height: 180);
    const large = CanvasSize(width: 640, height: 360);
    final store = BrushFrameStore()
      ..storeBakedSurface(key('a', '1'), aCelFilled(small, [10, 0, 0, 255]))
      ..storeBakedSurface(key('a', '2'), aCelFilled(small, [20, 0, 0, 255]));
    (int, CanvasSize)? shown(String row, String cel) {
      final surface = store.bakedSurfaceOrNull(key(row, cel));
      final tile = surface?.tileAt(TileCoord(x: 0, y: 0));
      return tile == null
          ? null
          : (tile.readPixels((_, view) => view[0]), surface!.canvasSize);
    }

    final told = <BrushFrameCacheInvalidation>[];
    final give = GiveCelPicturesCommand(
      store: store,
      given: [
        (key('a', '1'), key('b', '1')),
        (key('a', '1'), key('c', '1')),
        (key('a', '2'), key('b', '2')),
      ],
      paperOf: (cel) => cel.layerId == const LayerId('b') ? large : small,
      cacheInvalidationSink: EditorCacheInvalidationHub()
        ..addBrushFrameListener(told.add),
    );
    // What shows a cel is told of it, each way: an undo and a redo write
    // nothing of the document, which would have told of them.
    final whole = [
      for (final cel in [key('b', '1'), key('c', '1'), key('b', '2')])
        BrushFrameCacheInvalidation.wholeFrame(cel),
    ];
    for (var round = 0; round < 2; round += 1) {
      give.execute();
      expect(shown('b', '1'), (10, large));
      expect(shown('c', '1'), (10, small));
      expect(shown('b', '2'), (20, large));
      expect(shown('a', '1'), isNull);
      expect(told, whole);
      told.clear();

      give.undo();
      expect(told, whole);
      told.clear();
      expect(shown('b', '1'), isNull);
      expect(shown('c', '1'), isNull);
      expect(shown('a', '1'), (10, small));
      expect(shown('a', '2'), (20, small));
    }
  });
}
