// A pattern of one colour laid over a pixel by where on the paper it lies:
// fx Checkerboard, Grid, Circle and Vignette. A pixel is as much of the colour as of
// it the shape covers, its edge softened by the app's one softness
// (soft.wgsl).
//
// ⛔NO PATTERN IS DEFINED HERE — the app makes the words and the tables from
// the effect (`core/laid_pattern.dart`, which runs the same steps over the
// one pixel the eyedropper reads), and `effects::pattern_words` holds them
// to what the sums here do. They are seventeen, its host reading them
// through
//   fn law_word(at: u32) -> u32
// :
//   0       what is laid: squares by turns (0), lines (1), a disc or a ring
//           (2)
//   1…7     inked.wgsl's
//   8, 9    the middle of a square, or of where two lines cross, or of the
//           disc, across and down, 1024 to the pixel, as i32s
//   10, 11  how far from it the next lies, across and down, 1024 to the
//           pixel: past the next square, one there is none of. Of a disc, how
//           much of a pixel one counts across and down, 65536 all of it: less
//           one way than the other, it is an ellipse
//   12, 13  how far from the middle the first of its tables begins and the
//           other, as i32s, 1024 to the pixel, and 14, 15 how many steps of
//           each a pixel is, 2^24 to one (soft_taken)
//   16      whether all but the pattern is laid, not it (1)
// The tables, one after the other, are how much of a pixel the bars across
// take, by how far from the nearest one's middle, and those down — or the
// disc, and the hole in it.
//
// A pixel lies at its middle.
//
// ↩️Till 2026-12-26 the three were 「After Effects' own (🔬AE 2027, 2026-12-23,
// card what-moves-the-pixels-joins-the-fx-list)」, 「a square's and a line's
// pixel lies at its top left corner, a disc's in its middle」.
//
// Needs shared/wide.wgsl, soft.wgsl and inked.wgsl.

const PATTERN_SQUARES: u32 = 0u;
const PATTERN_LINES: u32 = 1u;
const PATTERN_PARTS: i32 = 1024;

fn pattern_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// How much of a pixel `far` from the middle the first (0) or the other (1)
// of the tables takes.
fn pattern_edge(which: u32, far: i32) -> u32 {
  return soft_taken(which * SOFT_WORDS, far - pattern_word(12u + which), law_word(14u + which));
}

// How much of a pixel `way` from the middle, along the `axis` across (0) or
// down (1), the bars there take: by the nearest one, whichever way it lies.
fn pattern_along(way: i32, axis: u32) -> u32 {
  let apart = pattern_word(10u + axis);
  let past = abs(way) % apart;
  return pattern_edge(axis, min(past, apart - past));
}

// How far a pixel `way` from the disc's middle counts, along the `axis`
// across (0) or down (1).
fn pattern_counted(way: i32, axis: u32) -> i32 {
  return i32(wide_shr(wide_mul_i32(way, pattern_word(10u + axis)), 16u).x);
}

// How much of the pixel at `at` the pattern takes, of 65535.
fn pattern_taken(at: vec2<i32>) -> u32 {
  let way = at * PATTERN_PARTS + PATTERN_PARTS / 2 - vec2<i32>(pattern_word(8u), pattern_word(9u));
  if (law_word(0u) > PATTERN_LINES) {
    let far = vec2<i32>(pattern_counted(way.x, 0u), pattern_counted(way.y, 1u));
    let out = i32(wide_isqrt(wide_add(wide_mul_i32(far.x, far.x), wide_mul_i32(far.y, far.y))));
    let disc = pattern_edge(0u, out);
    return disc - min(disc, pattern_edge(1u, out));
  }
  let across = pattern_along(way.x, 0u);
  let down = pattern_along(way.y, 1u);
  let neither = blend_mul(W_ONE - across, W_ONE - down);
  if (law_word(0u) == PATTERN_LINES) {
    return W_ONE - neither;
  }
  return min(blend_mul(across, down) + neither, W_ONE);
}

// The pixel at `at`, straight, with the pattern over it, as it is put.
fn pattern_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let shape = pattern_taken(at);
  return inked_16(pixel, at, select(shape, W_ONE - shape, law_word(16u) != 0u));
}
