// A colour that goes from one to another across the picture, over one
// straight pixel by where it lies: fx Gradient Ramp — a straight one or one
// round its start, as SVG's two gradients go (SVG 2 §14.2) —, its colours
// mixed as they are stored.
//
// ⛔NO GRADIENT IS DEFINED HERE — the app makes its words from the effect
// (`ColorGradient`), and `effects::gradient_words` the last three from them;
// this runs them. They are thirteen, which its host reads through
//   fn law_word(at: u32) -> u32
// :
//   0, 1  where it starts, and 2, 3 how far from there it ends: across and
//         down, 256 to the pixel, as i32s
//   4, 5  the colour it starts at and the one it ends at, R|G<<8|B<<16
//   6     whether it goes round its start (1) or straight along the way (0)
//   7     how much of it lies over the pixel's own colour, of 65535
//   8     how far along the way, either way, a pixel may be thrown to read
//         its colour, 256 to the pixel
//   9     how far the highest throw of a colour lies from the lowest, of
//         65535: what keeps one that changes by less than a byte tells from
//         lying in bands (dithering — Roberts, 1962)
//   10    how long the way is, 256 to the pixel, where it goes straight, 1
//         where round: what a throw is times as many of where it is added
//   11, 12 how long it is, low word first: squared where it goes straight,
//         itself where round
//
// A pixel lies at its middle, and keeps its alpha: what is clear stays
// clear. Past either end it is that end's colour; where the two are one
// place it is its start's, as a fill's gradient is (I-160-Q5).
//
// ↩️Till 2026-12-26 it was 「After Effects' own (🔬AE 2027, straight and round,
// 2026-12-23, card levels-shadow-and-choker-join-the-fx-list)」, a pixel by its
// top left corner; 「After Effects' own is its end's there, all of it where
// round and right of the place where straight (2026-12-23)」 was never
// followed (card effects-made-our-own-way).
//
// ⚠️A fill's gradient (dab/stamp.wgsl's stamp_stop) goes the same two ways
// — to one of 1024 stops, by the exact root — two, so not yet one function
// (rule of 3, CLAUDE.md 절대명령 1: the third merges them).
//
// 🚨INTEGERS ALONE, AND STEP FOR STEP WITH THE APP'S
// `ColorGradient.through`, which reads the eyedropper's one pixel by the
// same words.
//
// Needs shared/wide.wgsl, effects/drawn.wgsl and blend/blend.wgsl.

const GRADIENT_ROUND: u32 = 1u;
// What the ramp's throws are drawn for beside a pixel's place, where a
// grain's are for its frame: no frame's grain goes with them.
const GRADIENT_DRAW: u32 = 0x52414d50u;
const GRADIENT_PER_PIXEL: i32 = 256;

fn gradient_place(at: u32) -> vec2<i32> {
  return vec2<i32>(i32(law_word(at)), i32(law_word(at + 1u)));
}

fn gradient_dot(a: vec2<i32>, b: vec2<i32>) -> Wide {
  return wide_add(wide_mul_i32(a.x, b.x), wide_mul_i32(a.y, b.y));
}

// How far along the way what is `drawn` throws a pixel: as likely any as
// another as far as its word says.
fn gradient_thrown(drawn: u32) -> i32 {
  let far = law_word(8u);
  return i32(wide_mul_u32(drawn, 2u * far + 1u).y) - i32(far);
}

// How far along the way the pixel at `at` lies, thrown on by `thrown`, of
// 65535: `past` over the length, which are 2^59 at the most, each side under
// 2^29.
fn gradient_along(at: vec2<i32>, thrown: i32) -> u32 {
  let from_start = at * GRADIENT_PER_PIXEL + GRADIENT_PER_PIXEL / 2 - gradient_place(0u);
  let length = Wide(law_word(11u), law_word(12u));
  if (all(length == Wide(0u))) {
    return 0u;
  }
  var past: Wide;
  if (law_word(6u) == GRADIENT_ROUND) {
    past = Wide(wide_isqrt(gradient_dot(from_start, from_start)), 0u);
  } else {
    past = gradient_dot(from_start, gradient_place(2u));
  }
  past = wide_add(past, wide_mul_i32(thrown, i32(law_word(10u))));
  if (!wide_less(past, length)) {
    return W_ONE;
  }
  if (wide_negative(past)) {
    return 0u;
  }
  return wide128_divr(wide_mul128(past, wide(i32(W_ONE))), length, 16u).x;
}

// One colour at none of `share`, the other at all of it; the products and
// half the divisor stay in u32.
fn gradient_between(none: vec3<u32>, all: vec3<u32>, share: u32) -> vec3<u32> {
  return (none * (W_ONE - share) + all * share + W_ONE / 2u) / W_ONE;
}

fn gradient_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let starts = blend_unpack8(law_word(4u)).xyz;
  let ends = blend_unpack8(law_word(5u)).xyz;
  let drawn = drawn_numbers(vec3<u32>(vec2<u32>(at), GRADIENT_DRAW));
  let shown = gradient_between(starts, ends, gradient_along(at, gradient_thrown(drawn.z)));
  // All three by one number, so that a grey stays one.
  let wide = law_word(9u);
  let laid = vec3<u32>(
    drawn_thrown(shown.x, drawn.x, wide),
    drawn_thrown(shown.y, drawn.x, wide),
    drawn_thrown(shown.z, drawn.x, wide),
  );
  return vec4<u32>(gradient_between(pixel.xyz, laid, law_word(7u)), pixel.w);
}
