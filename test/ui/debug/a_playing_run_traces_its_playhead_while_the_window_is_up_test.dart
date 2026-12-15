import 'dart:io' show File;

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
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/playhead_trace.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';

import '../../helpers/timeline_host.dart';

/// The debug window's playhead trace (card the-playhead-cell-draws-a-frame-
/// or-two-behind-the-camera-view-in-playback, 관제 12-15): a playing run's
/// frames and steps are written while the window is up — and while it is
/// down nothing is gathered and no file is written, as every measurement
/// behind its gate costs nothing till it is asked for.
void main() {
  Project project() => Project(
    id: const ProjectId('trace'),
    name: 'Trace',
    frameRate: ProjectFrameRate.fps24,
    createdAt: DateTime.utc(2026, 12, 15),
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

  File traceFile() => File(PlayheadTrace.path());

  setUp(() {
    PlayheadTrace.install();
    PlayheadTrace.debugReset();
    if (traceFile().existsSync()) {
      traceFile().deleteSync();
    }
  });
  tearDown(() {
    MeasurementMode.debugWindow.value = false;
    PlayheadTrace.debugReset();
  });

  /// The lines a second of a run left, by kind — written out as the
  /// window shuts; null where no file was written.
  Future<Map<String, List<List<String>>>?> traceOfARun(
    WidgetTester tester, {
    required bool up,
  }) async {
    MeasurementMode.debugWindow.value = up;
    final session = await pumpTimelineHost(tester, project());
    session.selectCut(const CutId('cut'));
    await tester.pumpAndSettle();
    final playback = session.playbackRig.playback;
    // A run that skips, on a clock of its own: no engine makes a picture
    // here, a run that waits for one would stand on its first frame, and
    // the host mounts no workspace to tick it (`PlaybackClockMount`).
    playback
      ..waitsOn = ((_, {required placed}) => false)
      ..attachTicker(const TestVSync());
    addTearDown(playback.detachTicker);
    playback.play(scope: PlaybackScope.activeCut, startGlobalFrame: 0);
    for (var look = 0; look < 24; look += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      playback.globalFrameIndexListenable.value,
      isNotNull,
      reason: '⛔premise: it plays',
    );
    playback.stop();
    await tester.pump();
    if (!up) {
      expect(PlayheadTrace.debugGathered, isEmpty, reason: 'nothing kept');
    }
    MeasurementMode.debugWindow.value = false;
    if (!traceFile().existsSync()) {
      return null;
    }
    final lines = <String, List<List<String>>>{};
    for (final line in traceFile().readAsLinesSync()) {
      if (line.isEmpty || line.startsWith('#')) {
        continue;
      }
      final fields = line.split('\t');
      (lines[fields.first] ??= []).add(fields.sublist(1));
    }
    return lines;
  }

  testWidgets('a run writes its frames and its playhead\'s steps while the '
      'window is up', (tester) async {
    final lines = await traceOfARun(tester, up: true);
    expect(lines, isNotNull);
    final frames = lines!['F'] ?? const [];
    final steps = lines['W'] ?? const [];
    expect(frames, isNotEmpty, reason: 'a line a frame drawn');
    expect(steps, isNotEmpty, reason: 'a line a step');
    // The head's frame, then the cut's: one cut, from its start.
    final heads = {for (final frame in frames) (frame[2], frame[3])};
    expect(heads.every((head) => head.$1 == head.$2), isTrue);
    expect(
      steps.map((step) => int.parse(step[2])),
      everyElement(inInclusiveRange(1, 23)),
      reason: 'the steps go where the run went',
    );
  });

  testWidgets('⛔and gathers and writes nothing while it is down', (
    tester,
  ) async {
    expect(await traceOfARun(tester, up: false), isNull);
  });
}
