// fx Twirl, Spherize and Bulge (colour.rs): each pixel read from another
// place — how far it lies from a centre says how far from it, and how much
// turned round it —, between the four it falls between, premultiplied, and
// nothing where nothing lies. After Effects' own places to 0.09 of a pixel
// at the rms (검증 2026-12-23, on what-moves-the-pixels-joins-the-fx-list).
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words and the table from it
// (`MovedAbout`), and `effects::moved_words` holds them to what the sums here
// do. The words, i32s all:
//   0, 1  the centre, across and down, 1024 to the pixel: a pixel lies at
//         its top left corner
//   2, 3  how many of the table's steps a pixel goes, across and down, 65536
//         to the step
//   4…7   the pixels that move: their left, top, right and bottom. Every
//         other is as it was
//   8     how far past those a pixel that moves is read from (`Colour::reads`)
// The table: at each of its 2048 steps out from the centre, and where the
// last one ends, how many times its own way from the centre a pixel is read
// from, 2^24 at once — along that way, and along it a quarter turned
// clockwise.
//
// Needs shared/wide.wgsl and round.wgsl before it.

const MOVED_STEPS: u32 = 2048u;

fn moved_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// How far along the table `far` — a pixel's way from the centre, across or
// down, 1024 to the pixel — goes at `each` step's worth: 65536 to the step,
// under 2^28 (effects::moved_words).
fn moved_steps(far: i32, each: i32) -> i32 {
  return bitcast<i32>(wide_shr(wide_mul_i32(far, each), 10u).x);
}

// What the table says `on` — of 65536 — of the way from `step` to the next.
fn moved_times(step: u32, on: u32) -> vec2<i32> {
  let here = vec2<u32>(table_word(2u * step), table_word(2u * step + 1u));
  let next = vec2<u32>(table_word(2u * step + 2u), table_word(2u * step + 3u));
  let first = bitcast<vec2<i32>>(here);
  let apart = bitcast<vec2<i32>>(next) - first;
  return first + vec2<i32>(
    bitcast<i32>(wide_round(wide_mul_i32(apart.x, i32(on)), 16u).x),
    bitcast<i32>(wide_round(wide_mul_i32(apart.y, i32(on)), 16u).x),
  );
}

// a · x + b · y, the times 2^24 at once: under 2^31 whole
// (effects::moved_words).
fn moved_sum(a: i32, x: i32, b: i32, y: i32) -> i32 {
  return bitcast<i32>(wide_round(wide_add(wide_mul_i32(a, x), wide_mul_i32(b, y)), 24u).x);
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn moved_at(at: vec2<i32>) -> vec4<u32> {
  let first = vec2<i32>(moved_word(4u), moved_word(5u));
  let end = vec2<i32>(moved_word(6u), moved_word(7u));
  if (any(at < first) || any(at >= end)) {
    return round_read(at);
  }
  let centre = vec2<i32>(moved_word(0u), moved_word(1u));
  let way = at * ROUND_PARTS - centre;
  let across = moved_steps(way.x, moved_word(2u));
  let down = moved_steps(way.y, moved_word(3u));
  let out = wide_isqrt(wide_add(wide_mul_i32(across, across), wide_mul_i32(down, down)));
  if (out >= MOVED_STEPS << 16u) {
    return round_read(at);
  }
  let times = moved_times(out >> 16u, out & 65535u);
  let to = vec2<i32>(
    moved_sum(way.x, times.x, -way.y, times.y),
    moved_sum(way.y, times.x, way.x, times.y),
  );
  return round_between(centre + to);
}
