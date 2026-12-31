import 'dart:io';
import 'dart:isolate';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/core/run_count.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/editing/run_id_mint.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cel_text_fixture.dart';
import '../../helpers/project_scratch_folder.dart';

/// A drawing is a number of the run's count (card
/// a-drawing-is-three-objects-on-the-dart-heap, 12-03), and what kept two
/// RUNS apart — the wall clock in the old spelling — is gone. An open keeps
/// them apart instead: the file is read on a worker, whose count is its
/// own, so the worker hands back the highest number it met and the run
/// counts past it before anything can mint for the project.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('anicel-counted');
    // An opened file is held while its session reads it.
    deleteAfterSessionEnds(root);
    // The road production takes: the read on a worker of its own.
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
  });

  test('🚨a drawing made after an open is past every drawing the file holds, '
      'though another run numbered them', () async {
    final path = '${root.path}/other-run.anicel';
    // Another run: an isolate of its own, counted far past this one.
    final far = countedSoFar() + 1000000;
    await Isolate.run(() async {
      countedPast(far);
      await const AnicelFileService().save(
        project: newUntitledProject(),
        brushFrameStore: BrushFrameStore(),
        filePath: path,
      );
    });
    expect(
      countedSoFar(),
      lessThan(far),
      reason: '⛔premise: this run never counted the file\'s numbers',
    );

    final opened = await const AnicelFileService().open(filePath: path);
    final held = [
      for (final track in opened.project.tracksOfEveryTimeline)
        for (final cut in track.cuts)
          for (final layer in cut.layers)
            for (final frame in layer.frames) frame.id.value as int,
    ];
    expect(held, isNotEmpty, reason: '⛔premise: the file holds a drawing');
    expect(held, everyElement(greaterThan(far)));

    final made = mintFrameId(const LayerId('a-row')).value as int;
    expect(made, greaterThan(held.reduce((a, b) => a > b ? a : b)));
  });

  test('🚨and a layer made in a cel after an open, past every layer the file '
      'holds in it', () async {
    final path = '${root.path}/other-runs-layers.anicel';
    final cel = await Isolate.run(() async {
      final project = newUntitledProject();
      final track = project.tracks.first;
      final cut = track.cuts.first;
      final row = cut.layers.firstWhere((layer) => layer.frames.isNotEmpty);
      final held = row.frames.first;
      final layered = held.copyWith(
        layers: held.layers.withOver([0], const CelLayer(number: 9)),
      );
      await const AnicelFileService().save(
        project: project.copyWith(
          tracks: [
            track.copyWith(
              cuts: [
                cut.copyWith(
                  layers: [
                    for (final layer in cut.layers)
                      if (layer.id == row.id)
                        layer.copyWith(
                          frames: [layered, ...layer.frames.skip(1)],
                        )
                      else
                        layer,
                  ],
                ),
                ...track.cuts.skip(1),
              ],
            ),
            ...project.tracks.skip(1),
          ],
        ),
        brushFrameStore: BrushFrameStore(),
        filePath: path,
      );
      return held.id;
    });
    expect(
      countedSoFarWithin()[cel],
      isNull,
      reason: '⛔premise: this run never saw the cel',
    );

    await const AnicelFileService().open(filePath: path);
    // The cel as a link leaves it, holding none of what the file held.
    expect(Frame(id: cel, duration: 1).nextLayerNumber(), 10);
  });

  test('a counted drawing\'s cel is named by its number, and read back '
      'under it', () async {
    final path = '${root.path}/counted.anicel';
    final project = newUntitledProject();
    final track = project.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere((layer) => layer.frames.isNotEmpty);
    final drawing = row.frames.first.id;
    expect(drawing.value, isA<int>(), reason: '⛔premise: it is counted');
    final key = BrushFrameKey(
      projectId: project.id,
      trackId: track.id,
      cutId: cut.id,
      layerId: row.id,
      pictureId: PictureId.first(drawing),
    );
    final store = BrushFrameStore()
      ..storeBakedSurface(
        key,
        drawingOf({
          TileCoord(x: 0, y: 0): tileFilledWith([9, 9, 9, 255]),
        }),
      );
    await const AnicelFileService().save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    final opened = await const AnicelFileService().open(filePath: path);

    expect(opened.cels.keys, [key]);
    expect(opened.cels.keys.single.pictureId.cel.value, drawing.value);
  });
}
