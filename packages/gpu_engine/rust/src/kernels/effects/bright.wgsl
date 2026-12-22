// How bright a pixel is past a threshold, over one straight pixel: what fx
// Glow blurs, After Effects' own (🔬AE 2027, sixty glows read to a value a
// byte cannot tell, 2026-12-23, card a-glow-joins-the-fx-list).
//
// ⛔NO THRESHOLD IS DEFINED HERE — the app makes its words from the effect
// (`composite_effect_paint.dart`); this runs them. They are three, which
// its host reads through
//   fn bright_word(at: u32) -> u32
// :
//   0  what is asked: each channel for itself (0), how bright the colour is
//      (1), or how opaque the pixel is, its colour kept (2) or not (3)
//   1  what is not bright at all, on the 16-bit scale, and 2 how far past
//      it all of it is
//
// Where one brightness is asked of the pixel, not a channel's own, it is
// the alpha of what comes out.
//
// Needs shared/luma.wgsl and blend/blend.wgsl.

const BRIGHT_BY_LIGHT: u32 = 1u;
const BRIGHT_BY_ALPHA_IN_COLOUR: u32 = 2u;
const BRIGHT_BY_ALPHA: u32 = 3u;

// `value`'s brightness: nothing at the first word, whole past the second —
// 8224 past it for a threshold of After Effects', so the product and half
// the divisor stay in u32 for any word up to 65535.
fn bright_of(value: u32) -> u32 {
  let none = bright_word(1u);
  let way = bright_word(2u);
  if (value <= none) {
    return 0u;
  }
  return blend_div(min(value - none, way), way);
}

fn bright_16(pixel: vec4<u32>) -> vec4<u32> {
  let asked = bright_word(0u);
  if (asked == BRIGHT_BY_LIGHT) {
    return vec4<u32>(vec3<u32>(W_ONE), bright_of(luma_601(pixel.xyz)));
  }
  if (asked == BRIGHT_BY_ALPHA) {
    return vec4<u32>(vec3<u32>(W_ONE), bright_of(pixel.w));
  }
  if (asked == BRIGHT_BY_ALPHA_IN_COLOUR) {
    return vec4<u32>(pixel.xyz, bright_of(pixel.w));
  }
  return vec4<u32>(bright_of(pixel.x), bright_of(pixel.y), bright_of(pixel.z), pixel.w);
}
