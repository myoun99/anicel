// The light a camera lens blur hands itself, from its first circle to the
// one that softens it (lens.rs's `Lens::circles`): a pixel as light.wgsl
// reads it — premultiplied on the 16-bit scale, a boosted channel past
// 65535 —, four words, so what is brighter than white is as bright after
// the first circle as before it.
//
// Needs light.wgsl and held.wgsl before it.

// What held.wgsl's Held says of a source and a target that hold it: neither
// the tiles (1) nor a plane of what is no brighter than white (0).
const HELD_LIT: u32 = 2u;

// The source's pixel (x, y) through `light` — or as the circle before
// lit it.
fn lit_read(x: i32, y: i32, light: Light) -> vec4<u32> {
  if (held.source_tiles == HELD_LIT) {
    let at = held_plane_word(x, y, held.source_x0, held.source_y0, held.source_width, 4u);
    return vec4<u32>(pixels_in[at], pixels_in[at + 1u], pixels_in[at + 2u], pixels_in[at + 3u]);
  }
  return light_read(held_straight(x, y), light);
}

// Puts `lit` at (x, y) of a target that holds it.
fn lit_write(x: i32, y: i32, lit: vec4<u32>) {
  let at = held_plane_word(x, y, held.target_x0, held.target_y0, held.target_width, 4u);
  pixels_out[at] = lit.x;
  pixels_out[at + 1u] = lit.y;
  pixels_out[at + 2u] = lit.z;
  pixels_out[at + 3u] = lit.w;
}
