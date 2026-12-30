// One colour laid over a pixel, as much of it as a shape takes of that: what
// fx Checkerboard, Grid, Circle and Vignette (pattern.wgsl), Focus Lines and
// Speed Lines (streaks.wgsl) end in. Its host's words from the second on are
// its own:
//   1       the blend it is laid by (blend.wgsl's), or by itself, the
//           picture gone (INKED_ALONE). By itself and by Normal it shows
//           where the picture is clear too; by any other it changes the
//           picture's colour alone (blend_within): where there is none there
//           is nothing to blend with
//   2, 3    its colour, R|G<<8|B<<16, and how much of it, of 65535
//   4…7     the paper's left, top, right and bottom, i32s: nothing is laid
//           past it
//
// 🗣️That a blend but Normal changes the picture's colour alone is the user's
// (2026-12-28, card effects-made-our-own-way-Q2, what is shown where being
// taken from After Effects and the other tools of the trade: 「그런건
// 동작적인건 ae나 다른 프로툴 참고정도로 해서」). ↩️It was first known so on
// the 26th (card a-pattern-laid-by-a-blend-stays-within-the-drawing), and for
// half a day of the 28th a pattern lay on clear paper by every blend, as a
// row does. The sums it is laid by are blend.wgsl's own.
//
// Needs blend/blend.wgsl.

const INKED_ALONE: u32 = 32u;
const INKED_PAPER: u32 = 1u;

// The pixel at `at`, straight, with `taken` of 65535 of the colour over it,
// as it is put.
fn inked_16(pixel: vec4<u32>, at: vec2<i32>, taken: u32) -> vec4<u32> {
  let blend = law_word(1u);
  if (!on_the_paper(INKED_PAPER, at)) {
    return blend_premultiplied(select(pixel, vec4<u32>(0u), blend == INKED_ALONE));
  }
  let colour = vec4<u32>(blend_unpack8(law_word(2u)).xyz, blend_mul(taken, law_word(3u)));
  if (blend == INKED_ALONE) {
    return blend_premultiplied(colour);
  }
  if (blend == BLEND_NORMAL) {
    return blend_premultiplied(blend_composite(blend, colour, pixel));
  }
  return blend_premultiplied(blend_within(blend, colour, pixel));
}
