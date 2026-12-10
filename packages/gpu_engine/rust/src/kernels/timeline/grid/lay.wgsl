// A view's screen of frame grid tiles (grid-on-the-engine ⓑ, 관제
// 2026-11-08 16:42): each tile a row lays, through R1 — the map from the
// screen's pixels to the tile's — onto the pixels whose centres its box
// holds, and what none holds clear. Premultiplied once, here, as Flutter
// reads a surface (premultiply.wgsl): the tile is stored straight, as R1
// reads a word (grid.wgsl).
//
// DRAWN, in one render pass (lay.rs `GridLay::lay` has why): each draw
// covers the whole screen and the scissor keeps the pixels it makes — the
// pixels whose centres lie in it, exactly those of the scissor's rectangle.
// What a fragment returns is what a store put, byte for byte: the screen
// is a unorm target and nothing blends, and n/255 comes back as n.
//
// Needs shared/wide.wgsl, shared/resample.wgsl and shared/premultiply.wgsl
// before it.

struct Laid {
  // The tile's pixels across and down.
  width: u32,
  height: u32,
  // R1's words (resample.rs's ResampleMap::words): the screen's pixel to
  // the tile's.
  map: array<u32, RESAMPLE_MAP_WORDS>,
}

@group(0) @binding(0) var<storage, read> laid: Laid;
@group(0) @binding(1) var tile: texture_2d<f32>;

// 🚨THE TILE'S OWN TEXEL, NOT resample.wgsl's "0 OUTSIDE IT" (card
// the-grid-screen-lets-a-frame-line-through-a-white-block): this pass lays
// only the pixels whose centres the box holds, so each of them is inside
// the tile — but for R1's fixed point. Its scale is a Q.20 word, and at a
// stretch a centre on the tile's edge lands a hair past that edge: read as
// 0, S5 at 312 % showed a column of the sheet through a block. Nearest and
// the copy are all that reach this (lay.rs `laid_by`), so outside can only
// be that hair.
fn resample_texel(source: u32, x: i32, y: i32) -> u32 {
  let last = vec2<i32>(i32(laid.width) - 1, i32(laid.height) - 1);
  // The one float step: an 8-bit unorm texel read as a float packs back to
  // its byte on every device, as grid.wgsl's store comes back.
  return pack4x8unorm(textureLoad(tile, clamp(vec2<i32>(x, y), vec2<i32>(0), last), 0));
}

// One triangle over the whole screen, (−1, −1) (3, −1) (−1, 3): the
// scissor says which of its pixels a draw makes.
@vertex
fn lay_cover(@builtin(vertex_index) corner: u32) -> @builtin(position) vec4<f32> {
  let at = vec2<f32>(f32((corner << 1u) & 2u), f32(corner & 2u));
  return vec4<f32>(at * 2.0 - 1.0, 0.0, 1.0);
}

@fragment
fn lay_clear() -> @location(0) vec4<f32> {
  return vec4<f32>(0.0);
}

// A fragment's position is its pixel's centre, p + ½: the pixel is its
// floor.
@fragment
fn lay_tile(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  let word = resample(resample_map(laid.map), 0u, i32(centre.x), i32(centre.y));
  return unpack4x8unorm(premultiply8(word));
}
