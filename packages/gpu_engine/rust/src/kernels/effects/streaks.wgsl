// Lines over a pixel by where on the paper it lies, one of one colour in each
// of so many places: fx Focus Lines', round a middle, each from a point near
// an ellipse outward, and fx Speed Lines', along one way, pointed at either
// end.
//
// ⛔NO LINE IS DEFINED HERE — the app makes the words from the effect
// (`core/speed_lines.dart`, which has what each says and runs the same steps
// over the one pixel the eyedropper reads), and `effects::streaks_words`
// holds them to what the sums here do. They are nineteen, its host reading
// them through
//   fn law_word(at: u32) -> u32
// :
//   0        round a middle (0) or along one way (1)
//   1…7      inked.wgsl's
//   8, 9     the moment's (perlin.wgsl's)
//   10       how wide half a line is where it is widest, 65536 to the place
//            it has
//   11       how much each is left to chance, 65536 to all of it
//   12       how far a line goes from its point to that width: round a middle,
//            65536 to the ellipse's own size; along a way, to half a line
// and round a middle
//   13, 14   that, across and down, 1024 to the pixel, as i32s
//   15, 16   how much a 1024th of a pixel is across and down of the ellipse's
//            half, 2^32 to all of it
//   17, 18   how many lines go round, and how wide the place of one is, 2^28
//            to as far as it lies from the middle
// or along a way
//   13       how many 1024ths of a pixel lie between two lines
//   14       how much of a place along them a pixel is, 2^19 to all of it
// Its table, through
//   fn table_word(at: u32) -> u32
// , is a lattice's thirteen (perlin.wgsl): along the lines and across them.
// Round a middle its sixth, where that begins, is what those are drawn by.
//
// ★Lines nearer each other than a pixel take of one what they come to
// between them: a place is never less wide than that is (`streaks_round`).
// ★A line's end is cut as its sides are: the pixel it goes through is taken as
// far as that (`streaks_ahead`), so that one cut off straight is no stair, and
// two that touch there are one line.
//
// Needs shared/wide.wgsl, effects/drawn.wgsl, effects/perlin.wgsl,
// effects/wandered.wgsl and effects/inked.wgsl.

const STREAKS_ROUND: u32 = 0u;
const STREAKS_PARTS: i32 = 1024;

fn perlin_word(at: u32) -> u32 {
  return law_word(8u + at);
}

// As much of `most` as chance has a line lose, by one of its numbers.
fn streaks_chance(number: i32, most: i32) -> i32 {
  return perlin_shared(perlin_shared(number + 32768, bitcast<u32>(most)), law_word(11u));
}

// How wide half a line is, 65536 to its place, in a pixel whose middle lies
// `past` its point, one being so long as `pixel`: it goes to that evenly over
// `over`, and is what it is in the middle of the part it is in.
fn streaks_half(number: i32, past: i32, over: u32, pixel: i32) -> u32 {
  let most = bitcast<i32>(law_word(10u));
  let mean = max(past, (past + (pixel >> 1u)) >> 1u);
  let there = min(bitcast<u32>(max(mean, 0)), over);
  let grown = ((there << 13u) / over) << 3u;
  return bitcast<u32>(perlin_shared(most - streaks_chance(number, most), grown));
}

// How much of a pixel, of 1024, lies past a line's end, `past` it being the
// pixel's middle: one is so long as `pixel`.
fn streaks_ahead(past: i32, pixel: i32) -> i32 {
  let taken = STREAKS_PARTS / 2 + clamp(past, -pixel, pixel) * STREAKS_PARTS / pixel;
  return clamp(taken, 0, STREAKS_PARTS);
}

// How much of it a line takes that is half as wide as `half`, its middle `off`
// from the pixel's, both 65536 to a place that is `place` wide, `ahead` of the
// pixel being past its end.
fn streaks_covered(half: u32, off: u32, place: u32, ahead: i32) -> i32 {
  let wide = bitcast<i32>(wide_shr(wide_mul_u32(half, place), 16u).x);
  let far = bitcast<i32>(wide_shr(wide_mul_u32(off, place), 16u).x);
  let to = min(wide, far + STREAKS_PARTS / 2);
  let from_side = max(-wide, far - STREAKS_PARTS / 2);
  return (max(to - from_side, 0) * ahead + STREAKS_PARTS / 2) >> 10u;
}

