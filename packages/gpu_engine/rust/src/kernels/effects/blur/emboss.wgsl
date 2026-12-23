// fx Emboss and Color Emboss (colour.rs): a middle grey, or the pixel's own
// colour, lit by as many times what the picture is apart so far towards a
// light and as far away from it — both between pixels, premultiplied — as
// After Effects' are (검증 2026-12-23, on
// what-reads-round-a-pixel-joins-the-fx-list), to 0.02 of 255. The alpha is
// kept.
//
// Its words: the paper's left, top, right and bottom; how far towards the
// light, across and down, 1024 to the pixel, an i32's bits each; how many
// times, of 4096; whether it is the pixel's own colour that is lit; how much
// of it lies over the picture, of 65536.
//
// Needs round.wgsl before it.

// The picture `by` from `at`, between the four pixels round it: 65535 · 1024
// · 1024 is past a u32, so 22 bits of what lies between two go down, and the
// four under them — a sixtieth of the last bit put — do not.
fn emboss_between(at: vec2<i32>, by: vec2<i32>) -> vec3<i32> {
  let first = at + (by >> vec2<u32>(10u));
  let part = vec2<u32>(by & vec2<i32>(1023));
  let above = round_seen(first, at).xyz * (1024u - part.x) + round_seen(first + vec2<i32>(1, 0), at).xyz * part.x;
  let below = round_seen(first + vec2<i32>(0, 1), at).xyz * (1024u - part.x)
      + round_seen(first + vec2<i32>(1, 1), at).xyz * part.x;
  let both = (above >> vec3<u32>(4u)) * (1024u - part.y) + (below >> vec3<u32>(4u)) * part.y;
  return vec3<i32>((both + 32768u) >> vec3<u32>(16u));
}

fn emboss_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let by = vec2<i32>(bitcast<i32>(law_word(4u)), bitcast<i32>(law_word(5u)));
  let apart = emboss_between(at, by) - emboss_between(at, -by);
  let lit = vec3<i32>(select(vec3<u32>(32768u), pixel.xyz, law_word(7u) == 1u));
  let made = clamp(lit + round_times(vec4<i32>(apart, 0), law_word(6u)).xyz, vec3<i32>(0), vec3<i32>(65535));
  return vec4<u32>(round_laid(pixel.xyz, vec3<u32>(made), law_word(8u)), pixel.w);
}
