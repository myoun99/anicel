// fx Median (median.rs): each channel of a pixel, straight, the middle one of
// the square about it (Tukey's running median, 1977, in the plane) — of an
// even count the lower of the two (Cormen, Leiserson, Rivest and Stein,
// "Introduction to Algorithms", §9), so no colour comes out that the picture
// has not, and where ink and paint are as many it is the ink, the darker,
// that stays. What is clear has no colour, and counts for none: only for the
// alpha, where that is made so too.
//
// ↩️Till 2026-12-26 it said 「of an even count the upper of the two, as After
// Effects takes it (🔬2026-12-25, card what-reads-round-a-pixel-joins-the-fx-
// list) —, what is clear counted as the black it holds」. What is clear counts
// for none since (유저: our own, on published formulas — card effects-made-
// our-own-way), and it is the lower of the two since the 28th: Tukey has the
// middle one and does not say which of two, a mean of two flat colours is one
// the picture has not (관제 2026-12-27), and the upper wore a thin line away
// (🗣️유저 12-28, -Q1 of that card: each such spot anew).
//
// The middle is found sixteen values at a time, by counts alone: how many
// pixels of the square have each of a value's first four bits says which of
// the sixteen the middle is of, and how far into it; how many have each of
// the next four, among those, says its byte. Counts are summed down the
// columns and then across them, each window the one before it with a line put
// in and a line taken out — so a square of any side costs as much (Huang,
// Yang and Tang 1979; Perreault and Hébert 2007).
//
// A block of the picture's tiles at a time, a channel at a time, by these
// passes, a workgroup a tile:
//   median_lay     the pixels the block reads, straight, and which of its
//                  tiles show any
//   median_down    the counts of each column's window
//   median_across  the counts of the square, summed of those: the sixteen
//                  the middle is of — or, once those are known and for the
//                  sixteen `high` names, the middle itself
//   median_put     the pixel, of its channels' middles
// The counts below the first sixteen are made for the sixteens a tile's
// pixels ask for, and no other.
//
// 📐A byte's pixels are told no further apart by counts: a middle is the mean
// of the square's pixels that share its byte — itself where every pixel is a
// byte, as a picture's are till an effect makes others.
//
// Needs held.wgsl, median_span.wgsl and one of median_counts.wgsl and
// median_sums.wgsl beside it, which say how a column's window is kept.

struct Median {
  // The block's first pixel, and its tiles.
  x0: i32,
  y0: i32,
  columns: u32,
  rows: u32,
  // The tiles read past it on each side, and how far a square reaches.
  margin: u32,
  reach: i32,
  // Whether the alpha is a channel as the others are, not the pixel's own.
  with_alpha: u32,
  median_pad: u32,
  // The paper: a pixel on it counts none past it, along each way.
  paper: vec4<i32>,
  // The channel looked at, and the sixteen values: MEDIAN_FIRST where they
  // are still to be told apart.
  channel: u32,
  high: u32,
  median_pad1: u32,
  median_pad2: u32,
}

@group(0) @binding(3) var<uniform> median: Median;
// The pixels read, straight, two words each: the block and its margin.
@group(0) @binding(4) var<storage, read_write> median_flat: array<u32>;
// A column's window at each pixel of the block's rows, MEDIAN_WORDS each:
// how many pixels of it have each value, and the sum of what they are past
// it.
@group(0) @binding(5) var<storage, read_write> median_columns: array<u32>;
// Which of the sixteen each pixel's middle is of, and how far into it.
@group(0) @binding(6) var<storage, read_write> median_ranks: array<u32>;
// The channels' middles, two words a pixel.
@group(0) @binding(7) var<storage, read_write> median_made: array<u32>;
// Of each of the block's tiles: which sixteens its pixels ask for, and
// whether it shows any.
@group(0) @binding(8) var<storage, read_write> median_asks: array<u32>;

const MEDIAN_SIDE: i32 = 128;
const MEDIAN_FIRST: u32 = 16u;
const MEDIAN_SHOWS: u32 = 0x10000u;
const MEDIAN_NONE: u32 = 0xffffffffu;
const MEDIAN_COUNT_BITS: u32 = 9u;
const MEDIAN_COUNT: u32 = 511u;

