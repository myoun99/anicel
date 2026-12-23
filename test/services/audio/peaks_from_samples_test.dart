import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/menu/project_settings_menu.dart';

/// The waveform envelope computed from decoded PCM, taking the loudest
/// channel instead of a mono downmix.
///
/// The cases that matter are the ones the old ffmpeg `-ac 1` path got
/// wrong: a downmix SUMS channels, so opposite-phase stereo cancels to
/// silence and a hard-panned effect halves — the waveform hiding sound that
/// plays perfectly well.
void main() {
  const rate = 48000;
  const buckets = 40; // 1200 samples per bucket

  Float32List interleave(List<double> left, List<double> right) {
    final out = Float32List(left.length * 2);
    for (var index = 0; index < left.length; index += 1) {
      out[index * 2] = left[index];
      out[index * 2 + 1] = right[index];
    }
    return out;
  }

  Float32List constant(double value, int frames) =>
      Float32List(frames)..fillRange(0, frames, value);

  group('the failures a mono downmix causes', () {
    test('opposite-phase stereo does not vanish', () {
      // L = +0.8, R = -0.8. Summed, this is silence — the old path drew a
      // flat line while the sound played.
      final samples = interleave(
        List<double>.filled(1200, 0.8),
        List<double>.filled(1200, -0.8),
      );
      final peaks = peaksFromSamples(
        samples: samples,
        channels: 2,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks, hasLength(1));
      expect(peaks.peaks[0], closeTo(0.8, 1e-6));
    });

    test('a hard-panned sound shows at its real size, not half', () {
      // Silence left, full right — a footstep panned right. A downmix
      // would draw it at 0.45.
      final samples = interleave(
        List<double>.filled(1200, 0.0),
        List<double>.filled(1200, 0.9),
      );
      final peaks = peaksFromSamples(
        samples: samples,
        channels: 2,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks[0], closeTo(0.9, 1e-6));
    });
  });

  group('envelope shape', () {
    test('each bucket holds its own maximum', () {
      final samples = Float32List(3600);
      for (var index = 0; index < 1200; index += 1) {
        samples[index] = 0.25;
        samples[1200 + index] = 0.5;
        samples[2400 + index] = 1.0;
      }
      final peaks = peaksFromSamples(
        samples: samples,
        channels: 1,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks.toList(), [0.25, 0.5, 1.0]);
    });

    test('a spike anywhere in a bucket survives it', () {
      // Buckets are a MAXIMUM, not an average: one loud sample must not be
      // averaged into invisibility.
      final samples = constant(0.0, 1200);
      samples[700] = 0.95;
      final peaks = peaksFromSamples(
        samples: samples,
        channels: 1,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks[0], closeTo(0.95, 1e-6));
    });

    test('magnitude ignores sign', () {
      final samples = Float32List.fromList(
        List<double>.generate(1200, (i) => i.isEven ? -0.7 : 0.3),
      );
      final peaks = peaksFromSamples(
        samples: samples,
        channels: 1,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks[0], closeTo(0.7, 1e-6));
    });

    test('a trailing partial bucket still lands', () {
      final peaks = peaksFromSamples(
        samples: constant(0.6, 1800),
        channels: 1,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks, hasLength(2));
      expect(peaks.peaks[1], closeTo(0.6, 1e-6));
    });

    test('over-unity input is capped at the band edge', () {
      // The bus has headroom; the DISPLAY band does not — a peak past 1
      // would paint outside its row.
      final peaks = peaksFromSamples(
        samples: constant(2.5, 1200),
        channels: 1,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks[0], 1.0);
    });
  });

  group('duration', () {
    test('the frame count matches the real length', () {
      // 2 seconds of stereo at 48k.
      final peaks = peaksFromSamples(
        samples: Float32List(48000 * 2 * 2),
        channels: 2,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.peaks, hasLength(80));
      expect(peaks.durationFrames(ProjectFrameRate.fps24), 48);
    });

    test('🎯pulled with a movie\'s pictures, it lasts that much less — '
        '12.5125 s cover 301 frames of 24, and pulled by 1001/1000 exactly '
        '300 (F-588)', () {
      final peaks = AudioPeaks(bucketsPerSecond: 80, peaks: Float32List(1001));
      expect(peaks.durationFrames(ProjectFrameRate.fps24), 301);
      expect(
        peaks.durationFrames(
          ProjectFrameRate.fps24,
          pull: (numerator: 1001, denominator: 1000),
        ),
        300,
      );
    });
  });

  test('🚨a sound lasts as long as its samples, not its buckets — a take of '
      'any number of frames, pulled to 24, is that many', () {
    const take = ProjectFrameRate.ntsc(24);
    for (final frames in [1, 2, 3, 100, 300, 301]) {
      final fold =
          AudioPeaksOfWindows(
            channels: 1,
            sampleRate: rate,
            bucketsPerSecond: waveformBucketsPerSecond,
          )..add(Float32List(take.frameToSample(frames, rate) ~/ 2))
           ..add(
             Float32List((take.frameToSample(frames, rate) + 1) ~/ 2),
           );
      final peaks = fold.finish();
      expect(
        peaks.long,
        (samples: take.frameToSample(frames, rate), sampleRate: rate),
        reason: 'every window of it',
      );
      expect(peaks.durationFrames(take), frames, reason: '$frames, its own');
      expect(
        peaks.durationFrames(
          ProjectFrameRate.fps24,
          pull: (numerator: 1001, denominator: 1000),
        ),
        frames,
        reason: '$frames, pulled',
      );
      expect(
        peaks.durationSeconds,
        take.frameToSample(frames, rate) / rate,
      );
    }
  });

  test('🎯folded a window at a time, the envelope is the whole buffer\'s — a '
      'bucket runs on across a window\'s edge (a conform\'s making measures '
      'its sound so)', () {
    final samples = Float32List(2 * 1001);
    for (var index = 0; index < samples.length; index += 1) {
      samples[index] = ((index * 37) % 199 - 99) / 100.0;
    }
    // 300 Hz at 40 a second: seven frames and a half a bucket, so the cuts
    // land inside buckets as well as on their edges.
    final whole = peaksFromSamples(
      samples: samples,
      channels: 2,
      sampleRate: 300,
      bucketsPerSecond: 40,
    );
    const cuts = [0, 3, 8, 10, 11, 500, 1001];
    final fold = AudioPeaksOfWindows(
      channels: 2,
      sampleRate: 300,
      bucketsPerSecond: 40,
    );
    for (var index = 1; index < cuts.length; index += 1) {
      fold.add(
        Float32List.sublistView(samples, cuts[index - 1] * 2, cuts[index] * 2),
      );
    }
    final folded = fold.finish();

    expect(folded.peaks, whole.peaks);
    expect(folded.lanes, whole.lanes);
    expect(whole.peaks, hasLength(134), reason: '1001 / 7.5, the last in part');
  });

  test('🚨a bucket ends where its stretch of time does, whole samples or not '
      '— a sound near the end of a long file is folded where it stands', () {
    // 44.1 kHz at 80 a second: 551.25 samples a bucket. ↩️Folded 551 at a
    // time, the 59th second landed in bucket 4722 and the minute took 4803.
    const cd = 44100;
    final samples = Float32List(60 * cd);
    samples[59 * cd] = 0.5;
    samples[30 * cd - 1] = 0.25;
    // Bucket 1 starts a quarter past sample 551: that one is bucket 0's.
    samples[551] = 0.75;
    samples[552] = 1;
    final peaks = peaksFromSamples(
      samples: samples,
      channels: 1,
      sampleRate: cd,
      bucketsPerSecond: 80,
    ).peaks;
    expect(peaks, hasLength(60 * 80));
    expect(
      [
        for (var bucket = 0; bucket < peaks.length; bucket += 1)
          if (peaks[bucket] > 0) (bucket, peaks[bucket]),
      ],
      [(0, 0.75), (1, 1), (30 * 80 - 1, 0.25), (59 * 80, 0.5)],
      reason: 'either side of bucket 1\'s start, the last sample of second 29 '
          'and the first of second 59',
    );
  });

  test('a sound\'s buckets are whole samples at every rate a project may '
      'have', () {
    for (final rate in ProjectSettingsMenu.audioSampleRatePresets) {
      expect(rate % waveformBucketsPerSecond, 0, reason: '$rate Hz');
    }
  });

  // 🗣️F-71-Q4 (유저 2026-11-05) 「L · R 두 줄」.
  group('a lane per channel', () {
    test('each channel keeps its own envelope, in the file\'s order, and the '
        'loudest of them is still the one envelope', () {
      final samples = interleave(
        List<double>.filled(2400, 0.3),
        [...List<double>.filled(1200, 0.0), ...List<double>.filled(1200, -0.9)],
      );
      final peaks = peaksFromSamples(
        samples: samples,
        channels: 2,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.lanes, hasLength(2));
      expect(peaks.lanes[0], [closeTo(0.3, 1e-6), closeTo(0.3, 1e-6)]);
      expect(peaks.lanes[1], [0, closeTo(0.9, 1e-6)]);
      expect(peaks.peaks, [closeTo(0.3, 1e-6), closeTo(0.9, 1e-6)]);
    });

    test('a mono sound is one lane, its envelope', () {
      final peaks = peaksFromSamples(
        samples: constant(0.5, 1200),
        channels: 1,
        sampleRate: rate,
        bucketsPerSecond: buckets,
      );
      expect(peaks.lanes, hasLength(1));
      expect(peaks.lanes.single, same(peaks.peaks));
    });
  });

  group('degenerate input', () {
    test('empty, zero-channel and zero-rate inputs stay empty', () {
      for (final probe in [
        peaksFromSamples(
          samples: Float32List(0),
          channels: 1,
          sampleRate: rate,
        ),
        peaksFromSamples(
          samples: constant(0.5, 100),
          channels: 0,
          sampleRate: rate,
        ),
        peaksFromSamples(
          samples: constant(0.5, 100),
          channels: 1,
          sampleRate: 0,
        ),
      ]) {
        expect(probe.peaks, isEmpty);
      }
    });

    test('a bucket rate above the sample rate does not divide by zero', () {
      final peaks = peaksFromSamples(
        samples: constant(0.5, 100),
        channels: 1,
        sampleRate: 100,
        bucketsPerSecond: 1000,
      );
      expect(peaks.peaks, isEmpty);
    });
  });
}
