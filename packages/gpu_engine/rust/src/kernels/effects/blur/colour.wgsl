// A chain's colour matrix where a blur hands it a plane or it hands one to
// a blur (I-226 ①, 🗣️유저 2026-12-16 「공통 바닥부터」 — fx 사이 16bit
// 이상), and its colour changes, its tables, its gradients, its grain and a
// glow's bright part wherever they stand: matrix.wgsl's matrix_16,
// change.wgsl's change_16, bright.wgsl's bright_16, tables.wgsl's tables_16,
// gradient.wgsl's gradient_16 or noise.wgsl's noise_16 over each pixel
// straight on the 16-bit scale (held_straight), no byte rounded between it
// and the blur — or one colour, as opaque as a pixel away is (cast_run).
// What it puts is premultiplied and stored as a blur stores it
// (held_write).
//
// Needs matrix.wgsl, change.wgsl, bright.wgsl, tables.wgsl, gradient.wgsl,
// noise.wgsl and held.wgsl before it.

// The words of a matrix, a change, a threshold, a gradient, a grain or a
// cast — or, of tables, the paper's left, top, right and bottom as i32s.
@group(0) @binding(3) var<uniform> colour_words: array<vec4<u32>, 5>;
@group(0) @binding(4) var<storage, read> colour_tables: array<u32>;

fn matrix_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn change_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn bright_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn gradient_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn noise_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn table_word(at: u32) -> u32 {
  return colour_tables[at];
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

@compute @workgroup_size(8, 8)
fn tables_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (colour_past_the_grid(id)) {
    return;
  }
  let at = colour_at(id);
  let paper = vec4<i32>(colour_words[0]);
  let on_paper = all(at >= paper.xy) && all(at < paper.zw);
  colour_put(at, tables_16(held_straight(at.x, at.y), on_paper));
}

@compute @workgroup_size(8, 8)
fn gradient_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (colour_past_the_grid(id)) {
    return;
  }
  let at = colour_at(id);
  colour_put(at, gradient_16(held_straight(at.x, at.y), at));
}

@compute @workgroup_size(8, 8)
fn noise_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (colour_past_the_grid(id)) {
    return;
  }
  let at = colour_at(id);
  colour_put(at, noise_16(held_straight(at.x, at.y), at));
}

// What the picture casts: one colour, fallen some whole pixels from it,
// where it is opaque and as opaque as a share of that (`effects::
// cast_words`) — fx Drop Shadow's, for its Gaussian to blur.
@compute @workgroup_size(8, 8)
fn cast_run(@builtin(global_invocation_id) id: vec3<u32>) {
  if (colour_past_the_grid(id)) {
    return;
  }
  let at = colour_at(id);
  let words = colour_words[0];
  let caster = at - vec2<i32>(words.zw);
  var alpha = 0u;
  if (held_tile_word(caster.x, caster.y) >= 0) {
    alpha = held_read(caster.x, caster.y).w;
  }
  colour_put(at, vec4<u32>(blend_unpack8(words.x).xyz, blend_mul(alpha, words.y)));
}
