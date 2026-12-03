import 'dart:math' as math;

import '../../models/held_blocks.dart' show FrameSpan;
import 'playback_frame_mapping.dart' show PlaybackWindow;

/// The frames a run's clock goes round, on the run's own axis (its
/// playlist's frames): from [start] up to [endExclusive]. A run goes round
/// all of its frames ([PlaybackLap.whole]), or the frames selected
/// ([PlaybackLap.over]).
///
/// 🗣️playback-plays-the-selected-range (유저 2026-12-01): 「선택구간만 재생
/// 만들자. tvp처럼」 — and from the first of them, wherever the playhead
/// stands among them (「선택이 블록이면 블록의 중앙에 헤드가 오는일이
/// 발생해」, relayed 관제 17:13).
///
/// ⛔The run's AXIS does not move with its lap: the playlist's frame 0 is
/// still the window's first ([PlaybackWindow.trackStart]), and every
/// surface that reads where a run stands — the playhead, the cut under it,
/// the warmer's pictures — reads it on that axis. What goes round the lap
/// is the clock: where it wraps, where a run that plays once ends, how far
/// on a frame lies ([ahead]), and what a seek may stand on ([clamp]).
final class PlaybackLap {
  const PlaybackLap({required this.start, required this.endExclusive})
    : assert(endExclusive > start, 'A lap covers frames.');

  /// Every frame of a run of [frames].
  const PlaybackLap.whole(int frames) : this(start: 0, endExclusive: frames);

  /// The frames of [window] that [onTrack] — frames of the window's track —
  /// covers; null without one, or where it covers none of them.
  static PlaybackLap? over(PlaybackWindow window, FrameSpan? onTrack) {
    if (onTrack == null) {
      return null;
    }
    final start = math.max(0, onTrack.start - window.trackStart);
    final end = math.min(
      window.frames,
      onTrack.endExclusive - window.trackStart,
    );
    return end > start ? PlaybackLap(start: start, endExclusive: end) : null;
  }

  final int start;
  final int endExclusive;

  int get frames => endExclusive - start;

  /// The lap's last frame.
  int get last => endExclusive - 1;

  bool contains(int frame) => frame >= start && frame < endExclusive;

  /// [frame], or the lap's end nearest it.
  int clamp(int frame) => frame.clamp(start, last);

  /// [frame] — counted on past the lap's end — as a frame of the lap: round
  /// its end and back to its [start].
  int fold(int frame) => start + (frame - start) % frames;

  /// How many frames on from [from] the lap's frame [to] lies, round the
  /// lap's end.
  int ahead(int from, int to) => (to - from) % frames;

  @override
  bool operator ==(Object other) =>
      other is PlaybackLap &&
      other.start == start &&
      other.endExclusive == endExclusive;

  @override
  int get hashCode => Object.hash(start, endExclusive);

  @override
  String toString() => 'PlaybackLap($start, $endExclusive)';
}
