import 'dart:math' as math;

import 'package:flutter/painting.dart' show Axis, Color;
import 'package:gpu_engine/gpu_engine.dart' show GpuWaveView;

import '../../models/project_frame_rate.dart';
import '../../services/audio/audio_peaks_extractor.dart';
import '../timeline/timeline_grid_tile_ops.dart' show timelineGridPackRgba;

/// A sound where a picture shows it along a frame axis: its [peaks], the
/// axis frame its audible part starts on, how many frames it is audible
/// for, how far into its file it is there, and its gain.
typedef EngineWaveSound = ({
  AudioPeaks peaks,
  int startFrame,
  int audibleFrames,
  int leadingFrames,
  double gain,
});

/// The frame axis a picture is drawn along: the logical pixel each frame's
/// leading edge stands at ([along]) and the picture's first column on that
/// scale ([origin]); the frame at or before that column ([from]) and the
/// one at or past its last ([to]); the axis it runs along, how far across
/// it the band stands, the device pixels to a logical one, and the rate its
/// frames are counted at.
typedef EngineWaveAxis = ({
  double Function(int frame) along,
  double origin,
  int from,
  int to,
  Axis axis,
  double across,
  double devicePixelRatio,
  ProjectFrameRate frameRate,
});

/// [sound]'s band as the waveform pass draws it into a picture laid [on] a
/// frame axis, in [ink] — the views ([GpuGridBatch.wave]) drawn one after
/// another into that picture. Every place a sound's band is drawn on the
/// engine asks it here: a row's tile, the viewer's face, the offset strip,
/// the viewer's page.
///
/// 🚨A SOUND LIES EVENLY BETWEEN ITS OWN TWO EDGES — from where its first
/// frame starts to where its last one ends, as `WaveformPainter` is given it
/// everywhere — so no frame of it stands a pixel off its cell, and each
/// picture that shows a part of it shows the same. A frame's own width says
/// nothing of the next: a cell is its zoom's give or take a pixel
/// (`timelineFrameEdge`). ↩️A picture stepped by the width of its FIRST
/// frame: 🔬at 80 % one is 7 or 8 pixels where the zoom's is 7.67, and by a
/// tile's end a sound stood up to five frames off its own, was drawn twice
/// where two tiles met, or not at all (card a-waveform-drifts-from-its-
/// sound-between-whole-pixel-zooms, 검증/서피스 2026-12-23).
///
/// Reckoned from the later of the picture's first frame and the sound's, a
/// whole frame into the file there. ↩️Each place reckoned its own view —
/// the row's tile this way, the viewer's page from its first column — the
/// same arithmetic twice and about to be four times (CLAUDE.md 절대명령 1).
///
/// A frame's pixels are the q8 the pass steps by, whose rounding builds up
/// frame after frame: where the frames a view runs would carry it past half
/// a device pixel — a whole file across a viewer's row, 43,200 frames for
/// half an hour — the band is reckoned afresh, a view at a time, each from
/// the column the one before it ends on.
List<GpuWaveView> engineWaveViewsOf(
  EngineWaveSound sound, {
  required EngineWaveAxis on,
  required Color ink,
}) {
  // 🚨A SOUND WITH NO BUCKET HAS NO BAND — no view, so no place hands its
  // peaks to the engine, which takes none of no lane or of an empty one
  // (`WavePeaks::new`: 「a sound with no lane has no waveform」) and
  // refuses in the paint that asked. A take being recorded is such a
  // sound till its first chunk says how many channels it has and fills
  // a bucket (`EditorVoiceRecording`, its live peaks). 🔬2026-11-23: its
  // row's tile threw in the first paints of every recording — seen where
  // `voice_record_preview_test` ran in a bundle behind a file that had
  // opened the engine; it opened none itself, and the Flutter pass draws
  // nothing of such a sound (`WaveformPainter`).
  if (sound.peaks.peaks.isEmpty) {
    return const [];
  }
  final dpr = on.devicePixelRatio;
  final soundEnd = sound.startFrame + sound.audibleFrames;
  final end = math.min(on.to, soundEnd);
  var first = math.max(on.from, sound.startFrame);
  if (end <= first) {
    return const [];
  }
  final starts = on.along(sound.startFrame);
  final ends = on.along(soundEnd);
  final perFrame = (ends - starts) / sound.audibleFrames;
  // The picture's column the sound's [frame] starts on.
  int columnOf(int frame) {
    final stands = frame == soundEnd
        ? ends
        : starts + (frame - sound.startFrame) * perFrame;
    return ((stands - on.origin) * dpr).round();
  }

  // Up to a pixel past its cell, a frame may start past the picture's first
  // column: the one before it holds that.
  if (first > sound.startFrame && columnOf(first) > 0) {
    first -= 1;
  }
  final exact = perFrame * dpr * 256;
  final frameQ8 = exact.round();
  final drift = (frameQ8 - exact).abs() / 256;
  final run = drift == 0 ? end - first : math.max(1, (0.5 / drift).floor());
  return [
    for (var base = first; base < end; base += run)
      (
        along0: -columnOf(base),
        length:
            columnOf(base + run < end ? base + run : soundEnd) -
            columnOf(base),
        vertical: on.axis == Axis.vertical,
        frameQ8: frameQ8,
        fpsNumerator: on.frameRate.numerator,
        fpsDenominator: on.frameRate.denominator,
        bucketsPerSecond: sound.peaks.bucketsPerSecond,
        leadingFrames: sound.leadingFrames + base - sound.startFrame,
        acrossQ8: (on.across * dpr * 256).round(),
        gainQ16: (sound.gain * 65536).round(),
        rgba: timelineGridPackRgba(ink),
      ),
  ];
}
