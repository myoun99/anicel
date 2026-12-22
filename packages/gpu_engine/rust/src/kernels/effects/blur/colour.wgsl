// A chain's colour matrix where a blur hands it a plane or it hands one to
// a blur (I-226 ①, 🗣️유저 2026-12-16 「공통 바닥부터」 — fx 사이 16bit
// 이상), and its colour changes and a glow's bright part wherever they
// stand: matrix.wgsl's matrix_16, change.wgsl's change_16 or bright.wgsl's
// bright_16 over each pixel straight on the 16-bit scale (held_straight),
// no byte rounded between it and the blur. What it puts is premultiplied
// and stored as a blur stores it (held_write).
//
// Needs matrix.wgsl, change.wgsl, bright.wgsl and held.wgsl before it.

@group(0) @binding(3) var<uniform> colour_words: array<vec4<u32>, 5>;

fn matrix_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn change_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn bright_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn colour_past_the_grid(id: vec3<u32>) -> bool {
  return id.x >= held.grid_columns * TILE_SIDE || id.y >= held.grid_rows * TILE_SIDE;
}

fn colour_at(id: vec3<u32>) -> vec2<i32> {
  return vec2<i32>(held.grid_x0 + i32(id.x), held.grid_y0 + i32(id.y));
}

fn colour_put(at: vec2<i32>, shown: vec4<u32>) {
  held_write(at.x, at.y, vec4<u32>(
    blend_mul(shown.x, shown.w),
    blend_mul(shown.y, shown.w),
    blend_mul(shown.z, shown.w),
    shown.w,
  ));
}

@compute @workgroup_size(8, 8)
fn matrix_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (colour_past_the_grid(id)) {
    return;
  }
  let at = colour_at(id);
  colour_put(at, matrix_16(0u, held_straight(at.x, at.y)));
}

@compute @workgroup_size(8, 8)
fn change_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (colour_past_the_grid(id)) {
    return;
  }
  let at = colour_at(id);
  colour_put(at, change_16(held_straight(at.x, at.y)));
}

@compute @workgroup_size(8, 8)
fn bright_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (colour_past_the_grid(id)) {
    return;
  }
  let at = colour_at(id);
  colour_put(at, bright_16(held_straight(at.x, at.y)));
}
