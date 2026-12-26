// What a picture casts (colour.rs): one colour, fallen some way from it,
// where it is opaque and as opaque as a share of that — fx Drop Shadow's and
// Radial Shadow's, for a Gaussian to blur. It falls between pixels as well as
// on them, so a shadow that goes slowly goes evenly.
//
// A pixel that is half clear lets half of the light by, and may give it its
// own colour (a Radial Shadow's Glass Edge): as much of the way there from
// the one colour as light goes through, by its last word.
//
// Its words: the colour, R|G<<8|B<<16; how much of it the whole of an alpha
// casts, of 65535; how far it falls to the right and down, 1024 to the
// pixel, an i32's bits each; how much of its own colour it takes where all
// of the light goes through, of 4096.
//
// Needs round.wgsl before it.

fn cast_at(at: vec2<i32>) -> vec4<u32> {
  let falls = vec2<i32>(bitcast<i32>(law_word(2u)), bitcast<i32>(law_word(3u)));
  let casts = round_between(at * ROUND_PARTS - falls, ROUND_ALL);
  // At most 65535 · 8192: a u32.
  let own = min(((W_ONE - casts.w) * law_word(4u) + 2048u) >> 12u, W_ONE);
  let colour = (blend_unpack8(law_word(0u)).xyz * (W_ONE - own) + held_apart(casts).xyz * own + W_ONE / 2u) / W_ONE;
  return vec4<u32>(colour, blend_mul(casts.w, law_word(1u)));
}
