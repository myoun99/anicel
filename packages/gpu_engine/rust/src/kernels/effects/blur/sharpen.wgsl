// fx Sharpen (colour.rs): a pixel carried on away from the four beside it,
// by as many times what it is apart from them — the Laplacian taken from
// the picture (Gonzalez and Woods, "Digital Image Processing" §3.6). A
// colour is apart from another by as much as that one covers: what is clear
// beside the ink has no colour, and does not count — the ink's edge keeps
// the ink's —, and how opaque a pixel is, is sharpened by itself.
//
// ↩️What is clear counted as black, as After Effects has it, and a line's
// edge was brightened by that, till 2026-12-26.
//
// Its word: how many times, of 4096.
//
// Needs round.wgsl before it.

// How far apart the straight `own` is from the pixel at `at`. Past the tiles
// there is none — by the first line, which no test here tells from its
// absence (held.wgsl's `held_read` has why).
fn sharpen_apart(own: vec4<i32>, at: vec2<i32>) -> vec4<i32> {
  if (held_tile_word(at.x, at.y) < 0) {
    return vec4<i32>(0, 0, 0, own.w);
  }
  let pixel = held_straight(at.x, at.y);
  let apart = own - vec4<i32>(pixel);
  let far = vec3<u32>(abs(apart.xyz));
  let counts = vec3<u32>(blend_mul(far.x, pixel.w), blend_mul(far.y, pixel.w), blend_mul(far.z, pixel.w));
  return vec4<i32>(sign(apart.xyz) * vec3<i32>(counts), apart.w);
}

fn sharpen_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let own = vec4<i32>(pixel);
  let apart = sharpen_apart(own, at - vec2<i32>(1, 0)) + sharpen_apart(own, at + vec2<i32>(1, 0))
      + sharpen_apart(own, at - vec2<i32>(0, 1)) + sharpen_apart(own, at + vec2<i32>(0, 1));
  let made = own + round_times(apart, law_word(0u));
  return vec4<u32>(clamp(made, vec4<i32>(0), vec4<i32>(65535)));
}
