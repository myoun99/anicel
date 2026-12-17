// What a blur reads past its paper — Resolve's Border Type, the app's
// menu of four (🗣️I-226-Q4 A, 유저 2026-12-16): nothing (Black); the
// nearest pixel inside (Replicate — AE's Repeat Edge Pixels); the pixels
// inside mirrored about the edge, the edge pixel the first again (Reflect,
// fedcba|abcdef); the paper's other side (Wrap Around). Past a mirror or a
// wrap the paper goes on doing so, however far a blur reaches. Every blur
// asks here (mod.rs's `Edge`), so the four are written once.
const EDGE_NOTHING: u32 = 1u;
const EDGE_REPEAT: u32 = 2u;
const EDGE_REFLECT: u32 = 3u;
const EDGE_WRAP: u32 = 4u;

// `a` modulo `n` (n > 0), never negative.
fn edge_modulo(a: i32, n: i32) -> i32 {
  return ((a % n) + n) % n;
}

// Where a read at `p` of the paper's [first, end) is taken: `p` inside;
// past it, as `edge` has it. Nothing is read past it where `edge` is
// EDGE_NOTHING — the caller's to skip; this gives `p` back.
fn edge_at(p: i32, first: i32, end: i32, edge: u32) -> i32 {
  if (p >= first && p < end) {
    return p;
  }
  let n = end - first;
  switch edge {
    case EDGE_REPEAT: {
      return clamp(p, first, end - 1);
    }
    case EDGE_REFLECT: {
      let q = edge_modulo(p - first, 2 * n);
      return first + select(q, 2 * n - 1 - q, q >= n);
    }
    case EDGE_WRAP: {
      return first + edge_modulo(p - first, n);
    }
    default: {
      return p;
    }
  }
}
