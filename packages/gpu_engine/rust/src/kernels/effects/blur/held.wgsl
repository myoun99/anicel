// What a blur's passes share — the Gaussian's (gaussian.wgsl) and a blur
// along a way's (line.wgsl): where a pass reads and puts a pixel, the
// grid's tiles, straight RGBA8, or a plane of two words a pixel, 16 bits a
// channel; and the pixel between them, premultiplied on the 16-bit scale —
// read from a stored word and stored back as every blur reads and stores
// one (blend.wgsl's blend_unpack8_premultiplied and
// blend_pack8_premultiplied).
//
// Needs shared/isqrt.wgsl, blend/blend.wgsl and shared/tile.wgsl before it.
// The pass that follows binds 3 and up.

// Where a pass's source and target hold the pixel at (x, y): the grid's
// tiles (1) or a plane whose top-left pixel is (x0, y0), `width` pixels a
// row. The grid's top-left is a pixel, its size in tiles. And the
// workgroups of the pass before this submit's (held_group).
struct Held {
  source_tiles: u32,
  source_x0: i32,
  source_y0: i32,
  source_width: u32,
  target_tiles: u32,
  target_x0: i32,
  target_y0: i32,
  target_width: u32,
  grid_x0: i32,
  grid_y0: i32,
  grid_columns: u32,
  grid_rows: u32,
  before_across: u32,
  before_down: u32,
  held_pad0: u32,
  held_pad1: u32,
}

@group(0) @binding(0) var<uniform> held: Held;
@group(0) @binding(1) var<storage, read> pixels_in: array<u32>;
@group(0) @binding(2) var<storage, read_write> pixels_out: array<u32>;

// The workgroups of a pass before those this submit runs of it, across and
// down: a pass that would keep the device long goes in several
// (blur/mod.rs's `submits`), and each workgroup is told by its place in
// the whole of it.
fn held_group(group: vec3<u32>) -> vec3<u32> {
  return group + vec3<u32>(held.before_across, held.before_down, 0u);
}

// An invocation's place in the whole of a pass whose workgroups are 8 by 8,
// as [`held_group`] has its group's.
fn held_id(id: vec3<u32>) -> vec3<u32> {
  return id + 8u * vec3<u32>(held.before_across, held.before_down, 0u);
}

// Where pixel (x, y) is among the grid's tiles — tile after tile, rows of
// them — or none past the grid.
//
// 🔬LEFT BY A BRANCH, measured (검증/메인PC, 2027-01-01, Galaxy Tab S9 Ultra;
// card a-blur-takes-twice-as-long-on-the-galaxy-since-chains-go-in-parts): a
// box blur of 2340 × 1654, three over and 5 · 20 · 100 · 500 round, takes
// 38 · 41 · 52 · 123 ms so. ↩️Told by a select, for a law's loops ask it tap
// after tap, it took 47 · 51 · 64 · 148, and no law that asks it so —
// Compound Blur, the median, the line's — was any faster.
fn held_tile_word(x: i32, y: i32) -> i32 {
  let lx = x - held.grid_x0;
  let ly = y - held.grid_y0;
  if (lx < 0 || ly < 0 || u32(lx) >= held.grid_columns * TILE_SIDE
      || u32(ly) >= held.grid_rows * TILE_SIDE) {
    return -1;
  }
  let tile = (u32(ly) / TILE_SIDE) * held.grid_columns + u32(lx) / TILE_SIDE;
  return i32(tile * TILE_TEXELS + tile_texel(u32(lx), u32(ly)));
}

// Where pixel (x, y) begins in a plane of `words` words a pixel.
fn held_plane_word(x: i32, y: i32, x0: i32, y0: i32, width: u32, words: u32) -> u32 {
  return (u32(y - y0) * width + u32(x - x0)) * words;
}

// The source's pixel (x, y), premultiplied on the 16-bit scale.
fn held_read(x: i32, y: i32) -> vec4<u32> {
  if (held.source_tiles == 1u) {
    let at = held_tile_word(x, y);
    // Past the grid, nothing — by this line: a read past a buffer gives what
    // the device likes (WGSL), 0 on the Surface's DX12, so no test there
    // tells this line from its absence (mutant b11, 11-05).
    if (at < 0) {
      return vec4<u32>(0u);
    }
    return blend_unpack8_premultiplied(pixels_in[at]);
  }
  let at = held_plane_word(x, y, held.source_x0, held.source_y0, held.source_width, 2u);
  return blend_unpack16(vec2<u32>(pixels_in[at], pixels_in[at + 1u]));
}

// The source's pixel at `at`, premultiplied on the 16-bit scale — nothing
// past the grid, which holds all there is of it.
fn held_seen(at: vec2<i32>) -> vec4<u32> {
  let word = held_tile_word(at.x, at.y);
  if (held.source_tiles == 1u) {
    return blend_unpack8_premultiplied(select(pixels_in[max(word, 0)], 0u, word < 0));
  }
  let first = held_plane_word(at.x, at.y, held.source_x0, held.source_y0, held.source_width, 2u);
  let pair = vec2<u32>(pixels_in[select(first, 0u, word < 0)], pixels_in[select(first, 0u, word < 0) + 1u]);
  return select(blend_unpack16(pair), vec4<u32>(0u), word < 0);
}

// The source's pixel (x, y), in the grid, straight on the 16-bit scale: a
// stored word's bytes widened — as the walk reads a row's (composite.wgsl's
// row_shown), no colour lost under a low alpha —, a plane's pixel over its
// own alpha, which premultiplied again is the very pixel. What a pass that
// works on straight colour reads — the colour's (colour.wgsl), the lens
// blur's light (light.wgsl) — where a blur hands it a plane (I-226 ①).
fn held_straight(x: i32, y: i32) -> vec4<u32> {
  if (held.source_tiles == 1u) {
    return blend_unpack8(pixels_in[held_tile_word(x, y)]);
  }
  return held_apart(held_read(x, y));
}

// A premultiplied pixel straight, as a blend reads it.
fn held_apart(pixel: vec4<u32>) -> vec4<u32> {
  // A clear pixel holds no colour in a plane, so what this gives it is
  // what it is (mutant m13, 12-16: no value tells the two apart) — and no
  // division by no alpha below.
  if (pixel.w == 0u) {
    return vec4<u32>(0u);
  }
  return vec4<u32>(
    blend_over_alpha(pixel.x * 65535u, pixel.w),
    blend_over_alpha(pixel.y * 65535u, pixel.w),
    blend_over_alpha(pixel.z * 65535u, pixel.w),
    pixel.w,
  );
}

// Puts `pixel` at (x, y) in the target — stored, among the tiles.
fn held_write(x: i32, y: i32, pixel: vec4<u32>) {
  if (held.target_tiles == 1u) {
    pixels_out[held_tile_word(x, y)] = blend_pack8_premultiplied(pixel);
    return;
  }
  let at = held_plane_word(x, y, held.target_x0, held.target_y0, held.target_width, 2u);
  let pair = blend_pack16(pixel);
  pixels_out[at] = pair.x;
  pixels_out[at + 1u] = pair.y;
}
