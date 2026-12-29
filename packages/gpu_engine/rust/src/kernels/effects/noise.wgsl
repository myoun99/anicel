// Grain over one straight pixel by where it lies: each channel thrown a
// little up or down by a number of the pixel's own, a little far oftener than
// far: fx Noise. The number is the sum of four each as likely anywhere as
// anywhere (Irwin, and Hall, both in Biometrika 19, 1927), a bell that ends,
// put on what a channel stores.
//
// ↩️Till 2026-12-28 each was thrown by one number, as likely at its farthest
// as in the middle (Roberts, 1962): the sums that After Effects 2027 had been
// seen to make, whose source left the width unsaid (🗣️유저 12-28: every such
// effect set up anew — card effects-made-our-own-way-Q1).
//
// ⛔NO GRAIN IS DEFINED HERE — the app makes its words from the effect
// (`Grain`); this runs them. They are three, which its host reads through
//   fn law_word(at: u32) -> u32
// :
//   0  the frame it is thrown for: another frame, other numbers
//   1  how far the farthest throw goes, up or down, of 65535
//   2  each channel by a number of its own (1), or all three by red's (0)
//
// It throws no farther than black or white, and a pixel keeps its alpha:
// what is clear stays clear.
//
// 🚨INTEGERS ALONE, AND STEP FOR STEP WITH THE APP'S `Grain.through`, which
// reads the eyedropper's one pixel by the same words — so a pixel is thrown
// alike whoever draws it, whenever, on any device: what is redrawn under a
// stroke is what lay there, and a frame made ahead is the one the pen stands
// on.
//
// Needs effects/drawn.wgsl.

// The sum of four bytes in the middle of all it may be.
const NOISE_MIDDLE: i32 = 510;

// What is `held` thrown by what is `drawn`, the four bytes of it the four
// numbers: at most 510 · 65535 on the way.
fn noise_thrown(held: u32, drawn: u32) -> u32 {
  let four = (drawn & 0xffu) + ((drawn >> 8u) & 0xffu) + ((drawn >> 16u) & 0xffu) + (drawn >> 24u);
  let by = (i32(four) - NOISE_MIDDLE) * i32(law_word(1u)) / NOISE_MIDDLE;
  return u32(clamp(i32(held) + by, 0, 65535));
}

fn noise_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let drawn = drawn_numbers(vec3<u32>(vec2<u32>(at), law_word(0u)));
  let each = law_word(2u) != 0u;
  return vec4<u32>(
    noise_thrown(pixel.x, drawn.x),
    noise_thrown(pixel.y, select(drawn.x, drawn.y, each)),
    noise_thrown(pixel.z, select(drawn.x, drawn.z, each)),
    pixel.w,
  );
}
