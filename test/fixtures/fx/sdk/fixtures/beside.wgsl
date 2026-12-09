// Left of canvas x value 0, the layer value 1 names, value 2 pixels to
// the right; the input's own pixel elsewhere — a run that reads one of
// its layers far, on one side alone. Each value is a whole number.
@compute @workgroup_size(8, 8)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  if (here.x < anicel_value(0, 0)) {
    anicel_out(anicel_row(anicel_value(1, 0), here.x + anicel_value(2, 0), here.y));
  } else {
    anicel_out(anicel_in(here.x, here.y));
  }
}

fn anicel_reach() -> u32 {
  return 0u;
}
