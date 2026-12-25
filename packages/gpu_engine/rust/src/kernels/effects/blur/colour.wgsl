// A law of one pixel's colour over a chain's picture, wherever it stands —
// a matrix where it meets a blur (I-226 ①, 🗣️유저 2026-12-16 「공통
// 바닥부터」 — fx 사이 16bit 이상). `law_at` is the law's: it makes of a
// pixel, straight on the 16-bit scale (held_straight), and of where it lies
// — and, where it reads any, of the ones round it (round.wgsl) —, what is
// put there, premultiplied — no byte rounded between it and a blur. It is
// stored as a blur stores it (held_write).
//
// ⛔NO LAW IS NAMED HERE: its kernel's file has it, and colour.rs's
// `KERNELS` writes `law_at` from it. Needs that, and held.wgsl before it.

// The law's words, all but its table's. A law that shows what is
// clear has the paper's left, top, right and bottom among them as i32s — the
// tables these alone, a shift after its own four.
@group(0) @binding(3) var<uniform> colour_words: array<vec4<u32>, 5>;
// The channels' tables, a light's, or a move's.
@group(0) @binding(4) var<storage, read> colour_table: array<u32>;

fn law_word(at: u32) -> u32 {
  return colour_words[at / 4u][at % 4u];
}

fn matrix_word(at: u32) -> u32 {
  return law_word(at);
}

fn table_word(at: u32) -> u32 {
  return colour_table[at];
}

// Whether `at` is on the paper the words from the `fours`th four on tell of.
fn on_the_paper(fours: u32, at: vec2<i32>) -> bool {
  let paper = vec4<i32>(colour_words[fours]);
  return all(at >= paper.xy) & all(at < paper.zw);
}

// What the picture casts at `at`: one colour, fallen some whole pixels from
// it, where it is opaque and as opaque as a share of that (`effects::
// cast_words`) — fx Drop Shadow's, for its Gaussian to blur.
fn cast_at(at: vec2<i32>) -> vec4<u32> {
  let words = colour_words[0];
  let caster = at - vec2<i32>(words.zw);
  var alpha = 0u;
  if (held_tile_word(caster.x, caster.y) >= 0) {
    alpha = held_read(caster.x, caster.y).w;
  }
  return vec4<u32>(blend_unpack8(words.x).xyz, blend_mul(alpha, words.y));
}

// A pixel that is `shown` straight, as it is put.
fn law_laid(shown: vec4<u32>) -> vec4<u32> {
  return vec4<u32>(
    blend_mul(shown.x, shown.w),
    blend_mul(shown.y, shown.w),
    blend_mul(shown.z, shown.w),
    shown.w,
  );
}

@compute @workgroup_size(8, 8)
fn colour_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let id = held_id(here);
  if (id.x >= held.grid_columns * TILE_SIDE || id.y >= held.grid_rows * TILE_SIDE) {
    return;
  }
  let at = vec2<i32>(held.grid_x0 + i32(id.x), held.grid_y0 + i32(id.y));
  held_write(at.x, at.y, law_at(at));
}
