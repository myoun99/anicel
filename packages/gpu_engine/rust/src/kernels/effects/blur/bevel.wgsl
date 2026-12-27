// fx Bevel Alpha: the picture's own colour lit where it rises towards a
// light and darkened where it falls away from one, read as a height: how
// opaque it is, blurred, so that an edge is a slope (Blinn, "Simulation of
// wrinkled surfaces", 1978). A slope is lit by how squarely it faces the
// light (Lambert's cosine law), so by how much it rises along the light's
// way: across by the cosine and down by the sine, a blurred picture's slope
// one way made of its slopes the two others (Freeman and Adelson, "The
// design and use of steerable filters", 1991).
//
// What the op before put (put.wgsl) is that picture blurred, and the
// picture the source (held_read): its alpha is kept, and what is clear
// stays so. Past what was put there is nothing.
//
// ↩️A draft of it, never landed, was held to twelve of After Effects 2027's
// (2026-12-26, card warps-edges-and-light-join-the-fx-list): the mean of
// seven ways, fifteen degrees between them. This is another formula (card
// effects-made-our-own-way).
//
// ⛔NO SLOPE IS DEFINED HERE — the app makes the words (`PaintedBevel`).
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl and put.wgsl.

struct Bevel {
  // How many times what the picture rises between a pixel's two neighbours
  // it is lit by, of 256.
  times: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  // The way from the light, across and down, 4096 long.
  across: i32,
  down: i32,
  // How much of each colour the steepest is lit by, of 65536.
  red: u32,
  green: u32,
  blue: u32,
}

@group(0) @binding(3) var<uniform> bevel: Bevel;

// How opaque what was put is at (x, y).
fn bevel_height(x: i32, y: i32) -> i32 {
  if (held_tile_word(x, y) < 0) {
    return 0;
  }
  return i32(put_read(x, y, bevel.put_tiles).w);
}

@compute @workgroup_size(8, 8)
fn bevel_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(bevel.from_x, bevel.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let rises = vec2<i32>(
    bevel_height(x + 1, y) - bevel_height(x - 1, y),
    bevel_height(x, y + 1) - bevel_height(x, y - 1),
  );
  // At most 2 · 65535 · 4096 either way, and no more than 131071 · 32768 of
  // a u32 under it.
  let along = (rises.x * bevel.across + rises.y * bevel.down + 2048) >> 12u;
  let strength = min((u32(abs(along)) * bevel.times + 128u) >> 8u, W_ONE);
  // At most 65535 · 65536 + 32768: a u32.
  let light = vec3<i32>((strength * vec3<u32>(bevel.red, bevel.green, bevel.blue) + 32768u) >> vec3<u32>(16u));
  let own = held_straight(x, y);
  let lit = clamp(vec3<i32>(own.xyz) + sign(along) * light, vec3<i32>(0), vec3<i32>(65535));
  held_write(x, y, blend_premultiplied(vec4<u32>(vec3<u32>(lit), own.w)));
}
