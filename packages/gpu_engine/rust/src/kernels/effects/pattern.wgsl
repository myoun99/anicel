// A pattern of one colour laid over a pixel by where on the paper it lies:
// fx Checkerboard, Grid and Circle, After Effects' own (🔬AE 2027,
// 2026-12-23, card what-moves-the-pixels-joins-the-fx-list).
//
// ⛔NO PATTERN IS DEFINED HERE — the app makes the words from the effect
// (`core/laid_pattern.dart`, which runs the same steps over the one pixel
// the eyedropper reads), and `effects::pattern_words` holds them to what the
// sums here do. They are seventeen, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0       what is laid: squares by turns (0), lines (1), a disc or a ring
//           (2)
//   1       the blend it is laid by (blend.wgsl's), or by itself, the
//           picture gone (PATTERN_ALONE). By itself and by Normal it shows
//           where the picture is clear too; by any other it changes the
//           picture's colour alone (🔬2026-12-26, card
//           a-pattern-laid-by-a-blend-stays-within-the-drawing)
//   2, 3    its colour, R|G<<8|B<<16, and how much of it, of 65535
//   4…7     the paper's left, top, right and bottom, i32s: nothing is laid
//           past it
//   8, 9    where a square or a line begins, or the disc's middle, across
//           and down, 1024 to the pixel, as i32s
//   10, 11  how wide a square is or how far the lines lie apart, across and
//           down, 1024 to the pixel — or how far from the middle nothing is
//           left of the disc, and of the hole in it: no hole, less than none
//   12, 13  how far before an edge, across and down, a square begins to be
//           there, or half of a line, 1024 to the pixel
//   14, 15  how much of its whole each pixel from there is, 2^24 to the
//           whole: across and down, or the disc's edge and its hole's
//   16      the bits below
//
// A square's and a line's pixel lies at its top left corner, a disc's in its
// middle: After Effects' own.
//
// Needs shared/wide.wgsl and blend/blend.wgsl.

const PATTERN_SQUARES: u32 = 0u;
const PATTERN_LINES: u32 = 1u;
const PATTERN_ALONE: u32 = 32u;
const PATTERN_PAPER: u32 = 1u;
const PATTERN_PARTS: i32 = 1024;
const PATTERN_ALL: u32 = 65536u;

// All but the pattern, not the pattern.
const PATTERN_TURNED: u32 = 1u;
// Its edges across, and down, softened: eased, where a hard one is a pixel
// wide and straight.
const PATTERN_SOFT_ACROSS: u32 = 2u;
const PATTERN_SOFT_DOWN: u32 = 4u;

fn pattern_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// How much of 65536 is there `far` past where an edge begins, `each` pixel
// so much of it.
fn pattern_edge(far: i32, each: i32, eased: bool) -> u32 {
  let part = wide_part(far, each);
  return select(part, wide_eased(part), eased);
}

// As much of `a` as `b` is, of 65536 both.
fn pattern_both(a: u32, b: u32) -> u32 {
  return ((a >> 1u) * (b >> 1u)) >> 14u;
}

// How much of a pixel `way` from where they begin, along the `axis` across
// (0) or down (1), the squares or the lines there take.
fn pattern_along(way: i32, axis: u32, eased: bool) -> u32 {
  let size = pattern_word(10u + axis);
  let twice = 2 * way + size;
  // The nearest edge, whichever way it lies.
  let nearest = twice / (2 * size) - select(0, 1, twice % (2 * size) < 0);
  let past = way - nearest * size;
  let begins = pattern_word(12u + axis);
  let each = pattern_word(14u + axis);
  if (law_word(0u) == PATTERN_LINES) {
    return pattern_edge(begins - abs(past), each, eased);
  }
  let there = pattern_edge(begins + past, each, eased);
  return select(PATTERN_ALL - there, there, (nearest & 1) == 0);
}

// How much of the pixel at `at` the pattern takes, of 65536.
fn pattern_taken(at: vec2<i32>) -> u32 {
  let way = at * PATTERN_PARTS - vec2<i32>(pattern_word(8u), pattern_word(9u));
  let soft = law_word(16u) & (PATTERN_SOFT_ACROSS | PATTERN_SOFT_DOWN);
  if (law_word(0u) <= PATTERN_LINES) {
    let across = pattern_along(way.x, 0u, (soft & PATTERN_SOFT_ACROSS) != 0u);
    let down = pattern_along(way.y, 1u, (soft & PATTERN_SOFT_DOWN) != 0u);
    if (law_word(0u) == PATTERN_SQUARES) {
      return max(min(across, down), PATTERN_ALL - max(across, down));
    }
    if (soft == 0u) {
      return min(across + down, PATTERN_ALL);
    }
    return PATTERN_ALL - pattern_both(PATTERN_ALL - across, PATTERN_ALL - down);
  }
  let middle = way + PATTERN_PARTS / 2;
  let out = wide_isqrt(wide_add(wide_mul_i32(middle.x, middle.x), wide_mul_i32(middle.y, middle.y)));
  let disc = pattern_edge(pattern_word(10u) - i32(out), pattern_word(14u), true);
  let hole = pattern_edge(pattern_word(11u) - i32(out), pattern_word(15u), true);
  return pattern_both(disc, PATTERN_ALL - hole);
}

// The pixel at `at`, straight, with the pattern over it, as it is put.
fn pattern_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let blend = law_word(1u);
  if (!on_the_paper(PATTERN_PAPER, at)) {
    return law_laid(select(pixel, vec4<u32>(0u), blend == PATTERN_ALONE));
  }
  var taken = pattern_taken(at);
  if ((law_word(16u) & PATTERN_TURNED) != 0u) {
    taken = PATTERN_ALL - taken;
  }
  let laid = blend_mul(min(taken, W_ONE), law_word(3u));
  let colour = vec4<u32>(blend_unpack8(law_word(2u)).xyz, laid);
  if (blend == PATTERN_ALONE) {
    return law_laid(colour);
  }
  let over = blend_by_an_effect(blend, colour, pixel);
  return law_laid(vec4<u32>(over.xyz, select(pixel.w, over.w, blend == BLEND_NORMAL)));
}
