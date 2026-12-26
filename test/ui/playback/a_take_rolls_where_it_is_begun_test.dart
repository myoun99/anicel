import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/audio_sync_settings.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/timeline_coverage.dart' show drawingBlocks;
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/audio_recorder.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/voice_take_processing.dart'
    show micGainFactor;

import '../../helpers/canned_audio_recorder.dart';
import '../../helpers/fake_playback_transport.dart';
import '../../helpers/written_wav.dart';

/// 🚨★★★**A TAKE ROLLS WHERE IT IS BEGUN** (card a-take-begun-past-the-end-
/// of-the-film-is-thrown-away, 2026-12-19) — the frame pressed on is where
/// the roll starts and where the take lands, past the film's end as on it;
/// and what was spoken is kept whatever becomes of its place.
void main() {
  /// A session over the default project — one cut, [filmOf] frames of film —
  /// recording [seconds] of sound, its playback on the test's clock.
  EditorSessionManager session({
    required double seconds,
    int countInSeconds = 0,
    int micGainDb = 0,
    bool denoiseVoice = false,
  }) {
    final manager = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: AudioConformStore(
        resolveConformPath: (_) => null,
        runner: (request) async => const ConformResult(
          outcome: ConformOutcome.undecodable,
          error: 'test stub',
        ),
        log: (_) {},
      ),
    );
    addTearDown(manager.dispose);
    manager.appSettings.setAudioSyncSettings(
      AudioSyncSettings(
        microphoneAllowed: true,
        countInSeconds: countInSeconds,
        micGainDb: micGainDb,
        denoiseVoice: denoiseVoice,
      ),
    );
    manager.playbackRig.playback.attachTicker(const TestVSync());
    manager.voiceRecording.debugVoiceRecorderFactory = () =>
        CannedAudioRecorder(
          AudioRecording(
            samples: Float32List((seconds * 48000).round())
              ..fillRange(0, (seconds * 48000).round(), 0.25),
            channels: 1,
            sampleRate: 48000,
            droppedFrames: 0,
          ),
        );
    return manager;
  }

  int filmOf(EditorSessionManager manager) =>
      manager.activeTrack.cuts.single.duration;

  Layer laneOf(EditorSessionManager manager) =>
      manager.activeTrack.seLayers.first;

  /// [time] goes by a frame of the app's at a time: a run shows every
  /// picture, so it goes on one at each whatever time went by.
  Future<void> goes(WidgetTester tester, Duration time) async {
    const appFrame = Duration(milliseconds: 10);
    await tester.pump();
    for (var gone = Duration.zero; gone < time; gone += appFrame) {
      await tester.pump(appFrame);
    }
  }

  void record(EditorSessionManager manager) => expect(
    manager.voiceRecording.startVoiceRecording(),
    VoiceRecordStartResult.started,
  );

  ({int start, int length}) blockOf(Layer lane) {
    final block = drawingBlocks(lane.timeline).single;
    return (start: block.startIndex, length: block.length);
  }

  for (final mode in PlaybackLoopMode.values) {
    testWidgets('🚨pressed past the film\'s end on a cut\'s runway, the roll '
        'runs on from there and the take lands there whole, the cut still '
        'stood in (${mode.name})', (tester) async {
      final manager = session(seconds: 1.5);
      final film = filmOf(manager);
      final playback = manager.playbackRig.playback..loopMode = mode;
      manager.selectLayer(laneOf(manager).id);
      manager.selectFrameIndex(film + 2);
      final cut = manager.activeCutId;
      expect(manager.editingGlobalFrame, film + 2, reason: 'the premise');

      record(manager);
      expect(playback.playlistFrame, film + 2);
      expect(
        manager.playbackRig.prerenderScheduler.demand,
        isNot(isA<PlayingDemand>()),
        reason: 'no picture of the film is ahead of it',
      );
      await goes(tester, const Duration(milliseconds: 1260)); // 30 frames.

      expect(playback.isPlaying, isTrue);
      expect(playback.playlistFrame, film + 32);
      expect(manager.voiceRecording.isVoiceRecording.value, isTrue);
      expect(
        blockOf(manager.voiceRecording.voiceRecordPreviewLane.value!),
        (start: film + 2, length: 31),
        reason: 'the row shows it grow',
      );
      expect(
        manager.playheadCursors.cutFrameNow(),
        film + 32,
        reason: 'the timeline\'s playhead goes with it',
      );

      expect(await manager.voiceRecording.stopVoiceRecordingAndPlace(), isNull);
      expect(playback.isPlaying, isFalse);
      expect(blockOf(laneOf(manager)), (start: film + 2, length: 36));
      expect(manager.activeCutId, cut);
      expect(manager.editingGlobalFrame, film + 32);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('parked past the film\'s end with no cut stood in, it lands '
      'there too, and the playhead is parked where it stopped', (tester) async {
    final manager = session(seconds: 0.5);
    final film = filmOf(manager);
    manager.selectLayer(laneOf(manager).id);
    manager.selectGlobalFrame(film + 5);
    expect(manager.activeCutOrNull, isNull, reason: 'the premise');

    record(manager);
    await goes(tester, const Duration(milliseconds: 510)); // 12 frames.
    expect(await manager.voiceRecording.stopVoiceRecordingAndPlace(), isNull);

    final taken = manager.activeTrack.seLayers.singleWhere(
      (lane) => lane.audioClips.isNotEmpty,
    );
    expect(blockOf(taken), (start: film + 5, length: 12));
    expect(manager.activeCutOrNull, isNull);
    expect(manager.editingGlobalFrame, film + 17);
    await tester.pumpAndSettle();
  });

  testWidgets('a range over the film\'s end is punched into to its own end, '
      'and only the film\'s frames are asked pictures of', (tester) async {
    final manager = session(seconds: 8);
    final film = filmOf(manager);
    manager.projectSettings.setProjectFps(4);
    final lane = laneOf(manager).id;
    manager.selectLayer(lane);
    manager.frameRangeSelection.value = TimelineFrameRangeSelection(
      layerId: lane,
      startIndex: film - 2,
      endIndexExclusive: film + 4,
    );

    record(manager);
    final playback = manager.playbackRig.playback;
    expect(playback.playlistFrame, film - 14, reason: 'three seconds ahead');
    final asked = manager.playbackRig.prerenderScheduler.demand!;
    expect(asked, isA<PlayingDemand>());
    expect(asked.length, 14);
    await goes(tester, const Duration(milliseconds: 5010)); // 20 frames.

    expect(playback.playlistFrame, film + 6);
    expect(asked.length, 0, reason: 'the film is behind it');
    expect(await manager.voiceRecording.stopVoiceRecordingAndPlace(), isNull);
    expect(blockOf(laneOf(manager)), (start: film - 2, length: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('🚨begun on the film with the loop off, it runs on past the '
      'film\'s end to the button, and lands whole', (tester) async {
    final manager = session(seconds: 1.5);
    final film = filmOf(manager);
    final playback = manager.playbackRig.playback
      ..loopMode = PlaybackLoopMode.once;
    manager.selectLayer(laneOf(manager).id);
    manager.selectFrameIndex(film - 6);
    final cut = manager.activeCutId;

    record(manager);
    final asked = manager.playbackRig.prerenderScheduler.demand!;
    expect(asked, isA<PlayingDemand>());
    expect(asked.length, 6, reason: 'the film\'s frames that are left');
    await goes(tester, const Duration(milliseconds: 1510)); // 36 frames.

    expect(playback.isPlaying, isTrue);
    expect(playback.playlistFrame, film + 30);
    expect(await manager.voiceRecording.stopVoiceRecordingAndPlace(), isNull);
    expect(blockOf(laneOf(manager)), (start: film - 6, length: 36));
    expect(manager.activeCutId, cut);
    expect(manager.editingGlobalFrame, film + 30);
    await tester.pumpAndSettle();
  });

  testWidgets('begun on the film with the loop on, its one lap is the take', (
    tester,
  ) async {
    final manager = session(seconds: 1.5);
    final film = filmOf(manager);
    manager.selectLayer(laneOf(manager).id);
    manager.selectFrameIndex(film - 6);

    record(manager);
    await goes(tester, const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(manager.playbackRig.playback.isPlaying, isFalse);
    expect(manager.voiceRecording.isVoiceRecording.value, isFalse);
    final block = blockOf(laneOf(manager));
    expect(block.start, film - 6);
    expect(block.length, lessThanOrEqualTo(6));
  });

  testWidgets('a range on the film rolls the film, round and round as it '
      'plays there', (tester) async {
    final manager = session(seconds: 8);
    final film = filmOf(manager);
    final lane = laneOf(manager).id;
    manager.selectLayer(lane);
    manager.frameRangeSelection.value = TimelineFrameRangeSelection(
      layerId: lane,
      startIndex: film - 2,
      endIndexExclusive: film,
    );

    record(manager);
    final playback = manager.playbackRig.playback;
    expect(playback.lap!.endExclusive, film);
    expect(
      manager.playbackRig.prerenderScheduler.demand!.length,
      film,
      reason: 'the loop\'s every frame, the ones behind the playhead too',
    );
    playback.stop();
    await tester.pumpAndSettle();
  });

  testWidgets('a take whose row went away meanwhile is kept in the pool — '
      'one step, and said — through the chain it was recorded with', (
    tester,
  ) async {
    final manager = session(
      seconds: 2.5,
      countInSeconds: 2,
      micGainDb: 6,
      denoiseVoice: true,
    );
    manager.voiceRecording.debugVoiceDenoiser = (samples, _, _) =>
        Float32List(samples.length)..fillRange(0, samples.length, 0.125);
    final lanes = manager.activeTrack.seLayers.length;
    // Off every SE row, so the press opens the take one of its own — and an
    // undo pressed while it is counted in takes that away again.
    manager.selectLayer(manager.activeLayerId!);
    record(manager);
    expect(manager.activeTrack.seLayers, hasLength(lanes + 1));
    manager.undo();
    expect(manager.activeTrack.seLayers, hasLength(lanes));
    await tester.pump(const Duration(milliseconds: 2100));
    final pool = manager.mediaPool;
    expect(pool.mediaAssets, isEmpty, reason: 'the premise');

    expect(
      await manager.voiceRecording.stopVoiceRecordingAndPlace(),
      manager.uiStrings.recordKeptInPool,
    );

    final kept = pool.mediaAssets.single;
    expect(manager.projectFile.projectHoldsMediaBytes(kept.path), isTrue);
    final heard = readWrittenWav(
      (await manager.projectFile.mediaByteSourceFor(kept.path)).readSync(),
    );
    expect(heard.length, 24000, reason: 'all half a second of it');
    expect(
      heard.samples.first,
      closeTo(0.125 * micGainFactor(6), 1e-3),
      reason: 'the room taken out of it, then 6 dB louder',
    );
    manager.undo();
    expect(pool.mediaAssets, isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('a take stopped in its count-in was none: nothing is kept', (
    tester,
  ) async {
    final manager = session(seconds: 1, countInSeconds: 2);
    manager.selectLayer(laneOf(manager).id);
    record(manager);
    await tester.pump(const Duration(seconds: 1));

    expect(
      await manager.voiceRecording.stopVoiceRecordingAndPlace(),
      manager.uiStrings.recordPlacementFailed,
    );
    expect(manager.mediaPool.mediaAssets, isEmpty);
    await tester.pumpAndSettle();
  });

  // Card a-viewer-stays-lit-as-playing-when-a-recording-takes-the-sound.
  testWidgets('🚨the count-in\'s end stops what was played during it, as a '
      'press would', (tester) async {
    final manager = session(seconds: 3, countInSeconds: 2);
    final viewer = FakePlaybackTransport();
    addTearDown(viewer.dispose);
    manager.playbackRig.transports.add(viewer);
    manager.selectLayer(laneOf(manager).id);
    record(manager);
    await tester.pump(const Duration(seconds: 1));
    viewer.play();
    await tester.pump(const Duration(milliseconds: 1100));

    expect(manager.playbackRig.playback.isPlaying, isTrue);
    expect(viewer.isPlaying, isFalse);
    expect(manager.voiceRecording.isVoiceRecording.value, isTrue);
    expect(await manager.voiceRecording.stopVoiceRecordingAndPlace(), isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('a run of the canvas\'s own begun during the count-in carries '
      'the take on', (tester) async {
    final manager = session(seconds: 3, countInSeconds: 2);
    manager.selectLayer(laneOf(manager).id);
    manager.selectFrameIndex(0);
    record(manager);
    await tester.pump(const Duration(milliseconds: 1500));
    final playback = manager.playbackRig.playback
      ..play(scope: PlaybackScope.allCuts, startGlobalFrame: 0);
    await goes(tester, const Duration(milliseconds: 600)); // Past 2 s.

    expect(manager.voiceRecording.isVoiceRecording.value, isTrue);
    expect(playback.playlistFrame, 14, reason: 'not put back to its start');
    playback.stop();
    await tester.pumpAndSettle();
  });
}
