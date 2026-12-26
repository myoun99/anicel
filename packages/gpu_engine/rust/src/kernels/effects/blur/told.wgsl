// What the laws another row tells (told.rs) read of it: the row's picture,
// straight RGBA8, lies over the chain's rectangle tile after tile as its own
// tiles do, its words read through
//   fn told_word(at: u32) -> u32
// — where a law's table lies, or past that where a law has both.
//
// Needs effects/channel.wgsl and what that needs, and held.wgsl.

// The row's pixel at `at`, straight on the 16-bit scale: no colour where it
// is clear.
fn told_pixel(at: vec2<i32>) -> vec4<u32> {
  let pixel = blend_unpack8(told_word(u32(held_tile_word(at.x, at.y))));
  return select(pixel, vec4<u32>(0u), pixel.w == 0u);
}

// How bright the row is at `at`, a half-clear white as a grey.
fn told_bright(at: vec2<i32>) -> u32 {
  let pixel = told_pixel(at);
  return blend_mul(luma(pixel.xyz), pixel.w);
}

// The number of it the menu's place `source` names (channel.wgsl).
fn told_of(source: u32, pixel: vec4<u32>) -> u32 {
  return channel_from(source, pixel, hls_of(pixel.xyz));
}
