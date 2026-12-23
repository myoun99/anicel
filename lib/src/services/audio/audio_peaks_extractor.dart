/// Waveform peaks — the data type and the fold that computes it from
/// conformed PCM. (This file once held an ffmpeg-based extractor; the
/// EXPORT-AUDIO round removed ffmpeg from every audio path, and peaks now
/// come exclusively from the conform pipeline's own decode.)
library;

import 'dart:typed_data';

import '../../models/project_frame_rate.dart';

/// The buckets a second every sound of the app is measured in.
///
/// 🚨ONE RATE, AND WHOLE SAMPLES AT EVERY RATE A PROJECT HAS (card
/// the-waveform-starts-half-a-frame-before-the-sound, 2026-12-19): 147 of
/// them at 44.1 kHz, 160 at 48, 320 at 96. A bucket is the finest place a
/// waveform can say a sound starts — at 24 frames a second a twelfth of a
/// frame, three pixels at the timeline's closest zoom. ↩️Eighty, 0.3 of a
/// frame, and forty wherever the eighty was not handed on.
const int waveformBucketsPerSecond = 300;

/// How long a sound lasts: [samples] of it, each channel's, at [sampleRate]
/// a second.
typedef SoundLength = ({int samples, int sampleRate});

/// Downsampled |peak| envelope of one audio file: [bucketsPerSecond]
/// buckets, each the maximum absolute amplitude (0..1) of its slice — what
/// the waveform strips paint and where clip durations come from.
///
/// Bucket n is the sound from n / [bucketsPerSecond] of a second to the
/// next one's start, and stands for nothing outside it.
class AudioPeaks {
  /// One lane: a mono sound, or one already folded to one — as [long] as
  /// its buckets, unless it says otherwise.
  AudioPeaks({
    required this.bucketsPerSecond,
    required this.peaks,
    SoundLength? long,
  }) : lanes = List.unmodifiable([peaks]),
       _long = long;

  /// A lane per channel, in the file's order — [peaks] is their loudest.
  AudioPeaks.ofChannels({
    required this.bucketsPerSecond,
    required List<Float32List> lanes,
    SoundLength? long,
  }) : lanes = List.unmodifiable(lanes),
       peaks = _loudestOf(lanes),
       _long = long;

  final int bucketsPerSecond;

  /// The loudest channel at each bucket.
  final Float32List peaks;

  final SoundLength? _long;

  /// How long the sound lasts.
  ///
  /// 🚨ITS SAMPLES SAY IT, NOT ITS BUCKETS: the last bucket of a sound is
  /// there for what is in it, however little. ↩️A sound was as long as its
  /// buckets, so one whose last bucket reached over a frame's edge counted a
  /// frame it has nothing in — a hundred frames of a 23.976 take, pulled to
  /// 24, were a hundred and one — where the playback, which counts samples
  /// (`AudioConformStore.durationSecondsFor`), counted a hundred
  /// (2026-12-19).
  SoundLength get long =>
      _long ?? (samples: peaks.length, sampleRate: bucketsPerSecond);

  /// Each channel's own envelope, which the waveform draws a lane of
  /// (`WaveformPainter`): 🗣️F-71-Q4 (유저 2026-11-05) 「L · R 두 줄」.
  final List<Float32List> lanes;

  static Float32List _loudestOf(List<Float32List> lanes) {
    if (lanes.length == 1) {
      return lanes.single;
    }
    var length = 0;
    for (final lane in lanes) {
      length = lane.length > length ? lane.length : length;
    }
    final loudest = Float32List(length);
    for (final lane in lanes) {
      for (var bucket = 0; bucket < lane.length; bucket += 1) {
        if (lane[bucket] > loudest[bucket]) {
          loudest[bucket] = lane[bucket];
        }
      }
    }
    return loudest;
  }

  double get durationSeconds =>
      long.sampleRate <= 0 ? 0 : long.samples / long.sampleRate;

  /// Whole frames the clip covers at [rate] (at least 1 for non-empty
  /// audio).
  ///
  /// The length ([long]) is a ratio of two integers, so the frame count is
  /// computed from that ratio directly. Going through [durationSeconds] as a
  /// double was how an exactly-2-second file at 24fps used to measure 49
  /// frames.
  ///
  /// [pull]: played that much faster again, the clip lasts that much less
  /// — a movie's sound laid frame for frame with its pictures (🗣️F-588).
  int durationFrames(
    ProjectFrameRate rate, {
    ({int numerator, int denominator}) pull = noPull,
  }) {
    final (:samples, :sampleRate) = long;
    if (sampleRate <= 0) {
      return 1;
    }
    final frames = rate.framesCoveringExactSeconds(
      samples * pull.denominator,
      sampleRate * pull.numerator,
    );
    return frames < 1 ? 1 : frames;
  }
}

/// The bucket state machine behind every `|peak|` envelope: a running
/// maximum per bucket, pushed clamped where the bucket ends.
///
/// 🚨A BUCKET ENDS WHERE ITS STRETCH OF TIME DOES, whatever the sample
/// rate: where a bucket is no whole number of samples, one holds a sample
/// more than another. ↩️Every bucket held `sampleRate ~/ bucketsPerSecond`,
/// and was drawn as if it held that fraction whole: at 44.1 kHz, 551 samples
/// in the place of 551.25, a waveform slid behind its sound — 0.65 of a
/// frame every minute (2026-12-19).
///
/// One object because it was two — the file fold below and the live
/// recording meter each kept four pieces of mutable state and each drove
/// them by hand, and they had already drifted in two ways that happen to
/// give equal numbers (clamp before the max vs clamp at the push;
/// flush-the-partial vs never flush). Whether a partial bucket lands is now
/// the CALLER's decision, said out loud by calling [flush] or not: a file
/// has an end, a take in progress does not.
final class AudioPeakBucketFold {
  AudioPeakBucketFold({
    required this.sampleRate,
    required this.bucketsPerSecond,
  }) : assert(0 < bucketsPerSecond && bucketsPerSecond <= sampleRate) {
    _end = _startOf(1);
  }

