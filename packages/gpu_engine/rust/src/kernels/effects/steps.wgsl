// A colour cut to steps, over one straight pixel: fx Threshold, white where
// it is bright enough and black elsewhere, and fx Posterize, each channel to
// the step its share of the way falls in. Needs shared/luma.wgsl.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (card eleven-colour-effects-
// join-the-fx-list)」, and 「a channel is told apart in 32768 parts first, as
// After Effects' own 16 bits do: one that lies where two steps meet falls to
// the one it falls to there」 (card effects-made-our-own-way).
//
// ⛔NO STEP IS DEFINED HERE — the app makes its words from the effect
// (`core/color_steps.dart`, which runs the same steps over the one pixel the
// eyedropper reads); this runs them. Two words its host reads through
//   fn law_word(at: u32) -> u32
// :
//   0  whether it goes by how bright it is, to black or white, or by steps
//   1  the least bright that is white, on the 16-bit scale — or how many
//      steps there are, black and white among them
// Every product and sum fits a word.

const STEPS_BY_LEVEL: u32 = 1u;

fn steps_channel(value: u32, levels: u32) -> u32 {
  let last = levels - 1u;
  return (min(value * levels / 65535u, last) * 65535u + (last >> 1u)) / last;
}

fn steps_16(pixel: vec4<u32>) -> vec4<u32> {
  let level = law_word(1u);
  if (law_word(0u) == STEPS_BY_LEVEL) {
    return vec4<u32>(
      steps_channel(pixel.x, level),
      steps_channel(pixel.y, level),
      steps_channel(pixel.z, level),
      pixel.w,
    );
  }
  return vec4<u32>(vec3<u32>(select(0u, 65535u, luma(pixel.xyz) >= level)), pixel.w);
}
