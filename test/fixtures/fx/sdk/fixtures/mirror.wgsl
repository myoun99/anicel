// Shows the input mirrored across the column at canvas x value 0, a whole
// number: a pixel reads twice as far from itself as it lies from there.
@compute @workgroup_size(8, 8)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  anicel_out(anicel_in(2 * anicel_value(0, 0) - here.x, here.y));
}

fn anicel_reach() -> u32 {
  return 0u;
}
