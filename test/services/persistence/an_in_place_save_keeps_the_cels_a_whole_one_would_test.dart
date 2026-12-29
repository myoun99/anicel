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
import 'package:anicel/src/services/persistence/anicel_project_archive.dart'
    show anicelCelEntryName, isAnicelCelEntryName;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️keep-every-save-light-and-every-file-small (유저 2026-11-30): 「용량이
/// 이상한 규격데이터때문에 많아지지 않는다던가」.
///
/// A whole write writes the cels the session's stores hold and no others.
/// A save in place kept every cel entry it found, held or not: a cel the
/// session had let go of since the file was read — ink whose block is gone,
/// pruned as the file opens (R5: 「the next full save drops the dead
/// bytes」), a cel lost with its file — stayed named in the directory
/// through every save after, until a whole write that rarely comes.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-kept-cels');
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
      canvasSize: const CanvasSize(width: 2 * side, height: 2 * side),
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels)},
    );
  }

  Set<String> celsIn(String path) => {
    for (final entry in parseAnicelZipLayoutFile(path).entries)
      if (isAnicelCelEntryName(entry.name)) entry.name,
  };

  test('🎯a cel no store holds leaves the file with the next save in place '
      '— which keeps the cels a whole write would, the one it drew again '
      'among them, and no others', () async {
    const service = AnicelFileService();
    final project = showingCels(createDefaultProject(), [
      for (var i = 0; i < 4; i += 1) key('f$i'),
    ]);
    final path = '${directory.path}/project.anicel';
    final first = BrushFrameStore();
    for (var i = 0; i < 4; i += 1) {
      first.storeBakedSurface(key('f$i'), inked(i + 1));
    }
    await service.save(
      project: project,
      brushFrameStore: first,
      filePath: path,
    );
    final opened = await service.open(filePath: path);
    // f1 let go of as the file opened — the way an open prunes what
    // nothing owns any more.
    final store = BrushFrameStore()
      ..restoreFromFile({
        for (final MapEntry(key: cel, :value) in opened.cels.entries)
          if (cel != key('f1')) cel: value,
      })
      ..storeBakedSurface(key('f3'), inked(9));
    AnicelWrittenSpans? inPlace;

    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
      onWrote: (wrote) => inPlace = wrote,
    );

    expect(inPlace, isNotNull, reason: '⛔premise: it saved in place');
    expect(celsIn(path), {
      for (final frame in ['f0', 'f2', 'f3']) anicelCelEntryName(key(frame)),
    });
    final reopened = await service.open(filePath: path);
    final read = BrushFrameStore()..restoreFromFile(reopened.cels);
    for (final (frame, seed) in [('f0', 1), ('f2', 3), ('f3', 9)]) {
      expect(
        read.bakedSurfaceOrNull(key(frame))!.tiles[TileCoord(x: 0, y: 0)]!
            .pixels,
        inked(seed).tiles[TileCoord(x: 0, y: 0)]!.pixels,
        reason: '$frame reads its own picture',
      );
    }
  });

  test('a cel the session still holds stays, whether it changed or not — '
      'the sweep takes only what no store holds', () async {
    const service = AnicelFileService();
    final project = showingCels(createDefaultProject(), [
      for (var i = 0; i < 4; i += 1) key('f$i'),
    ]);
    final path = '${directory.path}/project.anicel';
    final first = BrushFrameStore();
    for (var i = 0; i < 3; i += 1) {
      first.storeBakedSurface(key('f$i'), inked(i + 1));
    }
    await service.save(
      project: project,
      brushFrameStore: first,
      filePath: path,
    );
    final opened = await service.open(filePath: path);
    final store = BrushFrameStore()..restoreFromFile(opened.cels);
    AnicelWrittenSpans? inPlace;

    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
      onWrote: (wrote) => inPlace = wrote,
    );

    expect(inPlace, isNotNull, reason: '⛔premise: it saved in place');
    expect(celsIn(path), {
      for (var i = 0; i < 3; i += 1) anicelCelEntryName(key('f$i')),
    });
  });
}
