import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_wave_peaks.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/audio/engine_wave_views.dart';
import 'package:anicel/src/ui/audio/waveform_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../../helpers/exposure_of.dart';
import '../timeline/timeline_frame_geometry_probe.dart';

/// 🚨An SE row's waveform stands on its sound's frames at every zoom (card
/// a-waveform-drifts-from-its-sound-between-whole-pixel-zooms, 검증/서피스
/// 2026-12-23): a cell is a pixel more or less than its zoom's
/// (`timelineFrameEdge`), and a tile stepped by its first cell's width was
/// up to five frames off by its last — a sound drawn twice where two tiles
/// met, or not at all.
///
/// As it was found: a file with one frame of sound a second, its row's tiles
/// baked one after another and laid side by side.
void main() {
  const rate = ProjectFrameRate.ntsc(24);
  const across = 16;

  late GpuGridBatch batch;
  setUpAll(() => batch = GpuGridBatch(appGpuEngine));
  tearDownAll(() => batch.free());

  // Twelve seconds, heard from its fourth frame on frame 5: the second of
  // the file's sounds is the first heard, on frame 26.
  const heardFrom = 5;
  const leading = 3;
  const heard = 260;
  const last = heardFrom + heard;
  const sounding = [26, 50, 74, 98, 122, 146, 170, 194, 218, 242];
  // Loud all through, for where a band is and is not.
  final loud = AudioPeaks(
    bucketsPerSecond: waveformBucketsPerSecond,
    peaks: Float32List(12 * waveformBucketsPerSecond)..fillRange(0, 3600, 1),
  );
  final peaks = () {
    final samples = Float32List(12 * 48000);
    for (var frame = 0; frame < 288; frame += 24) {
      samples.fillRange(
        rate.frameToSample(frame, 48000),
        rate.frameToSample(frame + 1, 48000),
        0.8,
      );
    }
    return peaksFromSamples(samples: samples, channels: 1, sampleRate: 48000);
  }();

  /// The stretches of [inked] columns, each from its first to past its last.
  List<({int from, int to})> stretchesOf(Set<int> inked) {
    final stretches = <({int from, int to})>[];
    for (final column in inked.toList()..sort()) {
      if (stretches.isNotEmpty && stretches.last.to == column) {
        stretches.last = (from: stretches.last.from, to: column + 1);
      } else {
        stretches.add((from: column, to: column + 1));
      }
    }
    return stretches;
  }

  /// The device columns along the middle of a picture's band that carry
  /// ink, a picture [long] along its [axis].
  Iterable<int> inkedIn(Uint8List bytes, int long, Axis axis) sync* {
    for (var at = 0; at < long; at += 1) {
      final pixel = axis == Axis.horizontal
          ? across ~/ 2 * long + at
          : at * across + across ~/ 2;
      if (bytes[pixel * 4 + 3] != 0) {
        yield at;
      }
    }
  }

  /// The row's tiles with [sound] on it, laid side by side from frame 0.
  Set<int> byItsTiles(AudioPeaks sound, double cell, double dpr, Axis axis) {
    final row = TimelineRowCellsPainter(
      layer: Layer(
        id: const LayerId('se'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [Frame(id: const FrameId('f'), duration: last)],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('f'), length: last),
        },
      ),
      geometry: testFrameGeometry(
        frameCellExtent: cell,
        frameEndIndexExclusive: last,
      ),
      crossAxisExtent: across / dpr,
      exposureStateForLayer: exposureOf,
      colorScheme: const ColorScheme.dark(),
      baseTextStyle: const TextStyle(fontSize: 11),
      axis: axis,
      sounds: (
        sounds: [
          (
            startFrame: heardFrom,
            audibleFrames: heard,
            keyName: 'se-0',
            peaks: sound,
            leadingFrames: leading,
            gain: 1.0,
          ),
        ],
        frameRate: rate,
        ink: const Color(0xFFFFFFFF),
      ),
    );
    final span = timelineFrameWindowSpanFor(cell);
    final inked = <int>{};
    for (var from = 0; from < last; from += span) {
      int edge(int frame) => (timelineFrameEdge(frame, cell) * dpr).round();
      final starts = edge(from);
      final long = edge(from + span) - starts;
      final picture = axis == Axis.horizontal
          ? batch.picture(long, across)!
          : batch.picture(across, long)!;
      for (final (:peaks, :view) in row.wavesIn(from, from + span, dpr)) {
        batch.wave(picture, EngineWavePeaks.of(peaks), view);
      }
      inked.addAll(
        inkedIn(picture.read(), long, axis).map((at) => starts + at),
      );
      picture.free();
    }
    return inked;
  }

  /// The sound as a painter draws it over its strip, all of it at once —
  /// what the storyboard's rows show.
  Future<Set<int>> byThePainter(double cell, double dpr) async {
    final starts = timelineFrameEdge(heardFrom, cell);
    final extent = timelineFrameEdge(last, cell) - starts;
    final recorder = ui.PictureRecorder();
    WaveformPainter(
      peaks: peaks,
      frameRate: rate,
      pixelsPerFrame: extent / heard,
      color: const Color(0xFFFFFFFF),
      devicePixelRatio: dpr,
      leadingFrames: leading,
    ).paint(Canvas(recorder)..scale(dpr), Size(extent, across / dpr));
    final picture = recorder.endRecording();
    final long = (extent * dpr).round();
    final image = await picture.toImage(long, across);
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    final first = (starts * dpr).round();
    return {
      for (final at in inkedIn(bytes, long, Axis.horizontal)) first + at,
    };
  }

  // The zooms it was found at, by a frame's width: 77, 80, 100, 110 and
  // 151 % — and one a whole pixel wide, one under three.
  for (final cell in const [7.38, 7.67, 9.583, 10.54, 14.47, 5.0, 2.6]) {
    for (final dpr in const [1.0, 2.0]) {
      test('a sound loud all through fills its block from edge to edge, with '
          'no gap where two tiles meet — $cell pixels a frame, at $dpr', () {
        expect(stretchesOf(byItsTiles(loud, cell, dpr, Axis.horizontal)), [
          (
            from: (timelineFrameEdge(heardFrom, cell) * dpr).round(),
            to: (timelineFrameEdge(last, cell) * dpr).round(),
          ),
        ]);
      });

      test('each of its sounds is drawn once, on its own frame — $cell '
          'pixels a frame, at $dpr', () async {
        final byAxis = {
          for (final axis in Axis.values)
            axis: byItsTiles(peaks, cell, dpr, axis),
        };
        expect(byAxis[Axis.vertical], byAxis[Axis.horizontal]);
        final drawn = stretchesOf(byAxis[Axis.horizontal]!);
        // As far as an even way between the sound's two edges may be from a
        // cell's, and a bucket: the finest it can say.
        final bucket =
            cell * dpr * rate.approximateFps / waveformBucketsPerSecond;
        final near = dpr + bucket.ceil();
        expect(drawn, hasLength(sounding.length), reason: '$drawn');
        for (final (index, (:from, :to)) in drawn.indexed) {
          final frame = sounding[index];
          expect(
            from,
            closeTo(timelineFrameEdge(frame, cell) * dpr, near),
            reason: 'the sound on frame $frame starts there',
          );
          expect(
            to,
            closeTo(timelineFrameEdge(frame + 1, cell) * dpr, near),
            reason: 'the sound on frame $frame ends there',
          );
        }

        final painted = stretchesOf(await byThePainter(cell, dpr));
        expect(painted, hasLength(drawn.length));
        for (final (index, stretch) in painted.indexed) {
          for (final (tiled, whole) in [
            (drawn[index].from, stretch.from),
            (drawn[index].to, stretch.to),
          ]) {
            expect(
              tiled,
              closeTo(whole, 1),
              reason: 'one law: a tile\'s band is the strip\'s own ($index)',
            );
          }
        }
      });
    }
  }

  test('a sound\'s last column is its last edge\'s own, on a screen of a '
      'pixel and a half too — not the one a sum of its frames falls to', () {
    const cell = 9.583;
    for (var frames = 1; frames <= 400; frames += 1) {
      final ends = timelineFrameEdge(heardFrom + frames, cell);
      final last = engineWaveViewsOf(
        (
          peaks: loud,
          startFrame: heardFrom,
          audibleFrames: frames,
          leadingFrames: 0,
          gain: 1,
        ),
        on: (
          along: (frame) => timelineFrameEdge(frame, cell),
          origin: 0,
          from: 0,
          to: heardFrom + frames,
          axis: Axis.horizontal,
          across: 16,
          devicePixelRatio: 1.5,
          frameRate: rate,
        ),
        ink: const Color(0xFFFFFFFF),
      ).last;
      expect(
        last.length - last.along0,
        (ends * 1.5).round(),
        reason: '$frames frames',
      );
    }
  });
}
