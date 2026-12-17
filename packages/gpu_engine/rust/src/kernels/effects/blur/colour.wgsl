// A chain's colour matrix where a blur hands it a plane or it hands one to
// a blur (I-226 ①, 🗣️유저 2026-12-16 「공통 바닥부터」 — fx 사이 16bit
// 이상): matrix.wgsl's matrix_16 over each pixel straight on the 16-bit
// scale (held_straight), no byte rounded between it and the blur. What it
// puts is premultiplied and stored as a blur stores it (held_write).
//
// Needs matrix.wgsl and held.wgsl before it.

@group(0) @binding(3) var<uniform> colour_matrix: array<vec4<u32>, 5>;

fn matrix_word(at: u32) -> u32 {
  return colour_matrix[at / 4u][at % 4u];
}

@compute @workgroup_size(8, 8)
fn colour_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= held.grid_columns * TILE_SIDE || id.y >= held.grid_rows * TILE_SIDE) {
    return;
  }
  let x = held.grid_x0 + i32(id.x);
  let y = held.grid_y0 + i32(id.y);
  let shown = matrix_16(0u, held_straight(x, y));
  held_write(x, y, vec4<u32>(
    blend_mul(shown.x, shown.w),
    blend_mul(shown.y, shown.w),
    blend_mul(shown.z, shown.w),
    shown.w,
  ));
}
