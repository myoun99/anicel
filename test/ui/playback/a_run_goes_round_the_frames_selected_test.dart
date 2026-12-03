import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/playback_frame_mapping.dart';
import 'package:anicel/src/services/playback/playback_lap.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';

/// 🗣️playback-plays-the-selected-range (유저 2026-12-01): 「선택구간만 재생
/// 만들자. tvp처럼」 — and from the first frame selected, wherever the
/// playhead stands among them (「선택이 블록이면 블록의 중앙에 헤드가
/// 오는일이 발생해」, relayed 관제 17:13). The run's clock goes round the
/// frames selected ([PlaybackLap]); the run's axis stays its own.
void main() {
  Cut cut(String id, int duration) => Cut(
    id: CutId(id),
    name: id,
    layers: const [],
    duration: duration,
    canvasSize: const CanvasSize(width: 8, height: 8),
  );

  Project project() => Project(
    id: const ProjectId('project'),
    name: 'Project',
    // fps 10: one frame per 100ms keeps the test math readable.
    frameRate: const ProjectFrameRate.integer(10),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Track',
        cuts: [cut('cut-a', 4), cut('cut-b', 6)],
      ),
    ],
    createdAt: DateTime.utc(2026),
  );

  CanvasPlaybackController controller({
    String activeCut = 'cut-a',
    void Function(PlaybackPosition)? onStopped,
  }) {
    final c = CanvasPlaybackController(
      resolveProject: project,
      resolveActiveCutId: () => CutId(activeCut),
      resolveActiveTrackId: () => const TrackId('track'),
      resolveFrameRate: () => const ProjectFrameRate.integer(10),
      onStopped: onStopped,
    );
    addTearDown(c.dispose);
    return c;
  }

  testWidgets('🎯a run of the frames selected starts on the first of them, '
      'wherever the playhead stands among them', (tester) async {
    final c = controller()..attachTicker(const TestVSync());

    c.play(
      scope: PlaybackScope.allCuts,
      startGlobalFrame: 5,
      selected: (start: 3, endExclusive: 7),
    );

    expect(c.playlistFrame, 3);
    expect(c.lap, const PlaybackLap(start: 3, endExclusive: 7));
    c.stop();
    c.detachTicker();
  });

  testWidgets('🎯looping, it goes round them and back to the first', (
    tester,
  ) async {
    final c = controller()..attachTicker(const TestVSync());
    c.loopMode = PlaybackLoopMode.loop;
    c.play(scope: PlaybackScope.allCuts, selected: (start: 3, endExclusive: 7));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(c.playlistFrame, 5);
    // Four frames on from 3 is 7 — past the last selected, round to 3.
    await tester.pump(const Duration(milliseconds: 200));
    expect(c.playlistFrame, 3);
    expect(c.isPlaying, isTrue);
    c.stop();
    c.detachTicker();
  });

  testWidgets('🎯played once, it stops on the last of them', (tester) async {
    PlaybackPosition? stoppedAt;
    final c = controller(onStopped: (position) => stoppedAt = position)
      ..attachTicker(const TestVSync());
    c.loopMode = PlaybackLoopMode.once;
    c.play(scope: PlaybackScope.allCuts, selected: (start: 3, endExclusive: 7));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(c.isPlaying, isFalse);
    expect(stoppedAt?.globalFrameIndex, 6);
    c.detachTicker();
  });

  testWidgets('a seek stands among them, at the end nearest it', (
    tester,
  ) async {
    final c = controller()..attachTicker(const TestVSync());
    c.play(scope: PlaybackScope.allCuts, selected: (start: 3, endExclusive: 7));

    c.seekToGlobalFrame(9);
    expect(c.playlistFrame, 6);
    c.seekToGlobalFrame(0);
    expect(c.playlistFrame, 3);
    c.stop();
    c.detachTicker();
  });

  testWidgets('🎯a cut playing alone counts the track\'s frames selected on '
      'its own axis — its frame 0 is the track\'s 4', (tester) async {
    final c = controller(activeCut: 'cut-b')..attachTicker(const TestVSync());

    c.play(
      scope: PlaybackScope.activeCut,
      startGlobalFrame: 0,
      selected: (start: 5, endExclusive: 8),
    );

    expect(c.lap, const PlaybackLap(start: 1, endExclusive: 4));
    expect(c.position!.localFrameIndex, 1);
    c.stop();
    c.detachTicker();
  });

  testWidgets('frames selected that the run does not play leave it all its '
      'own, from where it was asked to start', (tester) async {
    final c = controller(activeCut: 'cut-b')..attachTicker(const TestVSync());

    c.play(
      scope: PlaybackScope.activeCut,
      startGlobalFrame: 2,
      selected: (start: 0, endExclusive: 3),
    );

    expect(c.lap, const PlaybackLap.whole(6));
    expect(c.playlistFrame, 2);
    c.stop();
    c.detachTicker();
  });

  testWidgets('nothing selected: the run goes round all its frames', (
    tester,
  ) async {
    final c = controller()..attachTicker(const TestVSync());
    c.play(scope: PlaybackScope.allCuts, startGlobalFrame: 5);
    expect(c.lap, PlaybackLap.whole(c.totalFrames));
    expect(c.playlistFrame, 5);
    c.stop();
    c.detachTicker();
  });
}
