import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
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
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/temp_dir.dart';

/// The project's cels and the sheet's (R5) ride one archive: a save takes
/// each kind's union across the stores. 🔬That union is no longer copied
/// where one store holds the kind alone (F-534, 11-30) — so it is asked
/// here where BOTH hold some.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-stores');
  });

  tearDown(() => deleteTempQuietly(directory));

  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  BitmapSurface inked(int seed) {
    const side = defaultCelTileSize;
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * seed * 31 + seed) & 0xFF;
    }
    return BitmapSurface(
      canvasSize: const CanvasSize(width: side, height: side),
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
    );
  }

  for (final whole in [true, false]) {
    test('🚨a save ${whole ? 'written whole' : 'that appends'} carries the '
        'cels of both stores when both hold some', () async {
      const service = AnicelFileService();
      final path = '${directory.path}/both.anicel';
      final project = showingCels(createDefaultProject(), [
        for (final frame in ['a', 'b', 'c']) key(frame),
      ]).copyWith(
        id: const ProjectId('p'),
      );
      final cels = BrushFrameStore()..storeBakedSurface(key('a'), inked(3));
      final ink = BrushFrameStore()..storeBakedSurface(key('b'), inked(5));
      await service.save(
        project: project,
        brushFrameStore: cels,
        auxCelStores: [ink],
        filePath: path,
      );
      // Drawn on in both, so each kind of the second save is held by both.
      final stretches = <SaveStretch>[];
      cels.storeBakedSurface(key('a'), inked(7));
      ink.storeBakedSurface(key('c'), inked(9));
      await service.save(
        project: project,
        brushFrameStore: cels,
        auxCelStores: [ink],
        filePath: path,
        rewriteWhole: whole,
        onStretch: stretches.add,
      );

      expect(
        stretches.contains(SaveStretch.compacting),
        !whole,
        reason: 'premise: the second save went the road named',
      );
      final layout = parseAnicelZipLayoutFile(path);
      for (final frame in ['a', 'b', 'c']) {
        expect(
          layout.entryNamed(anicelCelEntryName(key(frame))),
          isNotNull,
          reason: 'the cel $frame is in the file',
        );
      }
    });
  }
}