var<workgroup> median_told: atomic<u32>;

// Sixteen numbers, in their order.
struct Sixteen {
  a: vec4<u32>,
  b: vec4<u32>,
  c: vec4<u32>,
  d: vec4<u32>,
}

// The counts of a window, and the sums above them.
struct Window {
  counts: Sixteen,
  past: Sixteen,
}

fn sixteen_none() -> Sixteen {
  let none = vec4<u32>(0u);
  return Sixteen(none, none, none, none);
}

fn sixteen_and(p: Sixteen, q: Sixteen) -> Sixteen {
  return Sixteen(p.a + q.a, p.b + q.b, p.c + q.c, p.d + q.d);
}

fn sixteen_less(p: Sixteen, q: Sixteen) -> Sixteen {
  return Sixteen(p.a - q.a, p.b - q.b, p.c - q.c, p.d - q.d);
}

// The first pixel read.
fn median_origin() -> vec2<i32> {
  return vec2<i32>(median.x0, median.y0) - i32(median.margin) * MEDIAN_SIDE;
}

// How many pixels wide what is read is.
fn median_wide() -> u32 {
  return (median.columns + 2u * median.margin) * u32(MEDIAN_SIDE);
}

fn median_flat_word(at: vec2<i32>) -> u32 {
  let place = vec2<u32>(at - median_origin());
  return (place.y * median_wide() + place.x) * 2u;
}

fn median_column_word(at: vec2<i32>) -> u32 {
  let place = vec2<u32>(at - vec2<i32>(median_origin().x, median.y0));
  return (place.y * median_wide() + place.x) * MEDIAN_WORDS;
}

// Where a pixel of the block is among them.
fn median_block_word(at: vec2<i32>) -> u32 {
  let place = vec2<u32>(at - vec2<i32>(median.x0, median.y0));
  return place.y * median.columns * u32(MEDIAN_SIDE) + place.x;
}

// Whether the window `now` is no line on from the one `held`.
fn median_anew(held: vec2<i32>, now: vec2<i32>) -> bool {
  let on = now - held;
  return any(on < vec2<i32>(0)) | any(on > vec2<i32>(1));
}

fn median_channel(words: u32, at: u32) -> u32 {
  return (words >> ((at & 1u) * 16u)) & 0xffffu;
}

@compute @workgroup_size(128)
fn median_lay(@builtin(workgroup_id) id: vec3<u32>, @builtin(local_invocation_index) row: u32) {
  let tile = held_group(id);
  let first = median_origin() + vec2<i32>(tile.xy) * MEDIAN_SIDE + vec2<i32>(0, i32(row));
  var shows = 0u;
  for (var i = 0; i < MEDIAN_SIDE; i = i + 1) {
    let at = first + vec2<i32>(i, 0);
    var pixel = vec4<u32>(0u);
    if (held_tile_word(at.x, at.y) >= 0) {
      pixel = held_straight(at.x, at.y);
    }
    shows |= pixel.w;
    let word = median_flat_word(at);
    let pair = blend_pack16(pixel);
    median_flat[word] = pair.x;
    median_flat[word + 1u] = pair.y;
  }
  atomicOr(&median_told, shows);
  workgroupBarrier();
  let own = vec2<i32>(tile.xy) - i32(median.margin);
  let in_block = all(own >= vec2<i32>(0)) & all(own < vec2<i32>(i32(median.columns), i32(median.rows)));
  if ((row == 0u) & in_block) {
    let shown = (atomicLoad(&median_told) | median.with_alpha) != 0u;
    median_asks[u32(own.y) * median.columns + u32(own.x)] = select(0u, MEDIAN_SHOWS, shown);
  }
}

// What a tile asks this pass for: the bit it goes by.
fn median_bit() -> u32 {
  return select(1u << (median.high & 15u), MEDIAN_SHOWS, median.high == MEDIAN_FIRST);
}

// Whether a tile of the block's `row` that asks for this pass reads the
// column `x`.
fn median_column_asked(x: i32, row: u32) -> bool {
  let last = i32(median.columns) - 1;
  let first = max((x - median.reach - median.x0) >> 7u, 0);
  let end = min((x + median.reach - median.x0) >> 7u, last);
  var asks = 0u;
  for (var column = first; column <= end; column = column + 1) {
    asks |= median_asks[row * median.columns + u32(column)];
  }
  return (asks & median_bit()) != 0u;
}

