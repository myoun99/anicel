// A box blur whose radius is value 0, a number in Q.16 canvas pixels, each
// channel on its own and rounded half up.

// The radius in output pixels: times the canvas's scale (Q.16), as Shadow
// moves by, in whole pixels cut down, at most 64. The value is held to 64
// canvas pixels first, so the product fits an i32 at any scale below 512.
fn radius() -> i32 {
  let canvas = clamp(anicel_value(0, 0), 0, 64 << 16u);
  return min(((canvas >> 8u) * (anicel_scale() >> 8u)) >> 16u, 64);
}

@compute @workgroup_size(16, 16)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  let r = radius();
  var sum = vec4<u32>(0u);
  for (var dy = -r; dy <= r; dy++) {
    for (var dx = -r; dx <= r; dx++) {
      sum += unpack4xU8(anicel_in(here.x + dx, here.y + dy));
    }
  }
  let n = u32((2 * r + 1) * (2 * r + 1));
  anicel_out(pack4xU8((sum + vec4<u32>(n / 2u)) / n));
}

fn anicel_reach() -> u32 {
  return u32(radius());
}

// What a pixel spends at the most: a row for each turn of the outer loop,
// and in it a pixel for each of the inner. `anicel-fx check` says what a
// turn of each spends; this says twice that, as a pixel that spends more
// than it says is cut.
fn anicel_spends() -> u32 {
  let side = u32(2 * radius() + 1);
  return side * (30u + side * 250u);
}
