// A soft line of two colours over a pixel, by how far it lies from the line:
// fx Beam — or from the outline of an ellipse: fx Ellipse.
//
// A line is what a disc covers that goes along it, as large at each place as
// the line is thick there: a pixel goes by the disc it lies the farthest in,
// or the least far out of, which is as much farther along the line as that
// widens, for how far from it the pixel lies (`lean`). An ellipse is a
// quarter of its outline in as many straight lines, the other three
// quarters' pixels brought over to it; which of them is nearest is found by
// halving, for a quarter of an ellipse turns one way.
//
// A pixel takes as much of it as of it lies in it, its edge softened by the
// app's one softness (soft.wgsl) as wide as the line is thick there; and its
// colour goes from the one inside, in the middle, to the one outside, at the
// edge: the mean of what of the line it covers.
//
// ⛔NO BEAM IS DEFINED HERE — the app makes the words and the table from the
// effect (`core/drawn_beam.dart`, which runs the same steps over the one
// pixel the eyedropper reads), and `effects::beam_words` holds them to what
// the sums here do. Eighteen, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0      how it is laid: over the picture by blend.wgsl's Normal, or by
//          itself (BEAM_ALONE), the picture gone
//   1, 2   its colour inside and outside, R|G<<8|B<<16
//   3      how many lines it has, 1, 2, 4 … 64, and over that 256 where they
//          are but the quarter of an ellipse right of its middle and under it
//   4…7    the paper's left, top, right and bottom, i32s: nothing is laid
//          past it
//   8, 9   the place its lines lie about, across and down, 1024 to the pixel,
//          as i32s
//   10, 11 half how thick a line is where it begins, 1024 to the pixel, and
//          how much more it is after as much of the way, 2^20 to the whole,
//          an i32
//   12     its lean, so, an i32
//   13, 14 how wide its edge is where it begins, 4096 to the pixel, and how
//          much more it is after a 1024th of a pixel, 2^20 to one, an i32
//   15     how wide the edge is that the table tells
//   16, 17 how far from an edge the table begins, 1024 to the pixel, an i32,
//          and how many steps of it a pixel is, 2^24 to one (soft_taken)
// and through
//   fn table_word(at: u32) -> u32
// how much of a pixel an edge takes, by how far in from it that lies, and
// then five words for each line:
//   0, 1   where it begins, from that place, 1024 to the pixel, as i32s
//   2, 3   the way it goes, a step as long as 2^30, as i32s
//   4      how long it is, 1024 to the pixel
//
// A pixel lies at its middle.
//
// Needs shared/wide.wgsl, soft.wgsl and blend/blend.wgsl.

const BEAM_ALONE: u32 = 32u;
const BEAM_PAPER: u32 = 1u;
const BEAM_PARTS: i32 = 1024;
const BEAM_MIRRORED: u32 = 256u;
const BEAM_LINE: u32 = 5u;

fn beam_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// The two words of line `line` from its `at`th on.
fn beam_two(line: u32, at: u32) -> vec2<i32> {
  let first = SOFT_WORDS + BEAM_LINE * line + at;
  return vec2<i32>(bitcast<i32>(table_word(first)), bitcast<i32>(table_word(first + 1u)));
}

fn beam_dot(a: vec2<i32>, b: vec2<i32>) -> Wide {
  return wide_add(wide_mul_i32(a.x, b.x), wide_mul_i32(a.y, b.y));
}

// a · b / 2^k, to the nearest.
fn beam_part(a: i32, b: i32, k: u32) -> i32 {
  return bitcast<i32>(wide_round(wide_mul_i32(a, b), k).x);
}

// How far the pixel `off` the place lies from the middle of the disc it goes
// by, and how far along its line that is.
fn beam_nearest(off: vec2<i32>) -> vec2<i32> {
  var line = 0u;
  for (var step = (law_word(3u) & 255u) >> 1u; step > 0u; step >>= 1u) {
    let next = line + step;
    let behind = wide_negative(beam_dot(off - beam_two(next, 0u), beam_two(next, 2u)));
    line = select(next, line, behind);
  }
  let past = off - beam_two(line, 0u);
  let way = beam_two(line, 2u);
  let on = bitcast<i32>(wide_round(beam_dot(past, way), 30u).x);
  let out = abs(bitcast<i32>(wide_round(beam_dot(past, vec2<i32>(-way.y, way.x)), 30u).x));
  let place = clamp(on + beam_part(out, beam_word(12u), 20u), 0, beam_two(line, 3u).y);
  let from_it = vec2<i32>(on - place, out);
  return vec2<i32>(i32(wide_isqrt(beam_dot(from_it, from_it))), place);
}

// How much of a pixel lies in from an edge `far` past it, which is `times` of
// 1024 as narrow as the table's.
fn beam_past(far: i32, times: u32) -> u32 {
  let begins = beam_word(16u);
  let reach = u32(-begins);
  let told = wide_shr(wide_mul_u32(u32(abs(far)), times), 10u);
  let held = i32(select(min(told.x, reach), reach, told.y != 0u));
  return soft_taken(0u, select(held, -held, far < 0) - begins, law_word(17u));
}

// How far on the way from its colour inside to the one outside, of 65535, a
// pixel is that lies `far` from the middle of a line half as thick as `half`:
// the mean of how far from there what it covers of it lies.
fn beam_out(far: i32, half: i32) -> u32 {
  let pixel = BEAM_PARTS / 2;
  let from_here = clamp(far - pixel, -half, half);
  let to_there = min(far + pixel, half);
  // Over the middle it covers some of either side, and under a pixel of each.
  let sides = vec2<u32>(vec2<i32>(-from_here, to_there));
  let over = (sides.x * sides.x + sides.y * sides.y) / max(2u * (sides.x + sides.y), 1u);
  let mean = select(over, u32(from_here + to_there) >> 1u, from_here >= 0);
  return min((mean * (0xffffffffu / u32(max(half, 1)))) >> 16u, W_ONE);
}

// The straight pixel of it `off` the place.
fn beam_shown(off: vec2<i32>) -> vec4<u32> {
  let near = beam_nearest(off);
  let half = beam_word(10u) + beam_part(near.y, beam_word(11u), 20u);
  let wide = u32(beam_word(13u) + beam_part(near.y, beam_word(14u), 20u));
  let times = (law_word(15u) << 10u) / wide;
  let taken = beam_past(half - near.x, times) - beam_past(-half - near.x, times);
  let inside = blend_unpack8(law_word(1u));
  let shown = blend_toward4(inside, blend_unpack8(law_word(2u)), beam_out(near.x, half));
  return vec4<u32>(shown.xyz, taken);
}

// The pixel at `at`, straight, with the beam over it, as it is put.
fn beam_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let alone = law_word(0u) == BEAM_ALONE;
  if (!on_the_paper(BEAM_PAPER, at)) {
    return blend_premultiplied(select(pixel, vec4<u32>(0u), alone));
  }
  let way = at * BEAM_PARTS + BEAM_PARTS / 2 - vec2<i32>(beam_word(8u), beam_word(9u));
  let shown = beam_shown(select(way, abs(way), (law_word(3u) & BEAM_MIRRORED) != 0u));
  if (alone) {
    return blend_premultiplied(shown);
  }
  return blend_premultiplied(blend_composite(BLEND_NORMAL, shown, pixel));
}