// What the pixel at `at` puts in a window.
fn median_one(at: vec2<i32>) -> Sixteen {
  let pixel = median_flat_word(at);
  let value = median_channel(median_flat[pixel + median.channel / 2u], median.channel);
  let first = median.high == MEDIAN_FIRST;
  let bin = select((value >> 8u) & 15u, value >> 12u, first);
  let shows = ((median_flat[pixel + 1u] >> 16u) != 0u) | (median.channel == 3u);
  let counted = shows & (first | ((value >> 12u) == median.high));
  let one = vec4<u32>(select(0u, 1u | ((value & 255u) << MEDIAN_COUNT_BITS), counted));
  let none = vec4<u32>(0u);
  let bins = vec4<u32>(bin);
  return Sixteen(
    select(none, one, bins == vec4<u32>(0u, 1u, 2u, 3u)),
    select(none, one, bins == vec4<u32>(4u, 5u, 6u, 7u)),
    select(none, one, bins == vec4<u32>(8u, 9u, 10u, 11u)),
    select(none, one, bins == vec4<u32>(12u, 13u, 14u, 15u)),
  );
}

@compute @workgroup_size(128)
fn median_down(@builtin(workgroup_id) id: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let tile = held_group(id);
  let x = median_origin().x + i32(tile.x) * MEDIAN_SIDE + i32(i);
  if (!median_column_asked(x, tile.y)) {
    return;
  }
  let top = median.y0 + i32(tile.y) * MEDIAN_SIDE;
  var held = vec2<i32>(0);
  var window = sixteen_none();
  for (var row = 0; row < MEDIAN_SIDE; row = row + 1) {
    let span = median_span(top + row, median.reach, median.paper.y, median.paper.w);
    if ((row == 0) | median_anew(held, span)) {
      window = sixteen_none();
      for (var y = span.x; y < span.y; y = y + 1) {
        window = sixteen_and(window, median_one(vec2<i32>(x, y)));
      }
    } else {
      if (span.y > held.y) {
        window = sixteen_and(window, median_one(vec2<i32>(x, held.y)));
      }
      if (span.x > held.x) {
        window = sixteen_less(window, median_one(vec2<i32>(x, held.x)));
      }
    }
    held = span;
    median_keep(median_column_word(vec2<i32>(x, top + row)), window);
  }
}

// A column's window at `at`, its counts and its sums apart.
fn median_column(at: vec2<i32>) -> Window {
  return median_kept(median_column_word(at));
}

fn median_sum(four: vec4<u32>) -> u32 {
  return four.x + four.y + four.z + four.w;
}

// Which of the sixteen values the pixel `rank`th from the least is of, how
// far into it, and that value's count and sum.
fn median_found(window: Window, rank: u32) -> vec4<u32> {
  let counts = window.counts;
  let past = window.past;
  let below8 = median_sum(counts.a) + median_sum(counts.b);
  let on8 = rank >= below8;
  let left8 = rank - select(0u, below8, on8);
  let low4 = select(counts.a, counts.c, on8);
  let below4 = median_sum(low4);
  let on4 = left8 >= below4;
  let left4 = left8 - select(0u, below4, on4);
  let four = select(low4, select(counts.b, counts.d, on8), on4);
  let sums = select(select(past.a, past.c, on8), select(past.b, past.d, on8), on4);
  let below2 = four.x + four.y;
  let on2 = left4 >= below2;
  let left2 = left4 - select(0u, below2, on2);
  let two = select(four.xy, four.zw, on2);
  let two_sums = select(sums.xy, sums.zw, on2);
  let on1 = left2 >= two.x;
  let bin = select(0u, 8u, on8) + select(0u, 4u, on4) + select(0u, 2u, on2) + select(0u, 1u, on1);
  return vec4<u32>(
    bin,
    left2 - select(0u, two.x, on1),
    select(two.x, two.y, on1),
    select(two_sums.x, two_sums.y, on1),
  );
}

