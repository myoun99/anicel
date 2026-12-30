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

import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/shells_with_no_bytes.dart';

/// 🚨THE HOT BUDGET COOLS NO CEL A CANVAS STANDS ON (card
/// a-stroke-stalls-a-tenth-of-a-second-at-the-lowest-allowance,
/// 2026-12-20): past it such a cel is parked as any other and stays hot, as
/// the parking behind has it (an_imported_cel_is_parked_behind_test.dart).
///
/// ↩️It cooled the least recently used, whoever showed it — and that is the
/// row a frame holds from drawing to drawing, read once as the canvas came
/// to it. Hot no more, it was stood on no more (`TilesStoodOn`), a full pool
/// let its slots go, and the next step of a stroke read the whole cel again
/// on the thread that draws: 🔬the Surface, S5_BA cut 352 at the lowest
/// allowance, 7 strokes of 18 held one frame 51 to 77 ms, and none at the
/// allowance it comes with.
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
  late List<BrushFrameKey> stands;

  setUp(() {
    stands = [];
    store = BrushFrameStore(shells: ShellsWithNoBytes())
      ..setCelsStoodOn(() => stands);
  });

  bool isHot(String frame) => store.hotBakedSurfaceOrNull(key(frame)) != null;

  /// [frames] drawn in order under a budget that holds none of them.
  Future<void> drawPastTheBudget(List<String> frames) {
    store.hotCelByteBudget = 0;
    for (final (at, frame) in frames.indexed) {
      store.storeBakedSurface(key(frame), ink(at + 1));
    }
    return store.drainCooling();
  }

  test('🚨the row a frame holds — the least recently used — stays hot past '
      'the budget, parked: the cel after it goes', () async {
    store.storeBakedSurface(key('held'), ink(9));
    store.storeRebuiltDisplayCache(
      key: key('held'),
      previewSurface: store.hotBakedSurfaceOrNull(key('held'))!,
    );
    expect(
      store.validPreviewSurfaceOrNull(key('held')),
      isNotNull,
      reason: '⛔premise: the canvas shows it',
    );
    stands = [key('held'), key('drawn')];

    await drawPastTheBudget(['left', 'drawn']);

    expect([isHot('held'), isHot('left'), isHot('drawn')], [true, false, true]);
    expect(store.isCelParked(key('held')), isTrue);
    expect(
      store.validPreviewSurfaceOrNull(key('held')),
      isNotNull,
      reason: 'what the canvas shows it from stays with it',
    );
  });

  test('🚨one the file keeps is hot still, and nothing is pressed for it',
      () async {
    keepInAFile(store, {key('held'): ink(9)});
    expect(store.bakedSurfaceOrNull(key('held')), isNotNull);
    stands = [key('held')];

    await drawPastTheBudget(['left', 'drawn']);

    expect([isHot('held'), isHot('left'), isHot('drawn')], [true, false, true]);
    expect(store.isCelParked(key('held')), isFalse);
  });

  test('🚨one a canvas came to stand on while it was pressed stays hot',
      () async {
    final cooled = drawPastTheBudget(['held', 'drawn']);
    expect(store.isBeingParked(key('held')), isTrue, reason: '⛔premise');
    stands = [key('held')];

    await cooled;

    expect(isHot('held'), isTrue);
    expect(store.isCelParked(key('held')), isTrue);
  });

  test('🚨left, it cools as any other at the next asking', () async {
    stands = [key('held')];
    await drawPastTheBudget(['held', 'drawn']);
    expect(isHot('held'), isTrue, reason: '⛔premise');

    stands = [key('drawn')];
    store.coolToBudget();
    await store.drainCooling();

    expect([isHot('held'), isHot('drawn')], [false, true]);
  });

  test('the cooling stops at the budget: what it holds stays hot, stood on '
      'or not', () async {
    store.storeBakedSurface(key('a'), ink(1));
    store.hotCelByteBudget = 2 * store.hotBakedBytes;
    store.storeBakedSurface(key('b'), ink(2));
    await store.drainCooling();
    expect([isHot('a'), isHot('b')], [true, true]);

    store.storeBakedSurface(key('c'), ink(3));
    await store.drainCooling();

    expect([isHot('a'), isHot('b'), isHot('c')], [false, true, true]);
  });

  test('where a canvas stands on every hot cel the passes end, over the '
      'budget: each is parked once', () async {
    stands = [key('a'), key('b'), key('c')];

    await drawPastTheBudget(['a', 'b', 'c']);

    expect([isHot('a'), isHot('b'), isHot('c')], [true, true, true]);
    // The most recently used is never the cooling's, as ever.
    expect(
      [for (final frame in ['a', 'b', 'c']) store.isCelParked(key(frame))],
      [true, true, false],
    );
  });
}
