import 'package:flutter/material.dart';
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
import 'package:anicel/src/ui/playback/shown_pace_readout.dart';

/// 🗣️I-208 (유저 2026-12-09): the frames a second a run shows, on its
/// panel's bar — Q1 b 「늘 보임」, 「22/24 fps」 (red short of the goal,
/// 「–/24 fps」 stopped) · Q2 a 「최근 1초의 장 수를 1/4초마다」.
void main() {
  const rate = ProjectFrameRate.integer(10);
  final theme = ThemeData();
  const words = ValueKey<String>('playback-shown-pace');

  Project project() => Project(
    id: const ProjectId('project'),
    name: 'Project',
    frameRate: rate,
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

  /// A run's controller, not playing yet, its pace read by the test's
  /// clock.
  CanvasPlaybackController controller(WidgetTester tester) {
    final started = tester.binding.clock.now();
    final c = CanvasPlaybackController(
      resolveProject: project,
      resolveActiveCutId: () => const CutId('cut'),
      resolveActiveTrackId: () => const TrackId('track'),
      resolveFrameRate: () => rate,
      shownPace: ShownPace(
        now: () => tester.binding.clock.now().difference(started),
      ),
    )
      ..waitsOn = ((frame, {required placed}) => false)
      ..frameIsThere = ((frame) => !missing.contains(frame))
      ..attachTicker(const TestVSync());
    addTearDown(c.dispose);
    return c;
  }

  Future<void> readout(WidgetTester tester, PaceRun? run) =>
      tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Material(
            child: Center(
              child: ShownPaceReadout(
                run: run,
                rate: rate,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ),
      );

  String written(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(words)).data!;

  Color? colour(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(words)).style?.color;

  Future<void> play(WidgetTester tester, CanvasPlaybackController c) async {
    c.play(scope: PlaybackScope.activeCut, startGlobalFrame: 0);
    // The first tick sets the clock's epoch.
    await tester.pump();
  }

  Future<void> looks(WidgetTester tester, int count) async {
    for (var look = 0; look < count; look += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The run stopped and the readout gone: no reading stays behind.
  Future<void> done(WidgetTester tester, CanvasPlaybackController c) async {
    c.stop();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    c.detachTicker();
  }

  test('the words are the pace over the goal, a dash where no run plays', () {
    const ntsc = ProjectFrameRate.ntsc(24);
    expect(shownPaceWords(null, ntsc), '–/24 fps');
    expect(shownPaceWords(23.6, ntsc), '24/24 fps');
    expect(shownPaceWords(22.4, const ProjectFrameRate.integer(24)),
        '22/24 fps');
    expect(shownPaceFallsShort(null, ntsc), isFalse, reason: 'stopped');
    expect(shownPaceFallsShort(23.6, ntsc), isFalse,
        reason: 'a 23.976 run that keeps time');
    expect(shownPaceFallsShort(22.4, ntsc), isTrue);
  });

  testWidgets('a run of its own is read a quarter second at a time',
      (tester) async {
    final c = controller(tester);
    await readout(tester, (controller: c, scope: PlaybackScope.activeCut));
    expect(written(tester), '–/10 fps', reason: 'nothing plays');
    await play(tester, c);
    await looks(tester, 4);
    expect(c.shownPerSecond, isNotNull, reason: '⛔premise: two frames left');
    expect(written(tester), '–/10 fps',
        reason: 'not read again before a quarter second');
    await looks(tester, 1);
    expect(written(tester), '10/10 fps');
    expect(colour(tester), isNot(theme.colorScheme.error));
    await looks(tester, 20);
    expect(written(tester), '10/10 fps');
    await done(tester, c);
  });

  testWidgets('a run short of its goal is read red', (tester) async {
    missing.addAll([for (var frame = 0; frame < 40; frame += 2) frame]);
    final c = controller(tester);
    await readout(tester, (controller: c, scope: PlaybackScope.activeCut));
    await play(tester, c);
    await looks(tester, 30);
    expect(written(tester), '5/10 fps');
    expect(colour(tester), theme.colorScheme.error);
    await done(tester, c);
  });

  testWidgets('stopped, it writes the dash again', (tester) async {
    final c = controller(tester);
    await readout(tester, (controller: c, scope: PlaybackScope.activeCut));
    await play(tester, c);
    await looks(tester, 20);
    expect(written(tester), '10/10 fps', reason: '⛔premise');
    c.stop();
    await tester.pump();
    expect(written(tester), '–/10 fps');
    expect(colour(tester), isNot(theme.colorScheme.error));
    // A reading left running would be a timer pending as the test ends.
    await tester.pumpWidget(const SizedBox());
    c.detachTicker();
  });

  testWidgets('another scope\'s run leaves the dash', (tester) async {
    final c = controller(tester);
    await readout(tester, (controller: c, scope: PlaybackScope.allCuts));
    await play(tester, c);
    await looks(tester, 20);
    expect(c.shownPerSecond, isNotNull, reason: '⛔premise: it plays');
    expect(written(tester), '–/10 fps');
    await done(tester, c);
  });

  testWidgets('its place is as wide whatever it writes', (tester) async {
    final c = controller(tester);
    await readout(tester, (controller: c, scope: PlaybackScope.activeCut));
    final stopped = tester.getSize(find.byType(ShownPaceReadout));
    await play(tester, c);
    await looks(tester, 20);
    expect(written(tester), '10/10 fps', reason: '⛔premise');
    expect(tester.getSize(find.byType(ShownPaceReadout)), stopped);
    await done(tester, c);
    await readout(tester, null);
    expect(written(tester), '–/10 fps', reason: 'no run');
    expect(tester.getSize(find.byType(ShownPaceReadout)), stopped);
  });
}
