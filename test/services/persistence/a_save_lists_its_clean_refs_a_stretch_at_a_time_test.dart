import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/cel_names_in_file.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/project_scratch_folder.dart';

/// An append's refs to verify — every clean cel's, named as the writer
/// asks its entry — are listed a stretch at a time, the screen's turn
/// between: 187,673 refs at 1500 cuts stood the screen still 0.63 s of
/// every unchanged save in one stretch (F-534, 11-30).
void main() {
  const here = 'C:/films/a.anicel';

  BrushFrameKey keyOf(int i) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: CutId('cut-${i ~/ 10}'),
    layerId: const LayerId('layer'),
    pictureId: PictureId.first(FrameId('frame-$i')),
  );

  AnicelCelFileRef refOf(int i, {String file = here}) => AnicelCelFileRef(
    filePath: file,
    dataOffset: 1000 + i * 64,
    length: 40 + i,
    canvasSize: const CanvasSize(width: 8, height: 8),
    tileSize: 256,
    photoPaths: const [],
    showsSomething: true,
  );

  final refs = {for (var i = 0; i < 30; i += 1) keyOf(i): refOf(i)};

  test('🎯it lets the screen in while it walks, not after', () async {
    var listed = false;
    bool? listedWhenTheScreenTurned;
    Timer.run(() => listedWhenTheScreenTurned = listed);

    final clean = await cleanRefsLeftInPlace(
      refs,
      dirty: const {},
      into: (path: here, names: CelNamesInFile.none),
      stretch: Duration.zero,
    );
    listed = true;

    expect(clean, isNotNull);
    expect(
      listedWhenTheScreenTurned,
      isFalse,
      reason: 'the event loop ran before the last ref was listed',
    );
  });

  test('every clean ref, named as the writer asks — a dirty one is left to '
      'the write', () async {
    final dirty = {keyOf(3), keyOf(17)};

    final clean = (await cleanRefsLeftInPlace(
      refs,
      dirty: dirty,
      into: (path: here, names: CelNamesInFile.none),
    ))!;

    final kept = [
      for (var i = 0; i < 30; i += 1)
        if (!dirty.contains(keyOf(i))) i,
    ];
    expect(clean.names, [for (final i in kept) anicelCelEntryName(keyOf(i))]);
    expect(clean.dataOffsets, [for (final i in kept) refOf(i).dataOffset]);
    expect(clean.lengths, [for (final i in kept) refOf(i).length]);
  });

  test('a clean cel read from another file: no append is sound', () async {
    final elsewhere = {...refs, keyOf(99): refOf(99, file: 'C:/b.anicel')};

    expect(
      await cleanRefsLeftInPlace(
        elsewhere,
        dirty: const {},
        into: (path: here, names: CelNamesInFile.none),
      ),
      isNull,
    );
    expect(
      await cleanRefsLeftInPlace(
        elsewhere,
        dirty: {keyOf(99)},
        into: (path: here, names: CelNamesInFile.none),
      ),
      isNotNull,
      reason: 'a dirty cel is written, wherever it read',
    );
  });

  test('🚨a cel in RAM that is neither dirty nor in the file is written — '
      'the walk asks only the refs, the save asks the rest', () async {
    final directory = Directory.systemTemp.createTempSync('anicel-clean');
    deleteAfterSessionEnds(directory);
    final path = '${directory.path}/a.anicel';
    final base = createDefaultProject();
    const canvas = CanvasSize(width: 8, height: 8);
    BrushFrameKey ofProject(int i) => BrushFrameKey(
      projectId: base.id,
      trackId: const TrackId('track'),
      cutId: const CutId('cut'),
      layerId: const LayerId('layer'),
      pictureId: PictureId.first(FrameId('frame-$i')),
    );
    final project = showingCels(base, [ofProject(1), ofProject(2)]);
    const service = AnicelFileService();
    await service.save(
      project: project,
      brushFrameStore: BrushFrameStore()
        ..storeBakedSurface(ofProject(1), aCelFilled(canvas, [1, 2, 3, 255])),
      filePath: path,
    );
    // Restored, not drawn: in RAM, clean, and read from no file — the
    // file this project already has holds none of it.
    final restored = BrushFrameStore();
    parkCold(restored, {ofProject(2): aCelFilled(canvas, [4, 5, 6, 255])});

    await service.save(
      project: project,
      brushFrameStore: restored,
      filePath: path,
    );

    expect(
      [for (final entry in parseAnicelZipLayoutFile(path).entries) entry.name],
      contains(anicelCelEntryName(ofProject(2))),
    );
  });
}
