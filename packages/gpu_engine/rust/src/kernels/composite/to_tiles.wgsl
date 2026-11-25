// The composite's pixels as output tiles: each put whole at its place by
// the last pass itself (`onto_put`, a page this pass binds to put on —
// shared/pages.rs's `Pages::writable`): a picture's slot in the pictures'
// pool, or the tile's own in its run's part of the out. Straight as every
// engine pixel is, and nothing outside the output's pixels, as a canvas's
// picture ends at the canvas while its tiles reach on to their 128th pixel.
// A place is the k of its page over its slot (mod.rs's `places_of`).
//
// ↩️Till 2026-11-26 the tiles waited in `work` past the stack and were
// copied out after each run — a copy a tile for a picture: 🔬~1100 of them
// a picture of CSM 14 cut 346, its CPU 6.4 ms with them and 2.8 without,
// its GPU 1.90 and 1.44 (RTX 4080, card a-warm-picture-composites-six-
// times-slower-on-the-galaxy-tab).

fn put(tile: u32, texel: u32, x: i32, y: i32, inside: bool, word: u32) {
  let place = plan[pass_.places_at + tile];
  onto_put(place >> 16u, (place & 0xffffu) * TILE_TEXELS + texel, select(0u, word, inside));
}
