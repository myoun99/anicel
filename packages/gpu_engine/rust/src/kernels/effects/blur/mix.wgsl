// A chain's mix (I-226 ②): what the op before it put, laid against what
// that op was handed — or against what the whole chain was handed — at a
// share `m` of 65535: (1 − m)·handed + m·put, premultiplied on the 16-bit
// scale and rounded once. AE's Compositing Options ▸ Effect Opacity, and an
// adjustment's mix: no fade, no two layers drawn one over the other (R6b).
// What was handed is the source (held_read), what the op put is put.wgsl's,
// and the mix is put in the target — over the grid from the pixel the
// share's next two words say on, as far as the workgroups go (mix.rs: the
// tiles a run puts again).
//
// By a picture (mix_run_by) each pixel's share is `m` of how far that
// picture covers it: an adjustment layer's masks — what they leave out is
// what the chain was handed (card fx-masks-and-mattes).
//
// Needs held.wgsl and put.wgsl before it.

// The share, then put.wgsl's three.
@group(0) @binding(3) var<uniform> mix_share: vec4<u32>;
// The picture a mix goes by, the grid's tiles: its alpha alone is read.
@group(0) @binding(5) var<storage, read> mix_by: array<u32>;

// The pixel at (x, y) mixed at `share`.
fn mix_put_at(x: i32, y: i32, share: u32) {
  let handed = held_read(x, y);
  let put = put_read(x, y, mix_share.w);
  // At most 65535 · 65535 + 32767: a u32.
  var mixed: vec4<u32>;
  for (var c = 0u; c < 4u; c++) {
    mixed[c] = (handed[c] * (65535u - share) + put[c] * share + 32767u) / 65535u;
  }
  held_write(x, y, mixed);
}

@compute @workgroup_size(8, 8)
fn mix_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = mix_share.yz + held_id(here).xy;
  if (put_in_grid(place)) {
    mix_put_at(held.grid_x0 + i32(place.x), held.grid_y0 + i32(place.y), mix_share.x);
  }
}

@compute @workgroup_size(8, 8)
fn mix_run_by(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = mix_share.yz + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  // Its coverage on the 16-bit scale, as a stored byte is widened.
  let covered = (mix_by[held_tile_word(x, y)] >> 24u) * 257u;
  mix_put_at(x, y, (mix_share.x * covered + 32767u) / 65535u);
}
