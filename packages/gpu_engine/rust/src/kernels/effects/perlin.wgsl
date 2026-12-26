// Gradient noise: a lattice whose corners each hold a slope of their own,
// drawn any way (Perlin, "An Image Synthesizer", SIGGRAPH 1985), and between
// them what those slopes come to, eased from one to the next by
// 6t^5 - 15t^4 + 10t^3 (Perlin, "Improving Noise", 2002). Two sides of it are
// the plane's, and the third is time. What fx Fractal Noise is made of; the
// app's file has why its slopes are not the twelve of 2002.
//
// One is drawn by where its corner stands (drawn.wgsl) where Perlin looks it
// up in a table of 256: the lattice does not come round.
//
// ⛔NO NOISE IS DEFINED HERE — the app makes the words (`core/
// gradient_noise.dart`, which runs the same steps over the one pixel the
// eyedropper reads), and `effects::perlin_holds` holds them to what the sums
// here do. A noise is two of its host's, read through
//   fn perlin_word(at: u32) -> u32
// :
//   0  the moment, in 2^-16ths of a cell of time
//   1  how many of those come round, 65536 where none do: a moment of 32 bits
//      comes round there by itself
// and a lattice thirteen of its table's, read through
//   fn table_word(at: u32) -> u32
// from the one its first is:
//   0…11  the cells a pixel across, a pixel down and the first one lie at,
//         across and then down, each in 2^-32ths of one, its low word first
//   12    how far on in time it is, in 2^-16ths of a cell
//
// 🚨INTEGERS ALONE, so a cloud is the same on any device, whoever draws it.
//
// Needs effects/drawn.wgsl and shared/wide.wgsl.

fn perlin_entry(at: u32) -> Wide {
  return Wide(table_word(at), table_word(at + 1u));
}

// `v` pixels of `each` cells: what is past 2^32 of those comes round.
fn perlin_steps(each: Wide, v: i32) -> Wide {
  let word = bitcast<u32>(v);
  let steps = wide_by_u32(each, word);
  return Wide(steps.x, steps.y - select(0u, each.x, v < 0));
}

// Where along one side of its lattice the pixel at `at` lies.
fn perlin_side(entries: u32, at: vec2<i32>) -> Wide {
  let across = perlin_steps(perlin_entry(entries), at.x);
  let down = perlin_steps(perlin_entry(entries + 2u), at.y);
  return wide_add(wide_add(across, down), perlin_entry(entries + 4u));
}

fn perlin_come_round(cell: u32) -> u32 {
  let round = perlin_word(1u);
  return select(cell, cell - round, cell >= round);
}

// 6t^5 - 15t^4 + 10t^3 of `part` of 65536, each: under one all the way, and
// within eleven of what it is. ⛔Not its powers rounded: their product with
// what is in the brackets would be past a word.
fn perlin_faded(part: vec3<u32>) -> vec3<u32> {
  let square = (part * part) >> vec3<u32>(16u);
  let cube = (square * part) >> vec3<u32>(16u);
  return (cube * (655360u + 6u * square - 15u * part)) >> vec3<u32>(16u);
}

// As much of `value`, under 2^23, as `share` of 65536 is, the nearest whole
// one: in two parts, the whole of it being past a word.
fn perlin_shared(value: vec2<i32>, share: u32) -> vec2<i32> {
  let by = bitcast<i32>(share);
  let low = ((value & vec2<i32>(255)) * by + 32768) >> vec2<u32>(8u);
  return ((value >> vec2<u32>(8u)) * by + low) >> vec2<u32>(8u);
}

fn perlin_between(a: vec2<i32>, b: vec2<i32>, way: u32) -> vec2<i32> {
  return a + perlin_shared(b - a, way);
}

// `way`, or back where the bit `by` of what is `drawn` says so.
fn perlin_turned(way: vec2<i32>, drawn: vec2<u32>, by: u32) -> vec2<i32> {
  return select(way, -way, (drawn & vec2<u32>(by)) != vec2<u32>(0u));
}

// How far two slopes drawn for the corner `node` have risen `far` from it,
// 8192 to one: five quarters of 1 - p^2 across and of 2p - p^2 down, a quarter
// round to within a sixteenth of a circle, to any of the four sides, and of
// 9/16 on in time or back.
fn perlin_corner(node: vec3<u32>, far: vec3<i32>) -> vec2<i32> {
  let drawn = drawn_numbers(node).xy;
  let part = bitcast<vec2<i32>>(drawn >> vec2<u32>(19u));
  let bent = (5 * ((part * part) >> vec2<u32>(13u))) >> vec2<u32>(2u);
  let across = perlin_turned(10240 - bent, drawn, 1u << 16u) * far.x;
  let down = perlin_turned(((5 * part) >> vec2<u32>(1u)) - bent, drawn, 1u << 17u) * far.y;
  let on = perlin_turned(vec2<i32>(5760), drawn, 1u << 18u) * far.z;
  return (across + down + on + 4096) >> vec2<u32>(13u);
}

fn perlin_row(node: vec3<u32>, far: vec3<i32>, way: u32) -> vec2<i32> {
  let next = perlin_corner(node + vec3<u32>(1u, 0u, 0u), far - vec3<i32>(65536, 0, 0));
  return perlin_between(perlin_corner(node, far), next, way);
}

fn perlin_plane(node: vec3<u32>, far: vec3<i32>, way: vec3<u32>) -> vec2<i32> {
  let below = perlin_row(node + vec3<u32>(0u, 1u, 0u), far - vec3<i32>(0, 65536, 0), way.x);
  return perlin_between(perlin_row(node, far, way.x), below, way.y);
}

// The two noises at a place of a lattice, `ahead` on in time, 65536 to one:
// about nothing, a quarter off it, and seldom past a half.
fn perlin_at_place(across: Wide, down: Wide, ahead: u32) -> vec2<i32> {
  let moment = perlin_word(0u) + ahead;
  let now = perlin_come_round(moment >> 16u);
  let part = vec3<u32>(across.x >> 16u, down.x >> 16u, moment & 0xffffu);
  let far = bitcast<vec3<i32>>(part);
  let way = perlin_faded(part);
  let here = perlin_plane(vec3<u32>(across.y, down.y, now), far, way);
  let next = vec3<u32>(across.y, down.y, perlin_come_round(now + 1u));
  return perlin_between(here, perlin_plane(next, far - vec3<i32>(0, 0, 65536), way), way.z);
}

// The two noises of the lattice at `first` in the table, at the pixel `at`.
fn perlin_at(first: u32, at: vec2<i32>) -> vec2<i32> {
  return perlin_at_place(perlin_side(first, at), perlin_side(first + 6u, at), table_word(first + 12u));
}
