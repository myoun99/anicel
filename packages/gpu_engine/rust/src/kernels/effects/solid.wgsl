// A straight pixel over one colour: fx Solid Composite — the picture, as
// much of it as it is let, laid by a blend over the paper in that colour, as
// much of which as it is.
//
// ⛔NO COLOUR IS DEFINED HERE — the app makes the words from the effect
// (`PaintedSolid`). Eight, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0     the blend the picture is laid by (blend.wgsl's)
//   1     the colour, R|G<<8|B<<16
//   2, 3  how much of it there is, and of the picture, of 65535
//   4…7   the paper's left, top, right and bottom, i32s: the colour is on it
//         alone
//
// Needs blend/blend.wgsl.

const SOLID_PAPER: u32 = 1u;

// The pixel at `at`, straight, over the colour there, as it is put.
fn solid_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let laid = vec4<u32>(pixel.xyz, blend_mul(pixel.w, law_word(3u)));
  let solid = vec4<u32>(blend_unpack8(law_word(1u)).xyz, law_word(2u));
  return blend_premultiplied(blend_composite(law_word(0u), laid, select(vec4<u32>(0u), solid, on_the_paper(SOLID_PAPER, at))));
}
