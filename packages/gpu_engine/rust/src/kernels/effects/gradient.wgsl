// A colour that goes from one to another across the picture, over one
// straight pixel by where it lies: fx Gradient Ramp, After Effects' own
// (🔬AE 2027, straight and round, 2026-12-23, card levels-shadow-and-choker-
// join-the-fx-list).
//
// ⛔NO GRADIENT IS DEFINED HERE — the app makes its words from the effect
// (`ColorGradient`), and `effects::gradient_words` the last two from them;
// this runs them. They are ten, which its host reads through
//   fn gradient_word(at: u32) -> u32
// :
//   0, 1  where it starts, and 2, 3 how far from there it ends: across and
//         down, 256 to the pixel, as i32s
//   4, 5  the colour it starts at and the one it ends at, R|G<<8|B<<16
//   6     whether it goes round its start (1) or straight along the way (0)
//   7     how much of it lies over the pixel's own colour, of 65535
//   8, 9  how long the way is, low word first: squared where it goes
//         straight, itself where round
//
// A pixel lies at its top left corner, and keeps its alpha: what is clear
// stays clear. Past either end it is that end's colour; where the two are
// one place it is its start's, as a fill's gradient is (I-160-Q5) — After
// Effects' own is its end's there, all of it where round and right of the
// place where straight (2026-12-23).
//
// ⏳After Effects' Ramp Scatter is not here: it reads a pixel's colour some
// whole pixels off, as far as a bell throws — 1.95 of them (one deviation)
// at 10, 31 at 512, two that do not say how far at any other (2026-12-23).
//
// ⚠️A fill's gradient (dab/stamp.wgsl's stamp_stop) goes the same two ways
// — from a pixel's centre, to one of 1024 stops, by the exact root — two,
// so not yet one function (rule of 3, CLAUDE.md 절대명령 1: the third merges
// them).
//
// 🚨INTEGERS ALONE, AND STEP FOR STEP WITH THE APP'S
// `ColorGradient.through`, which reads the eyedropper's one pixel by the
// same words.
//
// Needs shared/wide.wgsl and blend/blend.wgsl.

const GRADIENT_ROUND: u32 = 1u;
const GRADIENT_PER_PIXEL: i32 = 256;

fn gradient_place(at: u32) -> vec2<i32> {
  return vec2<i32>(i32(gradient_word(at)), i32(gradient_word(at + 1u)));
}

fn gradient_dot(a: vec2<i32>, b: vec2<i32>) -> Wide {
  return wide_add(wide_mul_i32(a.x, b.x), wide_mul_i32(a.y, b.y));
}

// How far along the way the pixel at `at` lies, of 65535: `past` over
// `length`, which are 2^59 at the most, each side under 2^29.
fn gradient_along(at: vec2<i32>) -> u32 {
  let from_start = at * GRADIENT_PER_PIXEL - gradient_place(0u);
  let length = Wide(gradient_word(8u), gradient_word(9u));
  if (all(length == Wide(0u))) {
    return 0u;
  }
  var past: Wide;
  if (gradient_word(6u) == GRADIENT_ROUND) {
    past = Wide(wide_isqrt(gradient_dot(from_start, from_start)), 0u);
  } else {
    past = gradient_dot(from_start, gradient_place(2u));
  }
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
  let starts = blend_unpack8(gradient_word(4u)).xyz;
  let ends = blend_unpack8(gradient_word(5u)).xyz;
  let shown = gradient_between(starts, ends, gradient_along(at));
  return vec4<u32>(gradient_between(pixel.xyz, shown, gradient_word(7u)), pixel.w);
}
