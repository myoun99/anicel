import 'dart:ui' show FrameTiming;

import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/debug/film_frames.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';

import '../../helpers/timeline_host.dart';

/// The debug window's FILM line (card playback-frame-raster-is-the-whole-
/// window, 12-10) counts the frames a playing run went to its next film
/// frame on — marked by the session's run while the window is up, and not
/// while it is down: a measurement costs nothing till it is asked for.
void main() {
  Project project() => Project(
    id: const ProjectId('film'),
    name: 'Film',
    frameRate: ProjectFrameRate.fps24,
    createdAt: DateTime.utc(2026, 12, 10),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: '001',
            duration: 24,
            canvasSize: const CanvasSize(width: 64, height: 36),
            layers: [
              Layer(id: const LayerId('a'), name: 'A', frames: const []),
            ],
          ),
        ],
      ),
    ],
  );

  setUp(FilmFrames.reset);
  tearDown(() {
    FilmFrames.reset();
    MeasurementMode.debugWindow.value = false;
  });

  Future<int> marksOfARun(WidgetTester tester, {required bool up}) async {
    MeasurementMode.debugWindow.value = up;
    final session = await pumpTimelineHost(tester, project());
    session.selectCut(const CutId('cut'));
    await tester.pumpAndSettle();
    final playback = session.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut, startGlobalFrame: 0);
    for (var look = 0; look < 20; look += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(playback.globalFrameIndexListenable.value, isNotNull,
        reason: '⛔premise: it plays');
    playback.stop();
    await tester.pump();
    return FilmFrames.debugMarked;
  }

  testWidgets('a run marks the frames it went on while the window is up',
      (tester) async {
    expect(await marksOfARun(tester, up: true), greaterThan(0));
  });

  testWidgets('and none while it is down', (tester) async {
    expect(await marksOfARun(tester, up: false), 0);
  });

  testWidgets('a film frame is marked by the number of the frame that '
      'draws it, not the one before', (tester) async {
    FrameTiming drawn(int number, {int at = 0}) => FrameTiming(
      vsyncStart: at,
      buildStart: at,
      buildFinish: at + 1000,
      rasterStart: at + 1000,
      rasterFinish: at + 1000,
      rasterFinishWallTime: at + 1000,
      frameNumber: number,
    );
    // The engine says a frame's number once its tickers have run
    // (film_frames.dart `changed`): a tick still reads the frame before's.
    var number = 1;
    FilmFrames.debugFrameNumberOverride = () => number;
    addTearDown(() => FilmFrames.debugFrameNumberOverride = null);
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      FilmFrames.changed();
      number = 2;
    });
    await tester.pump();
    // A pace takes two film frames (film_frames.dart `over`): one a
    // second on, marked here, beside the one in question.
    FilmFrames.mark(9);
    double? filmOf(int number) => FilmFrames.over(
      [drawn(number), drawn(9, at: 1000000)],
      hertz: 120,
    )?.filmPerSecond;
    expect(filmOf(2), 1, reason: 'the frame that drew it');
    expect(filmOf(1), isNull, reason: 'the frame before');
  });
}