// Whether the pixel at `at` is to be made: where nothing shows, none is.
fn median_wanted(at: vec2<i32>) -> bool {
  let own = median_flat[median_flat_word(at) + 1u] >> 16u;
  let made = median_made[median_block_word(at) * 2u + 1u] >> 16u;
  let with_alpha = median.with_alpha != 0u;
  return ((select(own, made, with_alpha) > 0u) | (with_alpha & (median.channel == 3u)));
}

// The middle of the square at `at`, summed in `window`: which sixteen it is
// of — told the tile's others — or, of the sixteen looked at, itself.
fn median_told_at(at: vec2<i32>, window: Window) {
  let place = median_block_word(at);
  if (median.high == MEDIAN_FIRST) {
    var rank = MEDIAN_NONE;
    if (median_wanted(at)) {
      let counts = window.counts;
      let all = median_sum(counts.a) + median_sum(counts.b) + median_sum(counts.c) + median_sum(counts.d);
      let found = median_found(window, (max(all, 1u) - 1u) / 2u);
      rank = found.x | (found.y << 4u);
      atomicOr(&median_told, 1u << found.x);
    }
    median_ranks[place] = rank;
    return;
  }
  let rank = median_ranks[place];
  if ((rank != MEDIAN_NONE) & ((rank & 15u) == median.high)) {
    let found = median_found(window, rank >> 4u);
    let value = (median.high << 12u) | (found.x << 8u) | ((found.w + found.z / 2u) / found.z);
    let word = place * 2u + median.channel / 2u;
    let shift = (median.channel & 1u) * 16u;
    median_made[word] = (median_made[word] & ~(0xffffu << shift)) | (value << shift);
  }
}

@compute @workgroup_size(128)
fn median_across(@builtin(workgroup_id) id: vec3<u32>, @builtin(local_invocation_index) row: u32) {
  let tile = held_group(id);
  let ask = tile.y * median.columns + tile.x;
  if ((median_asks[ask] & median_bit()) != 0u) {
    let first = vec2<i32>(median.x0, median.y0) + vec2<i32>(tile.xy) * MEDIAN_SIDE + vec2<i32>(0, i32(row));
    var held = vec2<i32>(0);
    var window = Window(sixteen_none(), sixteen_none());
    for (var i = 0; i < MEDIAN_SIDE; i = i + 1) {
      let at = first + vec2<i32>(i, 0);
      let span = median_span(at.x, median.reach, median.paper.x, median.paper.z);
      if ((i == 0) | median_anew(held, span)) {
        window = Window(sixteen_none(), sixteen_none());
        for (var x = span.x; x < span.y; x = x + 1) {
          let column = median_column(vec2<i32>(x, at.y));
          window = Window(sixteen_and(window.counts, column.counts), sixteen_and(window.past, column.past));
        }
      } else {
        if (span.y > held.y) {
          let column = median_column(vec2<i32>(held.y, at.y));
          window = Window(sixteen_and(window.counts, column.counts), sixteen_and(window.past, column.past));
        }
        if (span.x > held.x) {
          let column = median_column(vec2<i32>(held.x, at.y));
          window = Window(sixteen_less(window.counts, column.counts), sixteen_less(window.past, column.past));
        }
      }
      held = span;
      median_told_at(at, window);
    }
  }
  workgroupBarrier();
  if ((row == 0u) & (median.high == MEDIAN_FIRST)) {
    median_asks[ask] = (median_asks[ask] & MEDIAN_SHOWS) | atomicLoad(&median_told);
  }
}

@compute @workgroup_size(8, 8)
fn median_put(@builtin(global_invocation_id) here: vec3<u32>) {
  let at = vec2<i32>(median.x0, median.y0) + vec2<i32>(held_id(here).xy);
  let own = median_flat[median_flat_word(at) + 1u] >> 16u;
  let word = median_block_word(at) * 2u;
  let made = blend_unpack16(vec2<u32>(median_made[word], median_made[word + 1u]));
  let alpha = select(own, made.w, median.with_alpha != 0u);
  held_write(at.x, at.y, vec4<u32>(
    blend_mul(made.x, alpha),
    blend_mul(made.y, alpha),
    blend_mul(made.z, alpha),
    alpha,
  ));
}
