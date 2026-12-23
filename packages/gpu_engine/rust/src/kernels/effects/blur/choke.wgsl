// fx Simple Choker's matte: a picture's own colours under the alpha its
// blurred one makes between two levels — clear at the lower and under it,
// opaque at the higher and over it, and as far along between — After
// Effects' own (🔬AE 2027, twenty-five chokes from -100 to 100, 2026-12-23,
// card levels-shadow-and-choker-join-the-fx-list; `SimpleChoke` in
// simple_choke.dart has how far it is blurred and which levels). The
// blurred picture is what the op before put (put.wgsl), its alpha alone
// read, and the picture the source: what the effect was handed.
//
// A pixel keeps the colour it has, so where the matte grows past what is
// drawn it is what a clear pixel holds: here, black.
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl and put.wgsl.

struct Choke {
  // The lower level, of 255.
  low: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  // And the higher.
  high: u32,
}

@group(0) @binding(3) var<uniform> choke: Choke;

@compute @workgroup_size(8, 8)
fn choke_run(@builtin(global_invocation_id) id: vec3<u32>) {
  let place = vec2<u32>(choke.from_x, choke.from_y) + id.xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let low = choke.low * 257u;
  let way = choke.high * 257u - low;
  let past = clamp(put_read(x, y, choke.put_tiles).w, low, low + way) - low;
  // At most 65535 · 65535 + 32767: a u32.
  let alpha = (past * W_ONE + way / 2u) / way;
  let own = held_straight(x, y);
  let colour = select(vec3<u32>(0u), own.xyz, own.w > 0u);
  held_write(x, y, vec4<u32>(
    blend_mul(colour.x, alpha),
    blend_mul(colour.y, alpha),
    blend_mul(colour.z, alpha),
    alpha,
  ));
}
