// Moves each pixel by what the input holds: its own pixel's red and green,
// each taken -4 to 4, lead across and down to another, and that one's to
// the pixel shown — where each read lies hangs on what the one before it
// read.
fn moved(place: vec2<i32>) -> vec2<i32> {
  let word = anicel_in(place.x, place.y);
  return place + vec2<i32>(i32(word & 0xffu) % 9 - 4, i32((word >> 8u) & 0xffu) % 9 - 4);
}

@compute @workgroup_size(16, 4)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let shown = moved(moved(anicel_here()));
  anicel_out(anicel_in(shown.x, shown.y));
}

fn anicel_reach() -> u32 {
  return 8u;
}
