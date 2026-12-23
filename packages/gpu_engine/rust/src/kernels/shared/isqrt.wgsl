// The integer square root every kernel takes — the blend family's soft
// light, the timeline's coverage, whatever comes next (gpu-canonical-store,
// 관제 14:51: one function in one place, however different a second
// spelling's text). Needs nothing before it.

// round(√n) for any u32 n. A root in f32, right to a few parts in 2^24, is
// under a hundredth out of 65536: what it rounds to is one out at the most,
// and the square, worked exactly, says which way — n - r² > r is up, and
// r² - n >= r down, no integer n sitting on a half. ⛔No backend's square
// root is in what this gives. The last n round up to 65536, whose square no
// word holds: they are met from 65535.
//
// ↩️Walked a digit at a time till 2026-12-23, up to sixteen steps for every
// pixel of every dab.
fn isqrt_round(n: u32) -> u32 {
  let root = min(u32(sqrt(f32(n)) + 0.5), 65535u);
  let square = root * root;
  if (square > n) {
    return select(root, root - 1u, square - n >= root);
  }
  return select(root, root + 1u, n - square > root);
}
