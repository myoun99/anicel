// A tile of what stands still of a plan (still.rs): what some of its steps
// laid on nothing, two words a pixel on the 16-bit scale as the stack keeps
// them between passes (composite.wgsl's save) — tile after tile on a page,
// the one in slot s from word s × 2 × TILE_TEXELS on.
//
// ⛔NO STORED TILE (shared/one_stored_read.rs): no pool keeps one, none is
// folded, and no row is keyed, coloured or posed as it is read — it is laid
// where it lies.
//
// Needs shared/pages.wgsl and shared/tile.wgsl before it, and composite.wgsl
// round it: read off the pages its rows' tiles are.

// What step `at` laid at canvas pixel (x, y): nothing where it laid nothing
// on the tile. Its page is read at one site, as a stored tile's is.
fn still_pixel(at: u32, x: i32, y: i32) -> vec4<u32> {
  let entry = tile_entry(at, x, y);
  if (entry == NO_TILE) {
    return vec4<u32>(0u);
  }
  let k = plan[pass_.pages_at + (entry >> 16u)];
  let first = ((entry & 0xffffu) * TILE_TEXELS + tile_texel(u32(x), u32(y))) * 2u;
  var pair: vec2<u32>;
  for (var i = 0u; i < 2u; i++) {
    pair[i] = page_word(k, first + i);
  }
  return blend_unpack16(pair);
}
