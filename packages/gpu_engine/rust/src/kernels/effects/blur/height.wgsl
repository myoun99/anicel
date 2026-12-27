// A picture read as a height, for fx Emboss and Color Emboss to light the
// slopes of (relief.wgsl) once it is softened: a pixel stands as high as it
// is opaque, and as high again as it is bright — so black ink rises off what
// is clear, and white off the ink.
//
// It is put twice, side by side: as it lies, and with the paper's edge
// standing in for what lies past it, by which what lies on the paper is lit —
// a colour that fills it ends in no slope there.
//
// Its words: the paper's left, top, right and bottom, i32s.
//
// Needs shared/luma.wgsl and round.wgsl before it.

// Of what lies premultiplied at `at`, all there is of either half of it.
fn height_of(at: vec2<i32>) -> u32 {
  let seen = held_seen(at);
  return (seen.w + luma(seen.xyz) + 1u) >> 1u;
}

fn height_at(at: vec2<i32>) -> vec4<u32> {
  let paper = vec4<i32>(colour_words[0]);
  return vec4<u32>(height_of(at), height_of(clamp(at, paper.xy, paper.zw - 1)), 0u, 65535u);
}
