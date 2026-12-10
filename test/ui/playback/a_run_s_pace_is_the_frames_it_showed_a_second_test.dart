import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/shown_pace.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';

/// 🗣️I-208 (유저 2026-12-09): 「재생시 실제 지금 갱신되는 fps를 어딘가에
/// 표시하고싶음」 — the frames a second a run showed
/// ([CanvasPlaybackController.shownPerSecond]), told where its drops are
/// counted: the frame it leaves, if its picture was there.
void main() {
  // fps 10: one frame per 100ms. One cut of forty frames.
  Project project() => Project(
    id: const ProjectId('project'),
    name: 'Project',
    frameRate: const ProjectFrameRate.integer(10),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Track',
        cuts: [
          Cut(
            id: const CutId('cut'),
            name: 'cut',
            layers: const [],
            duration: 40,
            canvasSize: const CanvasSize(width: 8, height: 8),
          ),
        ],
      ),
    ],
    createdAt: DateTime.utc(2026),
  );

  /// The frames whose pictures are not there.
  final missing = <int>{};
  setUp(missing.clear);

  /// A run that never waits for a picture, its pace read by the test's own
  /// clock, showing every picture where [everyPicture] says so.
  Future<CanvasPlaybackController> played(
    WidgetTester tester, {
    bool everyPicture = false,
    int from = 0,
    Set<int> waits = const {},
  }) async {
    final started = tester.binding.clock.now();
    final c = CanvasPlaybackController(
      resolveProject: project,
      resolveActiveCutId: () => const CutId('cut'),
      resolveActiveTrackId: () => const TrackId('track'),
      resolveFrameRate: () => const ProjectFrameRate.integer(10),
      shownPace: ShownPace(
        now: () => tester.binding.clock.now().difference(started),
      ),
    )
      ..waitsOn = ((frame, {required placed}) => waits.contains(frame))
      ..frameIsThere = ((frame) => !missing.contains(frame))
      ..showsEveryPicture = (() => everyPicture)
      ..attachTicker(const TestVSync());
    addTearDown(c.dispose);
    c.play(scope: PlaybackScope.activeCut, startGlobalFrame: from);
    // The first tick sets the clock's epoch.
    await tester.pump();
    return c;
  }

  Future<void> looks(WidgetTester tester, int count, Duration apart) async {
    for (var look = 0; look < count; look += 1) {
      await tester.pump(apart);
    }
  }

  Future<void> stop(CanvasPlaybackController c) async {
    c.stop();
    c.detachTicker();
  }

  testWidgets('a run that keeps time shows its film\'s frames a second',
      (tester) async {
    final c = await played(tester);
    expect(c.shownPerSecond, isNull, reason: 'no frame left yet');
    await looks(tester, 30, const Duration(milliseconds: 50));
    expect(c.shownPerSecond, closeTo(10, 0.01));
    expect(c.droppedFrames, 0);
    expect(c.keepsItsClock, isTrue);
    await stop(c);
    expect(c.shownPerSecond, isNull, reason: 'nothing plays');
    expect(c.keepsItsClock, isFalse, reason: 'nothing plays');
  });

  testWidgets('🚨a run that shows every picture and is too slow for its '
      'film drops none — and its pace says what the drop count cannot',
      (tester) async {
    final c = await played(tester, everyPicture: true);
    // A frame of 250ms, the app longer than two film frames, and the next
    // vsync's 16ms after it — where the clock put back to the frame it went
    // on onto counts afresh (the first look after a start is no lateness:
    // `BehindItsClock`): a frame shown every 266ms.
    for (var slow = 0; slow < 8; slow += 1) {
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(c.droppedFrames, 0, reason: '⛔premise: it skips nothing');
    expect(c.shownPerSecond, closeTo(1000 / 266, 0.01));
    expect(
      c.keepsItsClock,
      isFalse,
      reason: 'its clock put back to its picture is behind it (I-208-Q3)',
    );
    await stop(c);
  });

  testWidgets('a frame left without its picture was not shown: the pace '
      'counts the shown alone', (tester) async {
    missing.addAll([for (var frame = 0; frame < 40; frame += 2) frame]);
    final c = await played(tester);
    await looks(tester, 30, const Duration(milliseconds: 50));
    expect(c.shownPerSecond, closeTo(5, 0.01));
    expect(c.droppedFrames, greaterThan(0), reason: '⛔premise');
    expect(c.keepsItsClock, isFalse, reason: 'a frame dropped is behind');
    await stop(c);
  });

  testWidgets('a run that waited for a picture is behind its clock for the '
      'second after it goes on (I-208-Q3)', (tester) async {
    final waits = {5};
    final c = await played(tester, waits: waits);
    for (var look = 0; look < 40 && !c.isWaiting; look += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(c.isWaiting, isTrue, reason: '⛔premise: it waits on 5');
    waits.clear();
    c.lookAgain();
    await looks(tester, 10, const Duration(milliseconds: 50));
    expect(c.keepsItsClock, isFalse, reason: 'within the second after');
    await looks(tester, 14, const Duration(milliseconds: 50));
    expect(c.keepsItsClock, isTrue, reason: 'a second on');
    await stop(c);
  });

  testWidgets('the pace runs on over the lap\'s end, where the drop count '
      'starts again', (tester) async {
    final c = await played(tester, from: 30);
    await looks(tester, 30, const Duration(milliseconds: 50));
    expect(c.position!.localFrameIndex, lessThan(30), reason: '⛔premise: '
        'it went round');
    expect(c.shownPerSecond, closeTo(10, 0.01));
    await stop(c);
  });

  testWidgets('a run started again starts its pace afresh — not from the '
      'frames of the run before', (tester) async {
    final c = await played(tester);
    await looks(tester, 30, const Duration(milliseconds: 50));
    expect(c.shownPerSecond, isNotNull, reason: '⛔premise');
    c.stop();
    await tester.pump(const Duration(seconds: 2));
    c.play(scope: PlaybackScope.activeCut, startGlobalFrame: 0);
    expect(c.shownPerSecond, isNull);
    await stop(c);
  });

  testWidgets('a run put on a frame starts its pace afresh', (tester) async {
    final c = await played(tester);
    await looks(tester, 30, const Duration(milliseconds: 50));
    expect(c.shownPerSecond, isNotNull, reason: '⛔premise');
    c.seekToGlobalFrame(5);
    expect(c.shownPerSecond, isNull);
    await stop(c);
  });
}
