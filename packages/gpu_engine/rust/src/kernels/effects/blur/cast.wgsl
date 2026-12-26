// What a picture casts (colour.rs): one colour, fallen some way from it,
// where it is opaque and as opaque as a share of that — fx Drop Shadow's,
// for its Gaussian to blur. It falls between pixels as well as on them, so a
// shadow that goes slowly goes evenly.
//
// Its words: the colour, R|G<<8|B<<16; how much of it the whole of an alpha
// casts, of 65535; how far it falls to the right and down, 1024 to the
// pixel, an i32's bits each.
//
// Needs round.wgsl before it.

fn cast_at(at: vec2<i32>) -> vec4<u32> {
  let falls = vec2<i32>(bitcast<i32>(law_word(2u)), bitcast<i32>(law_word(3u)));
  let alpha = round_between(at * ROUND_PARTS - falls, ROUND_ALL).w;
  return vec4<u32>(blend_unpack8(law_word(0u)).xyz, blend_mul(alpha, law_word(1u)));
}
