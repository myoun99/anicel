// The picture's across bent round its middle and its down out from it, or
// back — fx Polar Coordinates —, each pixel read from there or part of the
// way: between the four pixels it falls between, premultiplied, nothing past
// the paper (🔬AE 2027, 2026-12-24, card
// what-moves-the-pixels-joins-the-fx-list: exact, but where straight up a
// rounding of its own turns a pixel either way).
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words and the table from it
// (`PolarTurn`), and `effects::polar_words` holds them to what the sums here
// do. The words:
//   0…3    the paper's left, top, right and bottom, i32s
//   4      which way (the bit below)
//   5      how far to there a pixel is read from, of 65536
//   6, 7   the middle it turns about, across and down from the paper's
//          corner, 1024 to the pixel: a pixel lies at its top left corner
//   8      how far once round is, across: 1024 to the pixel — or how much
//          of once round a pixel across is, 2^32 at once
//   9      how far down the picture a pixel out from the middle is, or how
//          far out a pixel down is, 65536 at as far
// The table: the arctangent of each 1024th up to one, how much of once round
// it is, 2^32 at once; then from there the sine of each 1024th of a quarter
// round, 2^30 at one.
//
// Needs shared/wide.wgsl and round.wgsl before it.

// Down is out from the middle: a pixel's place is read by its angle and how
// far out it lies — else across is an angle, down how far out.
const POLAR_UNROLLS: u32 = 1u;

const POLAR_STEPS: u32 = 1024u;
const POLAR_SINES: u32 = POLAR_STEPS + 1u;

fn polar_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// What the table from `from_here` on says `at` of 2^20 of its way.
fn polar_told(from_here: u32, at: u32) -> u32 {
  let step = min(at >> 10u, POLAR_STEPS - 1u);
  let here = table_word(from_here + step);
  let next = table_word(from_here + step + 1u);
  return here + wide_shr(wide_mul_u32(next - here, at - (step << 10u)), 10u).x;
}

// `less` of `more`, 2^20 at all of it, a floor: ten bits at a time, each a
// quotient wide_div_floor guesses. `more` is under 2^30.
fn polar_part(less: u32, more: u32) -> u32 {
  let whole = wide_shl(Wide(less, 0u), 10u);
  let first = wide_div_floor(whole, Wide(more, 0u), 11u);
  let rest = wide_sub(whole, wide_mul_u32(first, more));
  return (first << 10u) + wide_div_floor(wide_shl(rest, 10u), Wide(more, 0u), 11u);
}

// How much of once round, 2^32 at once, `way` is turned from straight up,
// against the clock.
fn polar_turned(way: vec2<i32>) -> u32 {
  let far = vec2<u32>(abs(way));
  let less = min(far.x, far.y);
  let more = max(max(far.x, far.y), 1u);

  let eighth = polar_told(0u, polar_part(less, more));
  // From straight up or straight down, the nearer.
  let off = select(0x40000000u - eighth, eighth, far.x <= far.y);
  if (way.y < 0) {
    return select(0u - off, off, way.x < 0);
  }
  return select(0x80000000u + off, 0x80000000u - off, way.x < 0);
}

// The sine of `turn`, 2^32 once round: 2^30 at one.
fn polar_sine(turn: u32) -> i32 {
  let quarter = turn >> 30u;
  let on = turn & 0x3fffffffu;
  let at = select(on, 0x40000000u - on, (quarter & 1u) == 1u) >> 10u;
  let sine = i32(polar_told(POLAR_SINES, at));
  return select(sine, -sine, quarter >= 2u);
}

// `a` · `b` · 2^-`bits`, an i32 whole.
fn polar_times(a: i32, b: i32, bits: u32) -> i32 {
  return bitcast<i32>(wide_round(wide_mul_i32(a, b), bits).x);
}

// Where the pixel `own` from the paper's corner is read from, from there,
// 1024 to the pixel.
fn polar_from(own: vec2<i32>) -> vec2<i32> {
  let middle = vec2<i32>(polar_word(6u), polar_word(7u));
  if ((law_word(4u) & POLAR_UNROLLS) != 0u) {
    let way = own * ROUND_PARTS - middle;
    let out = i32(wide_isqrt(wide_add(wide_mul_i32(way.x, way.x), wide_mul_i32(way.y, way.y))));
    // Straight up is once round, not none.
    let turned = polar_turned(way) - 1u;
    return vec2<i32>(
      bitcast<i32>(wide_shr(wide_mul_u32(turned, law_word(8u)), 32u).x),
      polar_times(out, polar_word(9u), 16u),
    );
  }
  let turn = u32(own.x) * law_word(8u);
  let out = polar_times(own.y * ROUND_PARTS, polar_word(9u), 16u);
  return middle - vec2<i32>(
    polar_times(polar_sine(turn + 0x40000000u), out, 30u),
    polar_times(polar_sine(turn), out, 30u),
  );
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn polar_at(at: vec2<i32>) -> vec4<u32> {
  if (!on_the_paper(0u, at)) {
    return vec4<u32>(0u);
  }
  let paper = vec4<i32>(colour_words[0]);
  let own = at - paper.xy;
  let by = polar_from(own) - own * ROUND_PARTS;
  let goes = polar_word(5u);
  let place = own * ROUND_PARTS + vec2<i32>(polar_times(by.x, goes, 16u), polar_times(by.y, goes, 16u));
  return round_between(paper.xy * ROUND_PARTS + place, ROUND_PAPER);
}
