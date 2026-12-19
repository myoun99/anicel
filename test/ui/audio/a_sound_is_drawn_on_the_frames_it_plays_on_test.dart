import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_wave_peaks.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/audio/engine_wave_views.dart';
import 'package:anicel/src/ui/audio/waveform_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

/// 🚨A waveform stands on the frames its sound plays on (card
/// the-waveform-starts-half-a-frame-before-the-sound, 2026-12-19).
///
/// From the samples to the pixels, as the app folds and draws them: a file
/// whose sound starts on one frame's first sample and ends on another's
/// last, drawn by each of the two that draw a band — the engine's pass and
/// the Flutter painter. 🔬Before: a sound from frame 3 was drawn from 2.46,
/// one from frame 25 from 24.44, one from 100 from 99.63 (the app, release).
void main() {
  // Forty pixels a frame: a bucket is three and a fifth of them at 24
  // frames a second, so one drawn too early is seen.
  const perFrame = 40;
  const across = 16;

  late GpuGridBatch batch;
  setUpAll(() => batch = GpuGridBatch(appGpuEngine));
  tearDownAll(() => batch.free());

  /// The pixels along [bytes]' middle that carry ink, a picture [width]
  /// long: the first, and the one past the last.
  ({int first, int end}) inked(Uint8List bytes, int width) {
    final shown = [
      for (var x = 0; x < width; x += 1)
        if (bytes[(across ~/ 2 * width + x) * 4 + 3] != 0) x,
    ];
    expect(shown, isNotEmpty, reason: 'LIVENESS: the sound is drawn');
    expect(
      shown,
      hasLength(shown.last + 1 - shown.first),
      reason: 'one run, with no gap in it',
    );
    return (first: shown.first, end: shown.last + 1);
  }

  Future<({int first, int end})> byThePainter(
    AudioPeaks peaks,
    ProjectFrameRate rate, {
    required int leading,
    required int frames,
  }) async {
    final width = frames * perFrame;
    final recorder = ui.PictureRecorder();
    WaveformPainter(
      peaks: peaks,
      frameRate: rate,
      pixelsPerFrame: perFrame.toDouble(),
      color: const Color(0xFFFFFFFF),
      devicePixelRatio: 1,
      leadingFrames: leading,
    ).paint(Canvas(recorder), Size(width.toDouble(), across.toDouble()));
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, across);
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    return inked(bytes, width);
  }

  ({int first, int end}) byTheEngine(
    AudioPeaks peaks,
    ProjectFrameRate rate, {
    required int leading,
    required int frames,
  }) {
    final width = frames * perFrame;
    final picture = batch.picture(width, across)!;
    addTearDown(picture.free);
    for (final view in engineWaveViewsOf(
      (
        peaks: peaks,
        startFrame: 0,
        audibleFrames: frames,
        leadingFrames: leading,
        gain: 1,
      ),
      on: (
        along: (frame) => frame * perFrame.toDouble(),
        origin: 0,
        from: 0,
        to: frames,
        axis: Axis.horizontal,
        across: across.toDouble(),
        devicePixelRatio: 1,
        frameRate: rate,
      ),
      ink: const Color(0xFFFFFFFF),
    )) {
      batch.wave(picture, EngineWavePeaks.of(peaks), view);
    }
    return inked(picture.read(), width);
  }

  const rates = {
    '24': ProjectFrameRate.fps24,
    '23.976': ProjectFrameRate.ntsc(24),
    '30': ProjectFrameRate.integer(30),
  };
  for (final MapEntry(key: name, value: rate) in rates.entries) {
    for (final sampleRate in const [44100, 48000]) {
      test('$name frames a second, $sampleRate Hz', () async {
        // Near the file's start, past its first second, and a minute in —
        // by where a fold a fraction of a sample short had drifted.
        for (final (from, frames) in const [(3, 2), (25, 4), (1441, 3)]) {
          final start = rate.frameToSample(from, sampleRate);
          final end = rate.frameToSample(from + frames, sampleRate);
          final samples = Float32List(
            rate.frameToSample(from + frames + 3, sampleRate),
          )..fillRange(start, end, 0.8);
          final peaks = peaksFromSamples(
            samples: samples,
            channels: 1,
            sampleRate: sampleRate,
          );
          // The strip from two frames before the sound to two after it.
          final leading = from - 2;
          final shown = frames + 4;
          final drawn = {
            'the painter': await byThePainter(
              peaks,
              rate,
              leading: leading,
              frames: shown,
            ),
            'the engine': byTheEngine(
              peaks,
              rate,
              leading: leading,
              frames: shown,
            ),
          };
          // A bucket is the finest it can say: an edge inside one draws the
          // whole of it, so a column of it may stand up to a bucket out.
          final bucket =
              perFrame * rate.approximateFps / waveformBucketsPerSecond;
          for (final MapEntry(key: by, value: band) in drawn.entries) {
            final reason = '$by: frames $from to ${from + frames}, $band';
            expect(
              band.first,
              inInclusiveRange(2 * perFrame - bucket.ceil(), 2 * perFrame),
              reason: reason,
            );
            expect(
              band.end,
              inInclusiveRange(
                (2 + frames) * perFrame,
                (2 + frames) * perFrame + bucket.ceil(),
              ),
              reason: reason,
            );
          }
          expect(
            drawn['the painter'],
            drawn['the engine'],
            reason: 'one law: the two draw it on the same pixels',
          );
        }
      });
    }
  }

  test('a sound that starts where a bucket does starts on its frame\'s own '
      'first pixel', () {
    // Two frames at 24 are twenty-five buckets: every even frame's edge is
    // a bucket's.
    const rate = ProjectFrameRate.fps24;
    final samples = Float32List(48000)
      ..fillRange(
        rate.frameToSample(4, 48000),
        rate.frameToSample(6, 48000),
        0.8,
      );
    final peaks = peaksFromSamples(
      samples: samples,
      channels: 1,
      sampleRate: 48000,
    );
    expect(
      byTheEngine(peaks, rate, leading: 2, frames: 6),
      (first: 2 * perFrame, end: 4 * perFrame),
    );
  });
}
