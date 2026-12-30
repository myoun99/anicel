import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/playback/picture_failure_report.dart';

import '../../helpers/dart_sources.dart';

/// 🚨A cel whose file is held this moment is a thing the app knows: the
/// store keeps it, the canvas's pill says it and the session reads it again
/// — no error of the framework's. 🔬검증/서피스 12-19 00:58: eleven in one
/// release's log with the run's room held (card an-edit-can-start-from-an-
/// empty-cel-when-its-room-file-misses-a-read). One that is gone, and any
/// other failure, is reported as ever.
void main() {
  CelUnreadableNow miss(CelReadMiss why, CelKeptIn keptIn) => CelUnreadableNow(
    const BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('l'),
      pictureId: PictureId.first(FrameId('f')),
    ),
    why: why,
    keptIn: keptIn,
  );

  List<FlutterErrorDetails> reportsOf(Object error) {
    final told = <FlutterErrorDetails>[];
    final reported = FlutterError.onError;
    FlutterError.onError = told.add;
    try {
      reportPictureFailure(
        (error, StackTrace.current),
        library: 'a maker',
        doing: 'making it',
        of: null,
      );
    } finally {
      FlutterError.onError = reported;
    }
    return told;
  }

  for (final keptIn in [CelKeptIn.runsRoom, CelKeptIn.projectFile]) {
    test('🚨a cel busy in the ${keptIn.name} this moment is no report; one '
        'gone from it is', () {
      expect(reportsOf(miss(CelReadMiss.busy, keptIn)), isEmpty);
      final gone = miss(CelReadMiss.gone, keptIn);
      expect(
        [for (final told in reportsOf(gone)) told.exception],
        [same(gone)],
      );
    });
  }

  test('any other failure is reported, by who made it and what it made', () {
    final told = reportsOf(StateError('no camera')).single;
    expect(told.exception, isStateError);
    expect(told.library, 'a maker');
    expect('${told.context}', 'making it');
  });

  // A behaviour test of one maker passes while another reports by itself:
  // the makers are read in the source.
  test('🚨who makes a picture of cels reports by the one door', () {
    const door = 'lib/src/ui/playback/picture_failure_report.dart';
    final makers = [
      ...dartFilesUnder('lib/src/ui/playback'),
      File('lib/src/ui/session/stands_with_its_picture.dart'),
      File('lib/src/ui/storyboard_cut_thumbnail_store.dart'),
    ];
    Set<String> naming(String call) => {
      for (final file in makers)
        if (file.readAsStringSync().contains(call)) libPath(file),
    };
    expect(naming('FlutterError.reportError('), {door});
    expect(
      naming('reportPictureFailure('),
      {
        door,
        'lib/src/ui/playback/frame_pictures.dart',
        'lib/src/ui/playback/frame_picture_view.dart',
        'lib/src/ui/playback/playback_prerender_scheduler.dart',
        'lib/src/ui/session/stands_with_its_picture.dart',
        'lib/src/ui/storyboard_cut_thumbnail_store.dart',
      },
      reason: 'LIVENESS — the makers are the files read here',
    );
  });
}