  final int sampleRate;
  final int bucketsPerSecond;

  /// The buckets landed so far, in order.
  final List<double> peaks = [];

  double _bucketMax = 0;

  /// The samples fed so far.
  int _fed = 0;

  /// The first sample past the bucket being filled, and that bucket's own
  /// first.
  int _end = 0;
  int _start = 0;

  /// The first sample at or past where bucket [bucket] starts.
  int _startOf(int bucket) =>
      (bucket * sampleRate + bucketsPerSecond - 1) ~/ bucketsPerSecond;

  /// Feeds one frame's magnitude. Clamping happens at the PUSH, which is
  /// the same answer as clamping first (max and clamp commute) and one
  /// comparison per bucket instead of one per frame.
  @pragma('vm:prefer-inline')
  void add(double magnitude) {
    if (magnitude > _bucketMax) {
      _bucketMax = magnitude;
    }
    _fed += 1;
    if (_fed == _end) {
      _land();
    }
  }

  void _land() {
    peaks.add(_bucketMax > 1.0 ? 1.0 : _bucketMax);
    _bucketMax = 0;
    _start = _end;
    _end = _startOf(peaks.length + 1);
  }

  /// Lands a partial bucket — the end-of-file rule. A live take never
  /// calls this: its partial bucket waits for the next chunk.
  void flush() {
    if (_fed > _start) {
      _land();
    }
  }

  Float32List toFloat32List() => Float32List.fromList(peaks);
}

/// Folds decoded PCM into the `|peak|` envelopes the waveform paints: a
/// lane per channel, never mixed down.
///
/// The ffmpeg path this replaces asked for `-ac 1`, a mono downmix, and
/// measured that. Downmixing SUMS the channels — so a stereo pair in
/// opposite phase cancels to silence, and the waveform shows nothing while
/// the sound plays perfectly well. A hard-panned effect shows at half its
/// real size for the same reason. No professional tool does this: Pro
/// Tools, Logic and Premiere all draw per-channel lanes, precisely so a
/// waveform can never hide audible sound.
///
/// 🗣️F-71-Q4 (유저 2026-11-05) 「L · R 두 줄」, 「제일 큰 기준은
/// 프리미어프로나 다빈치」 — so the lanes are drawn, each in its own share
/// of the block. ↩️Per-channel lanes were judged to need track height this
/// app does not have (SE rows are a fixed 28px), and one lane drew the
/// channel MAXIMUM, which is still [AudioPeaks.peaks].
AudioPeaks peaksFromSamples({
  required Float32List samples,
  required int channels,
  required int sampleRate,
  int bucketsPerSecond = waveformBucketsPerSecond,
}) => (AudioPeaksOfWindows(
  channels: channels,
  sampleRate: sampleRate,
  bucketsPerSecond: bucketsPerSecond,
)..add(samples)).finish();

/// The same envelope of PCM that arrives a window at a time — each a run of
/// whole interleaved frames, in order — folded as one buffer would be: a
/// bucket runs on across a window's edge. What a conform's making measures
/// its sound by as it is made, and keeps behind its PCM.
/// ↩️A long conform was also measured so at every open, its PCM read back a
/// window at a time to fold again (`peaksFromWindows`, gone with that —
/// card `a-sound-folds-its-peaks-again-at-every-open`).
final class AudioPeaksOfWindows {
  AudioPeaksOfWindows({
    required this.channels,
    required this.sampleRate,
    required this.bucketsPerSecond,
  }) : _folds =
           channels <= 0 ||
               sampleRate <= 0 ||
               bucketsPerSecond <= 0 ||
               sampleRate < bucketsPerSecond
           ? null
           : [
               for (var channel = 0; channel < channels; channel += 1)
                 AudioPeakBucketFold(
                   sampleRate: sampleRate,
                   bucketsPerSecond: bucketsPerSecond,
                 ),
             ];

  final int channels;
  final int sampleRate;
  final int bucketsPerSecond;

  /// A fold per channel; null where the geometry measures nothing.
  final List<AudioPeakBucketFold>? _folds;

  /// The samples each channel has been given.
  int _samples = 0;

  /// Folds [samples] — whole interleaved frames, after the ones before.
  void add(Float32List samples) {
    final folds = _folds;
    if (folds == null) {
      return;
    }
    final frameCount = samples.length ~/ channels;
    for (var frame = 0; frame < frameCount; frame += 1) {
      final base = frame * channels;
      for (var channel = 0; channel < channels; channel += 1) {
        folds[channel].add(samples[base + channel].abs());
      }
    }
    _samples += frameCount;
  }

  /// The envelopes, once the last window is in.
  AudioPeaks finish() {
    final folds = _folds;
    if (folds == null) {
      return AudioPeaks(
        bucketsPerSecond: bucketsPerSecond < 1 ? 1 : bucketsPerSecond,
        peaks: Float32List(0),
      );
    }
    return AudioPeaks.ofChannels(
      bucketsPerSecond: bucketsPerSecond,
      lanes: [
        // A file has an end: the last partial bucket lands.
        for (final fold in folds) (fold..flush()).toFloat32List(),
      ],
      long: (samples: _samples, sampleRate: sampleRate),
    );
  }
}
