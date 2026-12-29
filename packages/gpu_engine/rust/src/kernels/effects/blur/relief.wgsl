// fx Emboss and Color Emboss: a middle grey, or the picture's own colour, lit
// as a surface that stands as high as the picture does (height.wgsl), softened
// so that an edge is a slope. The surface is turned by its slope as Blinn has
// it ("Simulation of wrinkled surfaces", 1978) and is as bright as it faces
// the light squarely (Lambert's cosine law) — as an SVG's feDiffuseLighting
// lights a picture's alpha (W3C, Filter Effects).
//
// The light stands thirty degrees high, whose sine is a half: what lies flat
// is lit by half of all there is, and is as it was; what faces the light
// squarely is twice as bright; what is turned from it by thirty degrees or
// more is black. It is the tone itself that is lit so, not its light, as a
// relief map's shades are drawn: a slope towards the light is then about as
// much brighter as one away from it is darker.
//
// ↩️Till 2026-12-28 it was lit by the difference, colour by colour, of the
// two pixels so far towards the light and away from it, so many times over:
// what After Effects 2027's had been seen to do, how many times said by no
// source, and two outlines where the two lay farther apart than a line is
// wide (🗣️유저 12-28: every such effect set up anew — card
// effects-made-our-own-way-Q1).
//
// What the op before put (put.wgsl) is that height softened, and the picture
// the source (held_read): its alpha is kept, and what is clear stays so.
//
// ⛔NO SLOPE IS DEFINED HERE — the app makes the words (`PaintedRelief`).
//
// Needs shared/tile.wgsl, shared/isqrt.wgsl, blend/blend.wgsl, held.wgsl and
// put.wgsl.

struct Relief {
  // How much what is put rises between a pixel's two neighbours where the
  // surface is as steep as forty-five degrees: one at the least.
  steep: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  // How far the light comes from across and down, where from as high as
  // RELIEF_UP: 4096 all together.
  across: i32,
  down: i32,
  // Whether it is the picture's own colour that is lit.
  own: u32,
  // The paper's, on which the edge of it stands in for what lies past it.
  left: i32,
  top: i32,
  right: i32,
  bottom: i32,
}

@group(0) @binding(3) var<uniform> relief: Relief;

const RELIEF_UP: i32 = 2048;

// How high what was put stands at (x, y) — its own height, or the one the
// paper's edge holds.
fn relief_height(x: i32, y: i32, on_paper: bool) -> i32 {
  if (held_tile_word(x, y) < 0) {
    return 0;
  }
  let put = put_read(x, y, relief.put_tiles);
  return i32(select(put.x, put.y, on_paper));
}

// How squarely the surface at (x, y) faces the light, 65536 where it does.
fn relief_faces(x: i32, y: i32) -> u32 {
  let on_paper = (x >= relief.left) & (x < relief.right) & (y >= relief.top) & (y < relief.bottom);
  let rises = vec2<i32>(
    relief_height(x + 1, y, on_paper) - relief_height(x - 1, y, on_paper),
    relief_height(x, y + 1, on_paper) - relief_height(x, y - 1, on_paper),
  );
  // The way the surface faces, each part of it brought under 2^15.
  let far = max(u32(max(abs(rises.x), abs(rises.y))), relief.steep);
  let down = max(firstLeadingBit(far), 14u) - 14u;
  let up = i32(relief.steep >> down);
  let slope = rises >> vec2<u32>(down);
  let long = isqrt_round(u32(up * up) + u32(slope.x * slope.x) + u32(slope.y * slope.y));
  // At most `long` times 4096, the light's own length: under 2^28.
  let towards = max(up * RELIEF_UP - slope.x * relief.across - slope.y * relief.down, 0);
  return min((u32(towards) * 16u + long / 2u) / long, 65536u);
}

@compute @workgroup_size(8, 8)
fn relief_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(relief.from_x, relief.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let own = held_straight(x, y);
  let surface = select(vec3<u32>(32768u), own.xyz, relief.own == 1u);
  // At most 65535 · 65536 + 16384: a u32.
  let lit = min((surface * relief_faces(x, y) + 16384u) >> vec3<u32>(15u), vec3<u32>(65535u));
  held_write(x, y, blend_premultiplied(vec4<u32>(lit, own.w)));
}
