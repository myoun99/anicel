// Grain over one straight pixel by where it lies: each colour thrown up or
// down by a number of its own, any as likely as another, as wide as it is
// told (Roberts, "Picture coding using pseudo-random noise", 1962) — fx
// Noise.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (🔬AE 2027, 20 of it over
// greys and 32,768 colours, 2026-12-23, card levels-shadow-and-choker-join-
// the-fx-list)」, and the sums are the same still: `ColorNoise` has what
// changed, and what its source leaves unsaid.
//
// ⛔NO GRAIN IS DEFINED HERE — the app makes its words from the effect
// (`ColorNoise`); this runs them. They are three, which its host reads
// through
//   fn law_word(at: u32) -> u32
// :
//   0  the frame it is thrown for: another frame, other numbers
//   1  how far the highest throw lies from the lowest, of 65535: half of it
//      up, half down
//   2  each channel by a number of its own (1), or all three by red's (0)
//
// It throws no farther than black or white, and a pixel keeps its alpha:
// what is clear stays clear.
//
// 🚨INTEGERS ALONE, AND STEP FOR STEP WITH THE APP'S `ColorNoise.through`,
// which reads the eyedropper's one pixel by the same words — so a pixel is
// thrown alike whoever draws it, whenever, on any device: what is redrawn
// under a stroke is what lay there, and a frame made ahead is the one the
// pen stands on.
//
// Needs effects/drawn.wgsl and blend/blend.wgsl.

fn noise_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let drawn = drawn_numbers(vec3<u32>(vec2<u32>(at), law_word(0u)));
  let wide = law_word(1u);
  let each = law_word(2u) != 0u;
  return vec4<u32>(
    drawn_thrown(pixel.x, drawn.x, wide),
    drawn_thrown(pixel.y, select(drawn.x, drawn.y, each), wide),
    drawn_thrown(pixel.z, select(drawn.x, drawn.z, each), wide),
    pixel.w,
  );
}
