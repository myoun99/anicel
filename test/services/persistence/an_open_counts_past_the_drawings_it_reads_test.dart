import 'dart:io';
import 'dart:isolate';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/run_count.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/editing/run_id_mint.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// A drawing is a number of the run's count (card
/// a-drawing-is-three-objects-on-the-dart-heap, 12-03), and what kept two
/// RUNS apart — the wall clock in the old spelling — is gone. An open keeps
/// them apart instead: the file is read on a worker, whose count is its
/// own, so the worker hands back the highest number it met and the run
/// counts past it before anything can mint for the project.
void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('anicel-counted'));
  tearDown(() => deleteTempQuietly(root));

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
}
