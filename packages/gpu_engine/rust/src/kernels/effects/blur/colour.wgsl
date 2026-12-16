// A chain's colour matrix where a blur hands it a plane or it hands one to
// a blur (I-226 ①, 🗣️유저 2026-12-16 「공통 바닥부터」 — fx 사이 16bit
// 이상): matrix.wgsl's matrix_16 over each pixel straight on the 16-bit
// scale, no byte rounded between it and the blur. A stored word is read as
// the walk reads a row's (composite.wgsl's row_shown) — its bytes widened,
// straight; a plane's pixel over its own alpha, which gives back the very
// pixel premultiplied again. What it puts is premultiplied and stored as a
// blur stores it (held_write).
//
// Needs matrix.wgsl and held.wgsl before it.

@group(0) @binding(3) var<uniform> colour_matrix: array<vec4<u32>, 5>;

fn matrix_word(at: u32) -> u32 {
  return colour_matrix[at / 4u][at % 4u];
}

// The source's pixel (x, y), straight on the 16-bit scale.
fn colour_straight(x: i32, y: i32) -> vec4<u32> {
  if (held.source_tiles == 1u) {
    return blend_unpack8(pixels_in[held_tile_word(x, y)]);
  }
  let pixel = held_read(x, y);
  // A clear pixel holds no colour in a plane, so what this gives it is
  // what it is (mutant m13, 12-16: no value tells the two apart) — and no
  // division by no alpha below.
  if (pixel.w == 0u) {
    return vec4<u32>(0u);
  }
  return vec4<u32>(
    blend_over_alpha(pixel.x * 65535u, pixel.w),
    blend_over_alpha(pixel.y * 65535u, pixel.w),
    blend_over_alpha(pixel.z * 65535u, pixel.w),
    pixel.w,
  );
}

@compute @workgroup_size(8, 8)
fn colour_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= held.grid_columns * TILE_SIDE || id.y >= held.grid_rows * TILE_SIDE) {
    return;
  }
  let x = held.grid_x0 + i32(id.x);
  let y = held.grid_y0 + i32(id.y);
  let shown = matrix_16(0u, colour_straight(x, y));
  held_write(x, y, vec4<u32>(
    blend_mul(shown.x, shown.w),
    blend_mul(shown.y, shown.w),
    blend_mul(shown.z, shown.w),
    shown.w,
  ));
}
