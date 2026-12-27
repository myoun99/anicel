// fx Emboss and Color Emboss (colour.rs): a middle grey, or the pixel's own
// colour, lit by as many times what the picture is apart so far towards a
// light and as far away from it: how much it rises along that way, by a
// central difference (Gonzalez and Woods, "Digital Image Processing" §3.6),
// for a picture read as a height is lit as its slope faces the light. Both
// ends lie between pixels, premultiplied. The alpha is kept.
//
// ↩️Till 2026-12-26 it said 「both between pixels, premultiplied — as After
// Effects' are (검증 2026-12-23, on what-reads-round-a-pixel-joins-the-fx-
// list), to 0.02 of 255」, and the sums are the same still; what they stand
// on is told anew since (유저: our own, on published formulas — card
// effects-made-our-own-way). ⚠️The source has a difference tell a slope; that
// it is taken so many times over, and not halved, it does not say.
//
// Its words: the paper's left, top, right and bottom; how far towards the
// light, across and down, 1024 to the pixel, an i32's bits each; how many
// times, of 4096; whether it is the pixel's own colour that is lit; how much
// of it lies over the picture, of 65536.
//
// Needs round.wgsl before it.

// The picture `by` from `at`, as it is seen from there, between the four
// pixels round it.
fn emboss_between(at: vec2<i32>, by: vec2<i32>) -> vec3<i32> {
  let first = at + (by >> vec2<u32>(ROUND_PART_BITS));
  return vec3<i32>(round_mixed(
    round_seen(first, at),
    round_seen(first + vec2<i32>(1, 0), at),
    round_seen(first + vec2<i32>(0, 1), at),
    round_seen(first + vec2<i32>(1, 1), at),
    vec2<u32>(by & vec2<i32>(ROUND_PARTS - 1)),
  ).xyz);
}

fn emboss_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let by = vec2<i32>(bitcast<i32>(law_word(4u)), bitcast<i32>(law_word(5u)));
  let apart = emboss_between(at, by) - emboss_between(at, -by);
  let lit = vec3<i32>(select(vec3<u32>(32768u), pixel.xyz, law_word(7u) == 1u));
  let made = clamp(lit + round_times(vec4<i32>(apart, 0), law_word(6u)).xyz, vec3<i32>(0), vec3<i32>(65535));
  return vec4<u32>(round_laid(pixel.xyz, vec3<u32>(made), law_word(8u)), pixel.w);
}
