import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/audio/audio_conform_runner.dart'
    show runFilterHere;
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/playback/playback_frame_mapping.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/export/export_audio_mix.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/playback/audio_playback_schedule.dart';

import '../../helpers/project_scratch_folder.dart';

/// 🚨WHAT AN EXPORT WRITES OF AN S ROW IS WHAT PLAYBACK PLAYS OF IT, ITS
/// EFFECTS AND ALL (board `audio-fx-second-effect-and-presets`, 검증
/// 2026-11-25: a セリフ preset played through its effects and the movie
/// was written without them).
///
/// The export walk handed a span's laying-out the row's sound and not its
/// filters, so the one door every road bakes through
/// ([audioMixScheduleFrom]) was never asked to. The row is handed now, and
/// the sound and the filters both read off it — the movie's mix and the
/// sound-only file are this one plan.
void main() {
  const rate = ProjectFrameRate.fps24;
  const sampleRate = 48000;
  const clip = FrameId('f');

  /// Thirty frames of a well-mixed stereo sound.
  final sound = Float32List(2 * rate.frameToSample(30, sampleRate));
  for (var index = 0; index < sound.length; index += 1) {
    sound[index] = ((index * 7919) % 2001) / 1000.0 - 1.0;
  }

  LayerEffect equalizer({bool enabled = true}) => LayerEffect(
    id: const EffectId('eq'),
    kind: EffectKind.equalizer,
    enabled: enabled,
    parameters: {
      'lowCut': EffectParameter(value: 120),
      'highCut': EffectParameter(value: 3000),
      'lowGain': EffectParameter(value: 6),
      'highGain': EffectParameter(value: -9),
    },
  );

  /// The sound on frames 2..7 of the row, three frames into its file.
  Layer seRow(List<LayerEffect> effects) => Layer(
    id: const LayerId('se'),
    name: 'SE',
    kind: LayerKind.se,
    frames: [Frame(id: clip, duration: 1, strokes: const [])],
    timeline: {2: const TimelineExposure.drawing(clip, length: 6)},
    audioClips: [
      AudioClip(filePath: '/take.wav', frameId: clip, offsetFrames: 3),
    ],
    effects: effects,
  );

  Cut cutOf({List<Layer> rows = const []}) => Cut(
    id: const CutId('a'),
    name: 'A',
    duration: 10,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [...rows, createCameraLayer(cutId: const CutId('a'))],
  );

  Project projectOf({
    List<Layer> trackRows = const [],
    List<Layer> cutRows = const [],
  }) => Project(
    id: const ProjectId('p'),
    name: 'P',
    frameRate: rate,
    cameraSize: const CanvasSize(width: 32, height: 18),
    createdAt: DateTime.utc(2026, 11, 25),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'V',
        seLayers: trackRows,
        cuts: [cutOf(rows: cutRows)],
      ),
    ],
  );

  List<ScheduledAudioClip> exportedPlan(Project project) =>
      buildExportAudioPlan(
        plan: [
          for (var index = 0; index < 10; index += 1)
            ExportFrameTask(
              cut: project.tracks.single.cuts.single,
              frameIndex: index,
            ),
        ],
        project: project,
      );

  /// The bytes of the mix an export of [project] writes.
  Future<Uint8List> exportedWav(Project project) async {
    final store = AudioConformStore(
      resolveConformPath: (_) => null,
      runner: (request) async => ConformResult(
        outcome: ConformOutcome.built,
        samples: sound,
        channels: 2,
        sampleRate: sampleRate,
        frames: sound.length ~/ 2,
      ),
      filterRunner: (request) async => runFilterHere(request),
      log: (_) {},
    );
    addTearDown(store.dispose);
    final folder = Directory.systemTemp.createTempSync('a_row_exported');
    addTearDown(() => deleteAfterSessionEnds(folder));
    final path = '${folder.path}/mix.wav';
    final written = await writeExportAudioMixWav(
      schedule: exportedPlan(project),
      rate: rate,
      totalFrames: 10,
      sampleRate: sampleRate,
      resolveSource: exportSourcesOf(store),
      outputPath: path,
    );
    expect(written, isTrue, reason: '⛔premise: the row sounds');
    return File(path).readAsBytesSync();
  }

  test("🎯an export lays a track row's span as playback lays it — its "
      'effects too', () {
    final project = projectOf(trackRows: [seRow([equalizer()])]);
    final played = buildAudioPlaybackSchedule(
      window: const PlaybackWindow(
        trackId: TrackId('t'),
        trackStart: 0,
        frames: 10,
      ),
      project: project,
      rate: rate,
      durationSecondsFor: (_) => 100,
    );
    expect(played.single.filters, isNotNull, reason: '⛔premise');
    expect(exportedPlan(project), played);
  });

  test("a cut's own row is written through its effects as a track's is",
      () {
    final onTheTrack = exportedPlan(
      projectOf(trackRows: [seRow([equalizer()])]),
    );
    final inTheCut = exportedPlan(projectOf(cutRows: [seRow([equalizer()])]));
    expect(inTheCut.single.filters, isNotNull);
    expect(inTheCut.single.filters, onTheTrack.single.filters);
  });

  test('🎯an effect switched on changes the bytes the export writes',
      () async {
    final bare = await exportedWav(projectOf(trackRows: [seRow(const [])]));
    final through = await exportedWav(
      projectOf(trackRows: [seRow([equalizer()])]),
    );
    expect(through, hasLength(bare.length));
    expect(through, isNot(equals(bare)));
  });

  test('🎯an effect switched off writes the very bytes of none', () async {
    final bare = await exportedWav(projectOf(trackRows: [seRow(const [])]));
    final off = await exportedWav(
      projectOf(trackRows: [seRow([equalizer(enabled: false)])]),
    );
    expect(off, bare);
  });
}
