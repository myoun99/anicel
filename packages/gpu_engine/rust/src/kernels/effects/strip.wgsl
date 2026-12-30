// How much of a pixel, `whole` wide, a strip covers: half as wide as `half`,
// its middle `far` from the pixel's (the app's `stripTaken`).
fn strip_taken(half: i32, far: i32, whole: i32) -> i32 {
  return max(min(half, far + whole / 2) - max(-half, far - whole / 2), 0);
}
