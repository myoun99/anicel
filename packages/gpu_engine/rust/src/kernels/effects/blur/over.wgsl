// The picture over what the op before put (put.wgsl): fx Drop Shadow's, over
// the shadow it casts — one laid over another as Porter and Duff have it
// ("Compositing digital images", 1984). The picture is the source: what the
// shadow's own op was handed.
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl and put.wgsl.

struct Over {
  // None of its own.
  nothing: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
}

@group(0) @binding(3) var<uniform> over: Over;

@compute @workgroup_size(8, 8)
fn over_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(over.from_x, over.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  held_write(x, y, put_under(held_read(x, y), put_read(x, y, over.put_tiles)));
}
