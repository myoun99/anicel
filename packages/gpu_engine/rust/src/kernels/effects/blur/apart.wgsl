// fx Unsharp Mask: each straight channel carried on, away from what the
// picture blurred is there, so many times what the two are apart — the
// darkroom's, as Gonzalez and Woods have it (Digital Image Processing,
// §3.6, highboost filtering) — less a threshold, by which all that is apart
// is taken as less, not only what is under it: Donoho's soft threshold
// (1995), so a slope comes out a slope and no step.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (🔬AE 2027, eleven of them,
// 2026-12-25, card what-reads-round-a-pixel-joins-the-fx-list): to 0.02 of 255
// where all of the picture is opaque」, blurred twice as wide as its radius by
// a blur measured there. The blur is the app's own since (유저: our own, on
// published formulas — card effects-made-our-own-way). The threshold was
// first known so and is the same still: it is Donoho's form, whole.
//
// What the op before put (put.wgsl) is the picture blurred, premultiplied:
// over its own alpha, so what is clear counts for nothing in it (Knutsson
// and Westin's normalized convolution, 1993).
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl and put.wgsl.

struct Apart {
  // How many times, the whole of it and its 65535ths.
  times: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  part: u32,
  // The threshold, on the 16-bit scale.
  least: u32,
}

@group(0) @binding(3) var<uniform> apart: Apart;

// A channel of the picture, `own`, away from the same one blurred.
fn apart_from(own: u32, blurred: u32) -> u32 {
  let far = max(own, blurred) - min(own, blurred);
  let past = max(far, apart.least) - apart.least;
  let by = past * apart.times + blend_mul(past, apart.part);
  return select(max(own, by) - by, min(own + by, W_ONE), own >= blurred);
}

@compute @workgroup_size(8, 8)
fn apart_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(apart.from_x, apart.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let own = held_straight(x, y);
  let blurred = put_straight(x, y, apart.put_tiles, own);
  held_write(x, y, blend_premultiplied(vec4<u32>(
    apart_from(own.x, blurred.x),
    apart_from(own.y, blurred.y),
    apart_from(own.z, blurred.z),
    own.w,
  )));
}
