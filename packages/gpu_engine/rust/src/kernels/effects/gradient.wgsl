// A colour that goes from one to another across the picture, over one
// straight pixel by where it lies: fx Gradient Ramp, After Effects' own
// (🔬AE 2027, straight and round, 2026-12-23, card levels-shadow-and-choker-
// join-the-fx-list).
//
// ⛔NO GRADIENT IS DEFINED HERE — the app makes its words from the effect
// (`ColorGradient`), and `effects::gradient_words` the last two from them;
// this runs them. They are eleven, which its host reads through
//   fn law_word(at: u32) -> u32
// :
//   0, 1  where it starts, and 2, 3 how far from there it ends: across and
//         down, 256 to the pixel, as i32s
//   4, 5  the colour it starts at and the one it ends at, R|G<<8|B<<16
//   6     whether it goes round its start (1) or straight along the way (0)
//   7     how much of it lies over the pixel's own colour, of 65535
//   8     how far a pixel is thrown to read its colour: one deviation of
//         `gradient_thrown`'s bell, which is 181, times this, 65536 to the
//         pixel
//   9, 10 how long the way is, low word first: squared where it goes
//         straight, itself where round
//
// A pixel lies at its top left corner, and keeps its alpha: what is clear
// stays clear. Past either end it is that end's colour; where the two are
// one place it is its start's, as a fill's gradient is (I-160-Q5) — After
// Effects' own is its end's there, all of it where round and right of the
// place where straight (2026-12-23).
//
// ⏳After Effects was read throwing a pixel along a straight ramp alone, and
// on one frame: that it throws across and down each by a number of its own,
// and every frame alike, is this one's.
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

// How many whole pixels to the right and down of `at` its colour is read:
// six bytes of the numbers it draws added up each way, a bell round 765.
fn gradient_thrown(at: vec2<i32>) -> vec2<i32> {
  let drawn = drawn_numbers(vec3<u32>(vec2<u32>(at), GRADIENT_DRAW));
  let each = vec3<u32>(0xff00ffu);
  let twos = (drawn & each) + ((drawn >> vec3<u32>(8u)) & each);
  let last = vec2<u32>(twos.z & 0xffffu, twos.z >> 16u);
  let bell = vec2<i32>((twos.xy & vec2<u32>(0xffffu)) + (twos.xy >> vec2<u32>(16u)) + last) - 765;
  return (bell * i32(law_word(8u)) + 32768) >> vec2<u32>(16u);
}

// How far along the way the pixel at `at` lies, of 65535: `past` over
// `length`, which are 2^59 at the most, each side under 2^29.
fn gradient_along(at: vec2<i32>) -> u32 {
  let from_start = at * GRADIENT_PER_PIXEL - gradient_place(0u);
  let length = Wide(law_word(9u), law_word(10u));
  if (all(length == Wide(0u))) {
    return 0u;
  }
  var past: Wide;
  if (law_word(6u) == GRADIENT_ROUND) {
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
  let starts = blend_unpack8(law_word(4u)).xyz;
  let ends = blend_unpack8(law_word(5u)).xyz;
  let shown = gradient_between(starts, ends, gradient_along(at + gradient_thrown(at)));
  return vec4<u32>(gradient_between(pixel.xyz, shown, law_word(7u)), pixel.w);
}
