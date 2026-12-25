// A picture under a matte: its own colours as opaque as what the op before
// put (put.wgsl) lies between two levels — clear at the lower and under it,
// opaque at the higher and over it, and as far along between —, or that much
// of as opaque as they are. The picture is the source: what the effect was
// handed.
//
// fx Simple Choker's is its picture's own alpha blurred, and stands for it —
// After Effects' own (🔬AE 2027, twenty-five chokes from -100 to 100,
// 2026-12-23, card levels-shadow-and-choker-join-the-fx-list; `SimpleChoke`
// in simple_choke.dart has how far it is blurred and which levels). A
// feathered wipe's is what it leaves, blurred (wipe.wgsl), and cuts it.
//
// A pixel keeps the colour it has. A clear one has none, so where a matte
// that stands for the picture's alpha grows past what is drawn, the colour
// is the other picture's there: of a blur, what lies about it, by how much
// of each it reads. ↩️Black, After Effects' own, till 2026-12-26 (card
// effects-made-our-own-way): a line spread by it had a black rim.
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl and put.wgsl.

struct Matte {
  // The lower level, of 255.
  low: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  // And the higher.
  high: u32,
  // Whether it cuts the picture's own alpha (1), or stands for it (0).
  cuts: u32,
}

@group(0) @binding(3) var<uniform> matte: Matte;

@compute @workgroup_size(8, 8)
fn matte_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(matte.from_x, matte.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let low = matte.low * 257u;
  let way = matte.high * 257u - low;
  let put = put_read(x, y, matte.put_tiles);
  let past = clamp(put.w, low, low + way) - low;
  let own = held_straight(x, y);
  // At most 65535 · 65535 + 32767: a u32.
  let shown = (past * W_ONE + way / 2u) / way;
  let alpha = select(shown, blend_mul(own.w, shown), matte.cuts != 0u);
  let colour = select(held_apart(put).xyz, own.xyz, own.w > 0u);
  held_write(x, y, vec4<u32>(
    blend_mul(colour.x, alpha),
    blend_mul(colour.y, alpha),
    blend_mul(colour.z, alpha),
    alpha,
  ));
}
