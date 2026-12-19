import 'dart:io' show File;
import 'dart:ui' show FrameTiming;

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

  testWidgets('a hand dragging the playhead along the ruler writes each '
      'move as it is asked for and stood on, and the frames drawn — and '
      'nothing once it lets go', (tester) async {
    MeasurementMode.debugWindow.value = true;
    final session = await pumpTimelineHost(tester, project());
    session.selectCut(const CutId('cut'));
    await tester.pumpAndSettle();
    session.frameScrub.scrubFrameIndex(5);
    await tester.pump();
    session.frameScrub.scrubFrameIndex(9);
    await tester.pump();
    session.frameScrub.commitFrameScrub();
    final atRelease = PlayheadTrace.debugGathered;
    await tester.pump(const Duration(milliseconds: 50));
    expect(PlayheadTrace.debugGathered, atRelease, reason: 'let go');
    MeasurementMode.debugWindow.value = false;

    final lines = [
      for (final line in traceFile().readAsLinesSync()) line.split('\t'),
    ];
    expect(
      [
        for (final [kind, ...rest] in lines)
          if (kind == 'H') (rest[1], rest[2]),
      ],
      [('5', '0'), ('5', '1'), ('9', '0'), ('9', '1')],
      reason: 'no screen shows the cut here: the playhead waits for none',
    );
    expect(lines.where((line) => line.first == 'F'), isNotEmpty);
  });

  // 🔬검증/메인PC 12-17: the stack's pin asks its paints be turned away
  // none — green with the counting gone, a pin of nothing standing empty.
  testWidgets('a paint handed in with the window down is counted turned '
      'away, and told nowhere', (tester) async {
    MeasurementMode.debugWindow.value = false;
    PlayheadTrace.screenPainted(
      Object(),
      handed: (cut: 'down', frame: 0, shows: true),
      asked: 1,
      up: 1,
    );
    expect(PlayheadTrace.debugTurnedAway, 1);
    expect(PlayheadTrace.debugScreensPainted, isEmpty);
  });

  // 🔬검증/메인PC 12-16 (card the-playhead-cell-draws-…): a test binding
  // reports no timings, so what the timings carry out — the writing, and
  // the frames waiting on them — went unread: each mutant below was green.
  group('what a window up gathers is written once, and kept no longer than '
      'it is asked for', () {
    PlayheadNow playing() => (
      playing: true,
      dragged: false,
      head: 0,
      cutFrame: 0,
      whole: true,
      dropped: 0,
    );
    var number = 0;
    setUp(() {
      number = 0;
      PlayheadTrace.debugFrameNumberOverride = () => number;
      PlayheadTrace.follow(playing);
    });
    tearDown(() {
      PlayheadTrace.debugFrameNumberOverride = null;
      PlayheadTrace.unfollow(playing);
    });

    Future<void> drawn(WidgetTester tester, Iterable<int> numbers) async {
      for (final each in numbers) {
        number = each;
        tester.binding.scheduleFrame();
        await tester.pump();
      }
    }

    void timed(WidgetTester tester, List<int> numbers) =>
        tester.binding.platformDispatcher.onReportTimings!([
          for (final each in numbers)
            FrameTiming(
              vsyncStart: 0,
              buildStart: 0,
              buildFinish: 0,
              rasterStart: 0,
              rasterFinish: 0,
              rasterFinishWallTime: 0,
              frameNumber: each,
            ),
        ]);

    /// Each [kind] line written, its fields after the kind.
    List<List<String>> written(String kind) => [
      for (final line in traceFile().readAsLinesSync())
        if (line.split('\t') case [final at, ...final fields] when at == kind)
          fields,
    ];
    List<int> numbers(String kind) => [
      for (final [number, ...] in written(kind)) int.parse(number),
    ];

    testWidgets('each line is written once, however many times the '
        'timings come', (tester) async {
      MeasurementMode.debugWindow.value = true;
      await drawn(tester, [1, 2]);
      timed(tester, [1]);
      await drawn(tester, [3]);
      timed(tester, [2, 3]);
      MeasurementMode.debugWindow.value = false;
      expect(numbers('F'), [1, 2, 3]);
      expect(numbers('T'), [1, 2, 3]);
    });

    testWidgets('a frame whose timings never come is let go six hundred '
        'frames on', (tester) async {
      MeasurementMode.debugWindow.value = true;
      await drawn(tester, [for (var each = 1; each <= 601; each += 1) each]);
      timed(tester, [1, 2, 601]);
      MeasurementMode.debugWindow.value = false;
      expect(numbers('T'), [2, 601]);
    });

    testWidgets('a window brought up again begins afresh: what was drawn '
        'and painted before it went down is not written after', (
      tester,
    ) async {
      MeasurementMode.debugWindow.value = true;
      await drawn(tester, [1]);
      PlayheadTrace.screenPainted(
        Object(),
        handed: (cut: 'before', frame: 0, shows: true),
        asked: 1,
        up: 1,
      );
      MeasurementMode.debugWindow.value = false;
      MeasurementMode.debugWindow.value = true;
      await drawn(tester, [2]);
      timed(tester, [1, 2]);
      MeasurementMode.debugWindow.value = false;
      expect(numbers('T'), [2], reason: 'the frame before, not timed');
      expect(
        [for (final [number, ..., screens] in written('F')) (number, screens)],
        [('1', ''), ('2', '')],
        reason: 'the screen painted before, on no frame after',
      );
    });
  });
}
