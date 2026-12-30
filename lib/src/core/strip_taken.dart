import 'dart:math' as math;

/// How much of a pixel, [whole] wide, a strip covers: half as wide as [half],
/// its middle [far] from the pixel's — a line of fx Focus Lines and Speed
/// Lines, and of a halftone.
///
/// 🚨STEP FOR STEP WITH THE ENGINE'S `strip.wgsl`.
int stripTaken(int half, int far, int whole) => math.max(
  math.min(half, far + whole ~/ 2) - math.max(-half, far - whole ~/ 2),
  0,
);
