// A chain's mix (I-226 ②): what the op before it put, laid against what
// that op was handed — or against what the whole chain was handed — at a
// share `m` of 65535: (1 − m)·handed + m·put, premultiplied on the 16-bit
// scale and rounded once. AE's Compositing Options ▸ Effect Opacity, and an
// adjustment's mix: no fade, no two layers drawn one over the other (R6b).
// What was handed is the source (held_read); what the op put lies in
// `mix_put` as the target lies, and the mix is put in the target — over the
// grid from the pixel the share's next two words say on, as far as the
// workgroups go (mix.rs: the tiles a run puts again).
//
// By a picture (mix_run_by) each pixel's share is `m` of how far that
// picture covers it: an adjustment layer's masks — what they leave out is
// what the chain was handed (card fx-masks-and-mattes).
//
// Needs held.wgsl before it.

@group(0) @binding(3) var<uniform> mix_share: vec4<u32>;
@group(0) @binding(4) var<storage, read> mix_put: array<u32>;
// The picture a mix goes by, the grid's tiles: its alpha alone is read.
@group(0) @binding(5) var<storage, read> mix_by: array<u32>;

// What the op put at (x, y), premultiplied on the 16-bit scale: laid out
// as the target is.
fn mix_put_read(x: i32, y: i32) -> vec4<u32> {
  if (held.target_tiles == 1u) {
    return blend_unpack8_premultiplied(mix_put[held_tile_word(x, y)]);
  }
  let at = held_plane_word(x, y, held.target_x0, held.target_y0, held.target_width, 2u);
  return blend_unpack16(vec2<u32>(mix_put[at], mix_put[at + 1u]));
}

// Whether the grid holds its pixel `place`.
fn mix_in_grid(place: vec2<u32>) -> bool {
  return place.x < held.grid_columns * TILE_SIDE && place.y < held.grid_rows * TILE_SIDE;
}

// The pixel at (x, y) mixed at `share`.
fn mix_put_at(x: i32, y: i32, share: u32) {
  let handed = held_read(x, y);
  let put = mix_put_read(x, y);
  // At most 65535 · 65535 + 32767: a u32.
  var mixed: vec4<u32>;
  for (var c = 0u; c < 4u; c++) {
    mixed[c] = (handed[c] * (65535u - share) + put[c] * share + 32767u) / 65535u;
  }
  held_write(x, y, mixed);
}

@compute @workgroup_size(8, 8)
fn mix_run(@builtin(global_invocation_id) id: vec3<u32>) {
  let place = mix_share.yz + id.xy;
  if (mix_in_grid(place)) {
    mix_put_at(held.grid_x0 + i32(place.x), held.grid_y0 + i32(place.y), mix_share.x);
  }
}

@compute @workgroup_size(8, 8)
fn mix_run_by(@builtin(global_invocation_id) id: vec3<u32>) {
  let place = mix_share.yz + id.xy;
  if (!mix_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  // Its coverage on the 16-bit scale, as a stored byte is widened.
  let covered = (mix_by[held_tile_word(x, y)] >> 24u) * 257u;
  mix_put_at(x, y, (mix_share.x * covered + 32767u) / 65535u);
}
