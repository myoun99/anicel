// How much of its move a pixel keeps where the paper's edges, or its middle,
// hold the picture still: what the laws that move one by a wave or by a noise
// (moved.wgsl, stirred.wgsl) let go of it by.
//
// The app has the words (`core/let_go.dart`), and `effects::lets_go_holds`
// holds them to what the sums here do. They are six of the law's from where
// its host says:
//   0…3  what a pixel is held at: the paper's left, top, right and bottom —
//        or, by the middle, that, across and down —, 1024 to the pixel
//   4, 5 how much of its whole each pixel from there is, across and down,
//        2^24 to the whole
//
// Needs shared/wide.wgsl, shared/isqrt.wgsl and round.wgsl before it.

// Let go of towards the paper's left, top, right and bottom, by the nearest,
// or towards the middle.
const KEPT_LEFT: u32 = 16u;
const KEPT_TOP: u32 = 32u;
const KEPT_RIGHT: u32 = 64u;
const KEPT_BOTTOM: u32 = 128u;
const KEPT_MIDDLE: u32 = 256u;
const KEPT_LETS_GO: u32 = KEPT_LEFT | KEPT_TOP | KEPT_RIGHT | KEPT_BOTTOM | KEPT_MIDDLE;

fn kept_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// How much of its move the pixel at `at` keeps, of 65536, by what `sides` and
// the words from `words` on say: by how far it lies from the nearest of the
// sides, or from the middle, eased.
fn kept_part(at: vec2<i32>, sides: u32, words: u32) -> u32 {
  let place = at * ROUND_PARTS;
  let first = place - vec2<i32>(kept_word(words), kept_word(words + 1u));
  let last = vec2<i32>(kept_word(words + 2u), kept_word(words + 3u)) - place;
  let each = vec2<i32>(kept_word(words + 4u), kept_word(words + 5u));
  if ((sides & KEPT_MIDDLE) != 0u) {
    let across = wide_part(abs(first.x), each.x) >> 1u;
    let down = wide_part(abs(first.y), each.y) >> 1u;
    return wide_eased(min(2u * isqrt_round(across * across + down * down), 65536u));
  }
  var kept = 65536u;
  if ((sides & KEPT_LEFT) != 0u) {
    kept = wide_part(first.x, each.x);
  }
  if ((sides & KEPT_RIGHT) != 0u) {
    kept = min(kept, wide_part(last.x, each.x));
  }
  if ((sides & KEPT_TOP) != 0u) {
    kept = min(kept, wide_part(first.y, each.y));
  }
  if ((sides & KEPT_BOTTOM) != 0u) {
    kept = min(kept, wide_part(last.y, each.y));
  }
  return wide_eased(kept);
}

// `by`, how far a pixel at `at` moves, as much of it as it keeps.
fn kept_of(by: vec2<i32>, at: vec2<i32>, sides: u32, words: u32) -> vec2<i32> {
  if ((sides & KEPT_LETS_GO) == 0u) {
    return by;
  }
  let kept = i32(kept_part(at, sides, words));
  return vec2<i32>(
    bitcast<i32>(wide_round(wide_mul_i32(by.x, kept), 16u).x),
    bitcast<i32>(wide_round(wide_mul_i32(by.y, kept), 16u).x),
  );
}
