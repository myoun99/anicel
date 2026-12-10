import 'dart:math' as math;

/// What one open movie costs: 🔬95MB, a 1080p H.264 movie opened on the
/// Surface (저장 2026-12-10, card a-session-opens-at-most-eight-movies) —
/// the decoder's own buffers, which no census row counts.
const int movieOpenBytes = 95 << 20;

/// The pictures a movie of [movieOpenBytes] shows: 1080p.
const int _measuredPixels = 1920 * 1080;

/// What a movie [width] × [height] costs open — [movieOpenBytes] for one
/// whose size is not known yet, or no larger than the one measured.
///
/// ⚠️ESTIMATED past 1080p: a decoder's buffers are pictures, so a larger
/// movie is taken to cost its pixels' share more. Below it the measured
/// cost stands — a decoder keeps buffers of its own whatever the size.
int movieOpenBytesOf({int? width, int? height}) {
  if (width == null || height == null) {
    return movieOpenBytes;
  }
  final pixels = width * height;
  return pixels <= _measuredPixels
      ? movieOpenBytes
      : (movieOpenBytes * pixels / _measuredPixels).ceil();
}

/// What the open movies may cost together on a device with
/// [physicalMemoryBytes] of RAM, before the allowance scales it as it
/// scales every line (`CacheBudgetLine.movies`).
///
/// ⚖️저장 2026-12-10 (a-session-opens-at-most-eight-movies-Q2 = 1, 유저:
/// 「넘는 것은 비표시 + 경고, 래스터라이즈는 유저가」 — what the limit is
/// counted by was left to 저장, to suit the old-device policy): a sixteenth
/// of the RAM, as every line here is a share of it, no fewer than two movies
/// and no more than eight — the decoder's eight places, the ceiling no one
/// had asked past but the ninth movie of one cut. Unknown RAM (no engine:
/// tests, host runs) takes the eight, as every line takes its desktop
/// ceiling there. The memory tab's allowance scales it with the rest, so
/// the limit IS the app's: a device that gives the app less opens fewer.
int movieOpenBytesFor({required int? physicalMemoryBytes}) {
  if (physicalMemoryBytes == null) {
    return 8 * movieOpenBytes;
  }
  return math.max(
    2 * movieOpenBytes,
    math.min(physicalMemoryBytes ~/ 16, 8 * movieOpenBytes),
  );
}
