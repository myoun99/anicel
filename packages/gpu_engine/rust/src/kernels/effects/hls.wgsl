// Every colour turned over in HLS, over one straight pixel: fx Invert's hue,
// lightness and saturation. Needs hexcone.wgsl.
//
// ↩️Till 2026-12-26 it ran fx Color Balance (HLS) as well, both 「After
// Effects' own (card eleven-colour-effects-join-the-fx-list)」 (card
// effects-made-our-own-way).
//
// ⛔NO TURN IS DEFINED HERE — the app makes its words from the effect
// (`core/hls_change.dart`, which runs the same steps over the one pixel the
// eyedropper reads); this runs them. It is two words its host reads through
//   fn law_word(at: u32) -> u32
// :
//   0  what of a colour is turned over: bit 0 its hue, to the one across
//      from it; bit 1 its lightness; bit 2 how much of what its lightness
//      lets them its channels lie apart, a grey's not at all
//   1  how much of it is laid over what was, of 2^16

const HLS_HUE_OVER: u32 = 1u;
const HLS_LIGHT_OVER: u32 = 2u;
const HLS_CHROMA_OVER: u32 = 4u;

// The turn over a straight pixel on the 16-bit scale, its alpha as it was.
fn hls_16(pixel: vec4<u32>) -> vec4<u32> {
  let does = law_word(0u);
  let at = hls_of(pixel.xyz);
  // There is as much room at a lightness as at the one turned over.
  let made = hls_colour(Hls(
    select(at.hue, (at.hue + HLS_TURN / 2u) % HLS_TURN, (does & HLS_HUE_OVER) != 0u),
    select(at.light, HLS_WHITE - at.light, (does & HLS_LIGHT_OVER) != 0u),
    select(at.chroma, hls_most(at.light) - at.chroma, ((does & HLS_CHROMA_OVER) != 0u) & (at.chroma > 0u)),
  ));
  return vec4<u32>(hls_toward(pixel.xyz, made, law_word(1u)), pixel.w);
}
