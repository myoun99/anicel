import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/cel_text_fixture.dart';
import '../../helpers/project_scratch_folder.dart';

/// Card a-cut-holds-four-thousand-objects-on-the-dart-heap (2026-11-30):
/// an open read each cel's head into five ids of its own and a canvas size
/// of its own, beside the same ids the document held — a third of what a
/// cut weighed on the heap. The document and every cel's head are ONE
/// read now (`OneRead`), so a cel's key names the document's rows by the
/// document's own objects — on the worker that reads them (저장 2026-11-30
/// 21:08: on the screen's isolate it would walk every key there).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('🎯an open names each cel by the ids its document holds, the '
      'objects themselves, and leaves an id the document does not hold as '
      'it read it — on the road production takes', () async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final directory = await Directory.systemTemp.createTemp('qa-open-ids');
    deleteAfterSessionEnds(directory);
    final path = '${directory.path}/ids.anicel';
    final project = showingCuts(_withADrawing(createDefaultProject()), [
      celTextTestKey.cutId,
    ]);
    final track = project.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere((layer) => layer.frames.isNotEmpty);
    // The row's own cel; a sheet's ink in the same cut, its row and frame
    // the sheet's to name; and a cel of no document.
    final own = BrushFrameKey(
      projectId: project.id,
      trackId: track.id,
      cutId: cut.id,
      layerId: row.id,
      frameId: row.frames.first.id,
    );
    final sheet = BrushFrameKey(
      projectId: project.id,
      trackId: track.id,
      cutId: cut.id,
      layerId: const LayerId('a-sheet'),
      frameId: const FrameId('its-page'),
    );
    final store = BrushFrameStore();
    for (final key in [own, sheet, celTextTestKey]) {
      store.storeBakedSurface(
        key,
        drawingOf({
          TileCoord(x: 0, y: 0): tileFilledWith([9, 9, 9, 255]),
        }),
      );
    }
    await const AnicelFileService().save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    final opened = await const AnicelFileService().open(filePath: path);

    expect(opened.cels, hasLength(3), reason: '⛔premise: three cels kept');
    final openedTrack = opened.project.tracks.first;
    final openedCut = openedTrack.cuts.first;
    final openedRow = openedCut.layers.firstWhere(
      (layer) => layer.id == row.id,
    );
    final ownKey = opened.cels.keys.firstWhere((key) => key == own);
    expect(identical(ownKey.projectId, opened.project.id), isTrue);
    expect(identical(ownKey.trackId, openedTrack.id), isTrue);
    expect(identical(ownKey.cutId, openedCut.id), isTrue);
    expect(identical(ownKey.layerId, openedRow.id), isTrue);
    expect(identical(ownKey.frameId, openedRow.frames.first.id), isTrue);
    expect(
      identical(openedRow.timeline[0]!.frameId, openedRow.frames.first.id),
      isTrue,
      reason: 'a block names its drawing by the id the drawing holds',
    );

    final sheetKey = opened.cels.keys.firstWhere((key) => key == sheet);
    expect(
      identical(sheetKey.cutId, openedCut.id),
      isTrue,
      reason: 'the cut a sheet\'s ink is in is the document\'s',
    );
    expect(
      opened.cels.keys,
      contains(celTextTestKey),
      reason: 'a cel of no document is as it was read',
    );

    final refs = opened.cels.values.toList();
    expect(
      refs.every((ref) => identical(ref.canvasSize, refs.first.canvasSize)),
      isTrue,
      reason: 'one canvas size for every cel of that size',
    );
    expect(
      refs.every((ref) => identical(ref.photoPaths, const <String>[])),
      isTrue,
      reason: 'a cel with no photo holds the one empty list',
    );
  });
}

/// [base] with one drawing on its first row that takes ink.
Project _withADrawing(Project base) {
  final track = base.tracks.first;
  final cut = track.cuts.first;
  final row = cut.layers.firstWhere(layerAcceptsBrushInput);
  const drawing = FrameId('a-drawing');
  return base.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          cut.copyWith(
            layers: [
              for (final layer in cut.layers)
                if (layer.id == row.id)
                  layer.copyWith(
                    frames: [
                      Frame(id: drawing, duration: 1, strokes: const []),
                    ],
                    timeline: {
                      0: const TimelineExposure.drawing(drawing, length: 1),
                    },
                  )
                else
                  layer,
            ],
          ),
        ],
      ),
    ],
  );
}
