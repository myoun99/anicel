// What a pass that lays reads beside its source (held.wgsl): the picture
// the op before it put, laid against what that op, or one before it, was
// handed — a mix's (mix.wgsl), a glow's light (glow.wgsl). It lies as the
// op that put it hands it on: the grid's tiles, or a plane over the grid.
//
// Of such a pass's uniform words the first is its own; the next two are the
// grid's pixel its first thread puts (mix.rs's `again`), the fourth whether
// the picture is tiles (1) or a plane (0), and the rest its own again.
//
// Needs shared/tile.wgsl, blend/blend.wgsl and held.wgsl.

@group(0) @binding(4) var<storage, read> put_pixels: array<u32>;

// What the op put at (x, y), in the grid, premultiplied on the 16-bit
// scale.
fn put_read(x: i32, y: i32, tiles: u32) -> vec4<u32> {
  if (tiles == 1u) {
    return blend_unpack8_premultiplied(put_pixels[held_tile_word(x, y)]);
  }
  let width = held.grid_columns * TILE_SIDE;
  let at = held_plane_word(x, y, held.grid_x0, held.grid_y0, width, 2u);
  return blend_unpack16(vec2<u32>(put_pixels[at], put_pixels[at + 1u]));
}

// What the op put at (x, y), straight — and where it put nothing, the
// pixel's `own`, straight too: a picture blurred has no colour there to
// tell one by.
fn put_straight(x: i32, y: i32, tiles: u32, own: vec4<u32>) -> vec4<u32> {
  let put = put_read(x, y, tiles);
  return select(held_apart(put), own, put.w == 0u);
}

// One pixel over another, both premultiplied.
fn put_under(upper: vec4<u32>, lower: vec4<u32>) -> vec4<u32> {
  let left = W_ONE - upper.w;
  return upper + vec4<u32>(
    blend_mul(lower.x, left),
    blend_mul(lower.y, left),
    blend_mul(lower.z, left),
    blend_mul(lower.w, left),
  );
}

// Whether the grid holds its pixel `place`.
fn put_in_grid(place: vec2<u32>) -> bool {
  return place.x < held.grid_columns * TILE_SIDE && place.y < held.grid_rows * TILE_SIDE;
}
