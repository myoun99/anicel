import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/timeline_coverage.dart' show drawingBlocks;
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart'
    show AudioPeaks, waveformBucketsPerSecond;
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/track_se_display.dart';
import 'package:anicel/src/ui/session/editor_voice_recording.dart';
import 'package:anicel/src/ui/playback/audio_recorder.dart';
import 'package:anicel/src/models/audio_sync_settings.dart';
import '../../helpers/canned_audio_recorder.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// The live take preview (REC1-C): while a take rolls, the armed lane
/// shows the planner's would-be landing — real block, real waveform lane,
/// recomputed at frame boundaries and NEVER through a session notify.
/// The collaborator the armed lane is read through — named so
/// `tool/mutation_run.dart` runs this file for it: the memo suite that also
/// names it asks about row IDENTITY, this one about the clone's contents.
TrackSeDisplay trackSeDisplayOf(EditorSessionManager session) =>
    session.trackSe;

void main() {
  // The rows these tests watch are drawn on the GPU engine, which the app
  // always has: a row's tile bakes its sounds' waves there. ↩️This file
  // opened none, so 「the REAL row pipeline」 below was the Flutter pass
  // — and the tile's threw in a take's first paints, unseen (2026-11-23,
  // `engineWaveViewsOf`; red in a bundle behind a file that had opened
  // the engine).
  setUpAll(openAppGpuEngine);

  EditorSessionManager session() => EditorSessionManager(
    initialProject: createDefaultProject(),
    audioConformStore: AudioConformStore(
      resolveConformPath: (_) => null,
      runner: (request) async => const ConformResult(
        outcome: ConformOutcome.undecodable,
        error: 'test stub',
      ),
      log: (_) {},
    ),
  )..appSettings.setAudioSyncSettings(
    const AudioSyncSettings(microphoneAllowed: true),
  );

  AudioRecording take() {
    final samples = Float32List(24000);
    for (var index = 0; index < samples.length; index += 1) {
      samples[index] = 0.25;
    }
    return AudioRecording(
      samples: samples,
      channels: 1,
      sampleRate: 48000,
      droppedFrames: 0,
    );
  }

  test('REC1-C: the preview lane lands the in-flight take and grows at '
      'frame boundaries; stop retires it for the real landing', () async {
    final manager = session();
    final laneId = manager.activeTrack.seLayers.first.id;
    manager.selectLayer(laneId);
    manager.voiceRecording.debugVoiceRecorderFactory = () => CannedAudioRecorder(take());

    expect(manager.voiceRecording.startVoiceRecording(), VoiceRecordStartResult.started);
    // The roll starts at frame 0: the frame being spoken into counts.
    final first = manager.voiceRecording.voiceRecordPreviewLane.value;
    expect(first, isNotNull);
    expect(first!.id, laneId);
    var block = drawingBlocks(first.timeline).single;
    expect(block.startIndex, 0);
    expect(block.length, 1);

    manager.playbackRig.playback.seekToGlobalFrame(3);
    final grown = manager.voiceRecording.voiceRecordPreviewLane.value!;
    block = drawingBlocks(grown.timeline).single;
    expect(block.length, 4);
    // The display clones serve the preview instance for the armed lane.
    expect(
      trackSeDisplayOf(manager).trackSeDisplayLayers.first.audioClips.single.filePath,
      EditorVoiceRecording.voiceRecordPreviewPath,
    );
    // And so do the rows every reader is handed: the take is another state,
    // so they are made again for it — not handed back from before the roll.
    expect(
      manager.layers
          .singleWhere((layer) => layer.id == laneId)
          .audioClips
          .single
          .filePath,
      EditorVoiceRecording.voiceRecordPreviewPath,
    );

    expect(await manager.voiceRecording.stopVoiceRecordingAndPlace(), isNull);
    expect(manager.voiceRecording.voiceRecordPreviewLane.value, isNull);
    expect(
      manager.voiceRecording.audioPeaksForDisplay(EditorVoiceRecording.voiceRecordPreviewPath),
      isNull,
    );
    // The committed lane carries the REAL take now, not the sentinel.
    final landed = manager.activeTrack.seLayers.first;
    expect(landed.audioClips.single.filePath, endsWith('.wav'));
    manager.dispose();
  });

  test('REC1-C: recorder chunks fold into the live envelope the sentinel '
      'path resolves to', () async {
    final manager = session();
    final laneId = manager.activeTrack.seLayers.first.id;
    manager.selectLayer(laneId);
    manager.voiceRecording.debugVoiceRecorderFactory = () => CannedAudioRecorder(take());
    expect(manager.voiceRecording.startVoiceRecording(), VoiceRecordStartResult.started);

    // Two full buckets.
    const perBucket = 48000 ~/ waveformBucketsPerSecond;
    final chunk = Float32List(2 * perBucket);
    for (var index = 0; index < chunk.length; index += 1) {
      chunk[index] = index < perBucket ? 0.5 : -0.75;
    }
    manager.voiceRecording.debugIngestVoiceRecordChunk(chunk, 1);
    manager.playbackRig.playback.seekToGlobalFrame(
      1,
    ); // A boundary publishes peaks.

    final peaks = manager.voiceRecording.audioPeaksForDisplay(
      EditorVoiceRecording.voiceRecordPreviewPath,
    );
    expect(peaks, isNotNull);
    expect(peaks!.bucketsPerSecond, waveformBucketsPerSecond);
    expect(peaks.peaks, hasLength(2));
    expect(peaks.peaks[0], closeTo(0.5, 1e-6));
    expect(peaks.peaks[1], closeTo(0.75, 1e-6));

    await manager.voiceRecording.stopVoiceRecordingAndPlace();
    manager.dispose();
  });

  // REC1-D: the METER folds a stereo frame the way the TAKE will. Three of
  // the four modes are the take's own fold (average / left / right); the
  // fourth — device — keeps every channel in the take, so it is a lane per
  // channel, as its file will be drawn (F-71-Q4).
  group('the live meter folds a stereo frame', () {
    /// 1200 frames, every one carrying (left, right), read back as the
    /// envelope that lands.
    Future<AudioPeaks> livePeaks(
      VoiceInputChannelMode mode, {
      required double left,
      required double right,
    }) async {
      final manager = session();
      manager.appSettings.setAudioSyncSettings(
        manager.appSettings.audioSyncSettings.value.copyWith(
          inputChannelMode: mode,
        ),
      );
      manager.selectLayer(manager.activeTrack.seLayers.first.id);
      manager.voiceRecording.debugVoiceRecorderFactory = () => CannedAudioRecorder(take());
      expect(manager.voiceRecording.startVoiceRecording(), VoiceRecordStartResult.started);

      final chunk = Float32List(2400);
      for (var frame = 0; frame < 1200; frame += 1) {
        chunk[frame * 2] = left;
        chunk[frame * 2 + 1] = right;
      }
      manager.voiceRecording.debugIngestVoiceRecordChunk(chunk, 2);
      manager.playbackRig.playback.seekToGlobalFrame(1);

      final peaks = manager.voiceRecording.audioPeaksForDisplay(
        EditorVoiceRecording.voiceRecordPreviewPath,
      )!;
      await manager.voiceRecording.stopVoiceRecordingAndPlace();
      manager.dispose();
      return peaks;
    }

    /// [livePeaks] as the single peak that lands.
    Future<double> peakOf(
      VoiceInputChannelMode mode, {
      required double left,
      required double right,
    }) async =>
        (await livePeaks(mode, left: left, right: right)).peaks.first;

    test('monoMix averages the pair', () async {
      expect(
        await peakOf(
          VoiceInputChannelMode.monoMix,
          left: 0.4,
          right: 0.8,
        ),
        closeTo(0.6, 1e-6),
      );
    });

    test('left and right each keep their own side', () async {
      expect(
        await peakOf(VoiceInputChannelMode.left, left: 0.4, right: 0.8),
        closeTo(0.4, 1e-6),
      );
      expect(
        await peakOf(VoiceInputChannelMode.right, left: 0.4, right: 0.8),
        closeTo(0.8, 1e-6),
      );
    });

    test('a side pick reads the MAGNITUDE, so a negative side still shows',
        () async {
      expect(
        await peakOf(VoiceInputChannelMode.left, left: -0.4, right: 0.8),
        closeTo(0.4, 1e-6),
      );
      expect(
        await peakOf(
          VoiceInputChannelMode.monoMix,
          left: -0.8,
          right: -0.4,
        ),
        closeTo(0.6, 1e-6),
        reason: 'the average is folded, then its size taken',
      );
    });

    test('⛔device is not a fold — the take keeps both, so each is its own '
        'lane, and the loudest is the one envelope', () async {
      final peaks = await livePeaks(
        VoiceInputChannelMode.device,
        left: 0.4,
        right: -0.8,
      );
      expect(
        [for (final lane in peaks.lanes) lane.first],
        [closeTo(0.4, 1e-6), closeTo(0.8, 1e-6)],
      );
      expect(
        peaks.peaks.first,
        closeTo(0.8, 1e-6),
        reason: 'an average would have answered 0.2 and a side pick 0.4',
      );
    });

    test('a fold keeps one lane', () async {
      final peaks = await livePeaks(
        VoiceInputChannelMode.monoMix,
        left: 0.4,
        right: 0.8,
      );
      expect(peaks.lanes, hasLength(1));
    });
  });

  testWidgets('REC1-C: the timeline shows the growing take WITHOUT a '
      'session notify — the preview channel alone rebuilds the row', (
    tester,
  ) async {
    final manager = session();
    addTearDown(manager.dispose);
    final lane = manager.activeTrack.seLayers.first;
    manager.selectLayer(lane.id);
    manager.voiceRecording.debugVoiceRecorderFactory = () => CannedAudioRecorder(take());

    await pumpTimelineHostOn(
      tester,
      manager,
      surface: const Size(800, 600),
      pixelsPerFrame: 48,
    );
    expect(manager.voiceRecording.startVoiceRecording(), VoiceRecordStartResult.started);
    await tester.pump();

    // The take's carrier block mounts its own SE drop target — proof the
    // REAL row pipeline (not an overlay) is drawing the preview.
    final dropKey = ValueKey<String>(
      'timeline-se-asset-drop-${lane.id.value}-0',
    );
    expect(find.byKey(dropKey), findsOneWidget);

    await manager.voiceRecording.stopVoiceRecordingAndPlace();
    await tester.pumpAndSettle();
    // The real landing keeps the block (same spot, real file now).
    expect(find.byKey(dropKey), findsOneWidget);
  });

  testWidgets('REC1-C follow-up: the STORYBOARD strip shows the growing '
      'take WITHOUT a session notify — the preview channel rebuilds the '
      'panel', (tester) async {
    final manager = session();
    addTearDown(manager.dispose);
    final lane = manager.activeTrack.seLayers.first;
    manager.selectLayer(lane.id);
    manager.voiceRecording.debugVoiceRecorderFactory = () => CannedAudioRecorder(take());

    await pumpStoryboardHostOn(
      tester,
      manager,
      surface: const Size(800, 600),
      pixelsPerFrame: 4,
    );

    // The armed lane's strip row carries no paper span yet.
    final paperKey = ValueKey<String>('storyboard-se-paper-${lane.id}-0');
    expect(find.byKey(paperKey), findsNothing);

    expect(manager.voiceRecording.startVoiceRecording(), VoiceRecordStartResult.started);
    await tester.pump();
    // The in-flight take paints through the REAL strip-row pipeline.
    expect(find.byKey(paperKey), findsOneWidget);

    await manager.voiceRecording.stopVoiceRecordingAndPlace();
    await tester.pumpAndSettle();
    // The real landing keeps the block (same spot, real file now).
    expect(find.byKey(paperKey), findsOneWidget);
  });
}

/// A microphone stand-in: start always succeeds at the take's rate and
/// stop hands the prepared take back once.
