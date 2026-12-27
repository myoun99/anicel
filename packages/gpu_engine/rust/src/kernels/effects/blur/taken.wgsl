// Some of a picture's colours taken of what the op before made of it
// (put.wgsl), the others and its alpha as they were: fx Channel Blur, a
// colour blurred at a time. The picture is the source: what that op was
// handed. A colour is told over the blurred one's own alpha, so what is
// clear counts for nothing in it: along an edge of the ink it is the ink's,
// not darker (Knutsson and Westin's normalized convolution, 1993).
//
// ↩️Channel Blur was held to what After Effects 2027 blurs (2026-12-24), each
// radius by a blur measured there, till 2026-12-26 (card effects-made-our-
// own-way): it goes by the app's own Gaussian since.
//
// Past a rectangle nothing is left: the paper, where the blur keeps to it.
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl and put.wgsl.

struct Taken {
  // The colours taken, a bit each: red's 1, green's 2, blue's 4.
  colours: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  // The rectangle, [left, top, right, bottom).
  left: i32,
  top: i32,
  right: i32,
  bottom: i32,
}

@group(0) @binding(3) var<uniform> taken: Taken;

@compute @workgroup_size(8, 8)
fn taken_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(taken.from_x, taken.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let own = held_read(x, y);
  let put = put_straight(x, y, taken.put_tiles, held_apart(own));
  let told = blend_premultiplied(vec4<u32>(put.xyz, own.w)).xyz;
  let of_it = (vec3<u32>(taken.colours) & vec3<u32>(1u, 2u, 4u)) != vec3<u32>(0u);
  let colours = select(own.xyz, told, of_it);
  let inside = (x >= taken.left) & (x < taken.right) & (y >= taken.top) & (y < taken.bottom);
  held_write(x, y, select(vec4<u32>(0u), vec4<u32>(colours, own.w), inside));
}
