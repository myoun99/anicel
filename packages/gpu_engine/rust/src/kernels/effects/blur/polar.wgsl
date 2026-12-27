// The picture's across bent round its middle and its down out from it, or
// back — fx Polar Coordinates —, each pixel read from there or part of the
// way: between the four pixels it falls between, premultiplied, nothing past
// the paper — but where its across goes round, its last column is beside its
// first, and its first row all there is at the middle.
//
// ↩️Till 2026-12-26 it said 「🔬AE 2027, 2026-12-24, card what-moves-the-
// pixels-joins-the-fx-list: exact, but where straight up a rounding of its
// own turns a pixel either way」 (card effects-made-our-own-way; `PolarTurn`
// has what changed).
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words and the table from it
// (`PolarTurn`), and `effects::polar_words` holds them to what the sums here
// do. The words:
//   0…3    the paper's left, top, right and bottom, i32s
//   4      which way (the bit below)
//   5      how far to there a pixel is read from, of 65536
//   6, 7   the middle it turns about, across and down from the middle of the
//          paper's first pixel, 1024 to the pixel
//   8      how far once round is, across: 1024 to the pixel — or how much
//          of once round half a pixel across is, 2^32 at once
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
const POLAR_FARTHEST: u32 = 1u << 30u;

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

// Where the pixel `own` of the paper is read from, from the middle of its
// first, 1024 to the pixel.
fn polar_from(own: vec2<i32>) -> vec2<i32> {
  let middle = vec2<i32>(polar_word(6u), polar_word(7u));
  if ((law_word(4u) & POLAR_UNROLLS) != 0u) {
    let way = own * ROUND_PARTS - middle;
    // By sixteenths of its parts: down a paper higher than wide it is many
    // times as far.
    let fine = way * 16;
    let far = wide_isqrt(wide_add(wide_mul_i32(fine.x, fine.x), wide_mul_i32(fine.y, fine.y)));
    // On a sliver of a paper what lies far past the circle is read from as
    // far as an i32 tells: nothing is there.
    let down = wide_round(wide_mul_u32(far, law_word(9u)), 20u);
    let past = (down.y != 0u) | (down.x > POLAR_FARTHEST);
    return vec2<i32>(
      bitcast<i32>(wide_shr(wide_mul_u32(polar_turned(way), law_word(8u)), 32u).x),
      i32(select(down.x, POLAR_FARTHEST, past)),
    ) - ROUND_PARTS / 2;
  }
  let turn = (2u * u32(own.x) + 1u) * law_word(8u);
  let out = polar_times(own.y * ROUND_PARTS + ROUND_PARTS / 2, polar_word(9u), 16u);
  return middle - vec2<i32>(
    polar_times(polar_sine(turn), out, 30u),
    polar_times(polar_sine(turn + 0x40000000u), out, 30u),
  );
}

// The paper's pixel `there` from its first.
fn polar_read(there: vec2<i32>) -> vec4<u32> {
  let paper = vec4<i32>(colour_words[0]);
  let size = paper.zw - paper.xy;
  let round = vec2<i32>((there.x + size.x) % size.x, max(there.y, 0));
  let own = select(there, round, (law_word(4u) & POLAR_UNROLLS) != 0u);
  return round_far(paper.xy + own, ROUND_PAPER);
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn polar_at(at: vec2<i32>) -> vec4<u32> {
  if (!on_the_paper(0u, at)) {
    return vec4<u32>(0u);
  }
  let own = at - vec4<i32>(colour_words[0]).xy;
  let by = polar_from(own) - own * ROUND_PARTS;
  let goes = polar_word(5u);
  let place = own * ROUND_PARTS + vec2<i32>(polar_times(by.x, goes, 16u), polar_times(by.y, goes, 16u));
  let first = place >> vec2<u32>(ROUND_PART_BITS);
  return round_mixed(
    polar_read(first),
    polar_read(first + vec2<i32>(1, 0)),
    polar_read(first + vec2<i32>(0, 1)),
    polar_read(first + vec2<i32>(1, 1)),
    vec2<u32>(place & vec2<i32>(ROUND_PARTS - 1)),
  );
}