// Which way that lies from the middle, 2^32 to a turn, clockwise from the
// right: evenly to a hundredth, by z (1/8 + 0.0435 (1 - z)) in an eighth of
// one (Rajan et al., "Efficient Approximations for the Arctangent Function",
// 2006).
fn streaks_turn(way: vec2<i32>) -> u32 {
  let side = bitcast<vec2<u32>>(abs(way));
  let most = max(side.x, side.y);
  let over = 12u - min(countLeadingZeros(most), 12u);
  // 2^24 to all of it, in two parts: by 2^16 alone an edge ten thousand pixels
  // out stood a third of one off, and more or less so from pixel to pixel.
  let whole = max(most >> over, 1u);
  let some = (min(side.x, side.y) >> over) << 12u;
  let z = ((some / whole) << 12u) + ((some % whole) << 12u) / whole;
  let steep = 16777216u + wide_shr(wide_mul_u32(16777216u - z, 5831680u), 24u).x;
  let eighth = wide_shr(wide_mul_u32(z, steep), 19u).x;
  let quarter = select(eighth, (1u << 30u) - eighth, side.y > side.x);
  let half = select(quarter, (1u << 31u) - quarter, way.x < 0);
  return select(half, 0u - half, way.y < 0);
}

fn streaks_square(v: i32) -> Wide {
  return wide_mul_i32(v, v);
}

// How much of the pixel `at` the lines round a middle take, of 1024.
fn streaks_round(at: vec2<i32>) -> i32 {
  let way = at * STREAKS_PARTS + STREAKS_PARTS / 2 - bitcast<vec2<i32>>(vec2<u32>(law_word(13u), law_word(14u)));
  let far = wide_isqrt(wide_add(streaks_square(way.x), streaks_square(way.y)));
  let own = vec2<i32>(
    bitcast<i32>(wide_shr(wide_mul_i32(way.x, bitcast<i32>(law_word(15u))), 16u).x),
    bitcast<i32>(wide_shr(wide_mul_i32(way.y, bitcast<i32>(law_word(16u))), 16u).x),
  );
  // 65536 on the ellipse.
  let out = bitcast<i32>(min(wide_isqrt(wide_add(streaks_square(own.x), streaks_square(own.y))), 1u << 30u));
  let count = law_word(17u);
  let along = wide_mul_u32(streaks_turn(way), count);
  let part = bitcast<i32>(along.x >> 16u);
  // How much farther out the next pixel is, the way this one lies: `out` over
  // how far it is, in one word.
  let near = out < 2097152;
  let pixel = select(out / max(bitcast<i32>(far >> 10u), 1), (out << 10u) / max(bitcast<i32>(far), 1), near);
  let place = max(wide_shr(wide_mul_u32(far, law_word(18u)), 28u).x, u32(STREAKS_PARTS));
  var taken = 0;
  for (var beside = -1; beside <= 1; beside = beside + 1) {
    let line = (along.y + count + bitcast<u32>(beside)) % count;
    let own_numbers = wandered(vec2<u32>(line, table_word(5u))).one;
    let off = abs(beside * 65536 + 32768 + perlin_shared(own_numbers.x, law_word(11u)) - part);
    // Half as far off again by chance at the most.
    let past = out - 65536 - streaks_chance(own_numbers.z, 32768);
    let half = streaks_half(own_numbers.y, past, law_word(12u), pixel);
    taken = taken + streaks_covered(half, bitcast<u32>(off), place, streaks_ahead(past, max(pixel, 1)));
  }
  return taken;
}

// How much of it those along one way take. How far along one it lies is told in
// 2^19ths of its place: the longest is 30000 pixels.
fn streaks_along(at: vec2<i32>) -> i32 {
  let along = lattice_side(0u, at);
  let across = lattice_side(6u, at);
  let part = vec2<i32>(bitcast<i32>(along.x >> 13u), bitcast<i32>(across.x >> 16u));
  let pixel = bitcast<i32>(law_word(14u));
  var taken = 0;
  for (var beside = -1; beside <= 1; beside = beside + 1) {
    for (var on = -1; on <= 1; on = on + 1) {
      let cell = vec2<u32>(along.y + bitcast<u32>(on), across.y + bitcast<u32>(beside));
      let numbers = wandered(cell);
      let off = abs(beside * 65536 + 32768 + perlin_shared(numbers.one.x, law_word(11u)) - part.y);
      let middle = on * 65536 + 32768 + perlin_shared(numbers.other.x, law_word(11u));
      // Three quarters shorter by chance at the most.
      let long = 32768 - streaks_chance(numbers.one.z, 24576);
      let past = (long << 3u) - abs((middle << 3u) - part.x);
      let over = max(bitcast<u32>(perlin_shared(long, law_word(12u))) << 3u, 1u);
      let half = streaks_half(numbers.one.y, past, over, pixel);
      taken = taken + streaks_covered(half, bitcast<u32>(off), law_word(13u), streaks_ahead(past, pixel));
    }
  }
  return taken;
}

// The pixel at `at`, straight, with the lines over it, as it is put.
fn streaks_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  var taken = 0;
  if (law_word(0u) == STREAKS_ROUND) {
    taken = streaks_round(at);
  } else {
    taken = streaks_along(at);
  }
  return inked_16(pixel, at, (bitcast<u32>(min(taken, STREAKS_PARTS)) * W_ONE + 512u) >> 10u);
}
