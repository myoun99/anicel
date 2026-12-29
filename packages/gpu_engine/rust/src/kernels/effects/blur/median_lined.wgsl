// fx Median of the squares of a picture's tiles, to a reach (median.rs): what
// median.wgsl puts, by two passes —
//   lined_lay  the picture's lines turned about: a word for each bit of a
//              channel, 32 pixels a word, and one of which pixels show
//   lined_run  each pixel's middle, found two bits at a time from the highest
//              by how many of the square's that share those before them have
//              each of the four (Ataman, Aatre and Wong 1980; Danielsson,
//              "Getting the median faster", 1981)
// A workgroup counts for all its pixels together: which of a line's pixels
// have what is asked is a word or two, how many of a square's line do is
// counted once a line and place, and a pixel adds its square's lines. Pixels
// whose bits so far differ ask for different ones: the workgroup goes over
// what its pixels ask for, one after another. A bit all it reads has alike
// asks for nothing — of a flat field none does.
//
// ↩️Each pixel read the bits of its square's lines itself till 2026-12-29
// (median_near.wgsl), and each workgroup the pixels its squares reach.
//
// Needs held.wgsl, median_span.wgsl, and how many lines a workgroup reads at
// the most — fours of them — and how many words each is, LINED_LINES and
// LINED_WORDS, before it.

// The paper; how far a square reaches, whether the alpha is a channel as the
// others are, not the pixel's own, and how many of what its pixels ask for a
// workgroup goes over at the most: of more, each pixel counts its own.
@group(0) @binding(3) var<uniform> lined: array<vec4<u32>, 2>;
// The picture's lines: a channel after another, each a line after another,
// 32 pixels at a time, a word for each bit of its byte — the four highest,
// then the four lowest, each four from its highest. After them the channels
// again, by the eight bits past their bytes, of what is handed in as a plane:
// a stored pixel is a byte a channel.
@group(0) @binding(4) var<storage, read_write> lined_words: array<vec4<u32>>;
// Which of the lines' pixels show, 32 a word.
@group(0) @binding(5) var<storage, read_write> lined_shown: array<u32>;

const LINED_SIDE: i32 = 16;
const LINED_GROUP: i32 = 256;
const LINED_WHITE: u32 = 0xffffffffu;
const LINED_FIELD: vec4<u32> = vec4<u32>(1023u);

// Of a channel: a line's words, the four highest bits of each and the four
// lowest.
var<workgroup> lined_high: array<vec4<u32>, LINED_LINES * LINED_WORDS>;
var<workgroup> lined_low: array<vec4<u32>, LINED_LINES * LINED_WORDS>;
// Which of a line's pixels, of those that share the bits asked for, have
// their next two at 0, at 1 or under, and at 2 or under; and which show.
var<workgroup> lined_parts: array<vec4<u32>, LINED_LINES * LINED_WORDS>;
// How many do of a square's line, by where the square is, four lines after
// another: ten bits each. At the last, the bits past a channel's bytes.
var<workgroup> lined_counts: array<vec4<u32>, LINED_LINES * LINED_SIDE / 4>;
// What the workgroup's pixels tell each other.
var<workgroup> lined_told: atomic<u32>;
var<workgroup> lined_more: atomic<u32>;

fn lined_wide() -> i32 {
  return i32(held.grid_columns) * 4;
}

fn lined_tall() -> i32 {
  return i32(held.grid_rows) * 128;
}

// Where the words of 32 pixels begin among a channel's.
fn lined_at(channel: i32, line: i32, word: i32) -> i32 {
  return ((channel * lined_tall() + line) * lined_wide() + word) * 2;
}

fn lined_channels() -> i32 {
  return 3 + i32(lined[1].y);
}

// Whether a pixel handed in is finer than a byte a channel.
fn lined_finer() -> bool {
  return held.source_tiles != 1u;
}

// Four pixels, a word each, turned about: a word for each of four bits of
// their bytes' halves, a pixel a bit.
fn lined_turned(pixels: vec4<u32>) -> vec4<u32> {
  let far = ((pixels.xy >> vec2<u32>(2u)) ^ pixels.zw) & vec2<u32>(0x33333333u);
  let half = vec4<u32>(pixels.xy ^ (far << vec2<u32>(2u)), pixels.zw ^ far);
  let by = ((half.xz >> vec2<u32>(1u)) ^ half.yw) & vec2<u32>(0x55555555u);
  let low = half.xz ^ (by << vec2<u32>(1u));
  let high = half.yw ^ by;
  return vec4<u32>(low.x, high.x, low.y, high.y);
}

// The pixel at (x, y), straight, a byte a channel — its highest eight bits or
// those `past` them. A clear one has no colour: it is a white, past every
// middle there is.
fn lined_pixel(x: i32, y: i32, past: bool) -> vec2<u32> {
  if (lined_finer()) {
    let pixel = held_straight(x, y);
    let bytes = (pixel >> vec4<u32>(select(8u, 0u, past))) & vec4<u32>(255u);
    let word = bytes.x | (bytes.y << 8u) | (bytes.z << 16u) | (bytes.w << 24u);
    let shows = pixel.w != 0u;
    return vec2<u32>(select(0x00ffffffu, word, shows), select(0u, 1u, shows));
  }
  let word = pixels_in[held_tile_word(x, y)];
  let shows = (word >> 24u) != 0u;
  return vec2<u32>(select(0x00ffffffu, word, shows), select(0u, 1u, shows));
}

@compute @workgroup_size(4, 32)
fn lined_lay(@builtin(workgroup_id) id: vec3<u32>, @builtin(local_invocation_id) here: vec3<u32>) {
  let place = vec2<i32>(held_group(id).xy) * vec2<i32>(4, 32) + vec2<i32>(here.xy);
  lined_shown[place.y * lined_wide() + place.x] = lined_lay_of(place, false);
  if (lined_finer()) {
    let _shown = lined_lay_of(place, true);
  }
}

// Turns 32 pixels of a line about, their bytes or what is `past` them: which
// show.
fn lined_lay_of(place: vec2<i32>, past: bool) -> u32 {
  let first = vec2<i32>(held.grid_x0 + 32 * place.x, held.grid_y0 + place.y);
  // Eight pixels a byte's half apart: of each of their channels' bits four
  // pixels a byte.
  var a = vec4<u32>(0u);
  var b = vec4<u32>(0u);
  var c = vec4<u32>(0u);
  var d = vec4<u32>(0u);
  var e = vec4<u32>(0u);
  var f = vec4<u32>(0u);
  var g = vec4<u32>(0u);
  var h = vec4<u32>(0u);
  var shown = 0u;
  for (var four = 0; four < 8; four = four + 1) {
    let one = lined_pixel(first.x + 4 * four, first.y, past);
    let two = lined_pixel(first.x + 4 * four + 1, first.y, past);
    let three = lined_pixel(first.x + 4 * four + 2, first.y, past);
    let last = lined_pixel(first.x + 4 * four + 3, first.y, past);
    let turned = lined_turned(vec4<u32>(one.x, two.x, three.x, last.x));
    let low = turned & vec4<u32>(0x0f0f0f0fu);
    let high = (turned >> vec4<u32>(4u)) & vec4<u32>(0x0f0f0f0fu);
    let by = vec4<u32>(u32(4 * four));
    let bytes = vec4<u32>(0u, 8u, 16u, 24u);
    let four_bits = vec4<u32>(15u);
    a |= ((vec4<u32>(high.w) >> bytes) & four_bits) << by;
    b |= ((vec4<u32>(high.z) >> bytes) & four_bits) << by;
    c |= ((vec4<u32>(high.y) >> bytes) & four_bits) << by;
    d |= ((vec4<u32>(high.x) >> bytes) & four_bits) << by;
    e |= ((vec4<u32>(low.w) >> bytes) & four_bits) << by;
    f |= ((vec4<u32>(low.z) >> bytes) & four_bits) << by;
    g |= ((vec4<u32>(low.y) >> bytes) & four_bits) << by;
    h |= ((vec4<u32>(low.x) >> bytes) & four_bits) << by;
    shown |= (one.y | (two.y << 1u) | (three.y << 2u) | (last.y << 3u)) << by.x;
  }
  let after = select(0, lined_channels(), past);
  let red = lined_at(after, place.y, place.x);
  lined_words[red] = vec4<u32>(a.x, b.x, c.x, d.x);
  lined_words[red + 1] = vec4<u32>(e.x, f.x, g.x, h.x);
  let green = lined_at(after + 1, place.y, place.x);
  lined_words[green] = vec4<u32>(a.y, b.y, c.y, d.y);
  lined_words[green + 1] = vec4<u32>(e.y, f.y, g.y, h.y);
  let blue = lined_at(after + 2, place.y, place.x);
  lined_words[blue] = vec4<u32>(a.z, b.z, c.z, d.z);
  lined_words[blue + 1] = vec4<u32>(e.z, f.z, g.z, h.z);
  if (lined[1].y != 0u) {
    let alpha = lined_at(after + 3, place.y, place.x);
    lined_words[alpha] = vec4<u32>(a.w, b.w, c.w, d.w);
    lined_words[alpha + 1] = vec4<u32>(e.w, f.w, g.w, h.w);
  }
  return shown;
}

fn lined_lies(line: i32, word: i32) -> bool {
  return (line >= 0) & (line < lined_tall()) & (word >= 0) & (word < lined_wide());
}

// Four bits' words of the picture's lines — the `half`th four of a
// channel's —: nothing past the picture.
fn lined_read(channel: i32, line: i32, word: i32, half: i32) -> vec4<u32> {
  let lies = lined_lies(line, word);
  let past = vec4<u32>(select(LINED_WHITE, 0u, channel == 3));
  return select(past, lined_words[select(0, lined_at(channel, line, word) + half, lies)], lies);
}

fn lined_shows(line: i32, word: i32) -> u32 {
  let lies = lined_lies(line, word);
  return select(0u, lined_shown[select(0, line * lined_wide() + word, lies)], lies);
}

// The 32 pixels from the `into`th of a word on, the next's after them.
fn lined_joined(word: vec4<u32>, next: vec4<u32>, into: u32) -> vec4<u32> {
  return (word >> vec4<u32>(into)) | ((next << vec4<u32>(1u)) << vec4<u32>(31u - into));
}

// The lowest `n` bits.
fn lined_least(n: i32) -> u32 {
  return select((1u << (u32(n) & 31u)) - 1u, LINED_WHITE, n >= 32);
}

// Which of the word's pixels are of [start, end) of a line.
fn lined_within(start: i32, end: i32, word: i32) -> u32 {
  let first = clamp(start - 32 * word, 0, 32);
  let last = clamp(end - 32 * word, 0, 32);
  return lined_least(last) & ~lined_least(first);
}

// Of four lines, how many of a word's pixels in `square` have each of the
// three (lined_parts).
fn lined_four(at: i32, square: u32) -> vec4<u32> {
  let a = lined_parts[at];
  let b = lined_parts[at + LINED_WORDS];
  let c = lined_parts[at + 2 * LINED_WORDS];
  let d = lined_parts[at + 3 * LINED_WORDS];
  let within = vec4<u32>(square);
  return countOneBits(vec4<u32>(a.x, b.x, c.x, d.x) & within)
    + (countOneBits(vec4<u32>(a.y, b.y, c.y, d.y) & within) << vec4<u32>(10u))
    + (countOneBits(vec4<u32>(a.z, b.z, c.z, d.z) & within) << vec4<u32>(20u));
}

// The lines [start, end) of the square of the workgroup's column `x`, added:
// how many have each of the three.
fn lined_added(start: i32, end: i32, x: i32) -> vec3<u32> {
  var few = vec4<u32>(0u);
  let until = (end + 3) / 4;
  for (var four = start / 4; four < until; four = four + 1) {
    let lines = vec4<i32>(4 * four) + vec4<i32>(0, 1, 2, 3);
    let on = (lines >= vec4<i32>(start)) & (lines < vec4<i32>(end));
    few += select(vec4<u32>(0u), lined_counts[LINED_SIDE * four + x], on);
  }
  let none = few & LINED_FIELD;
  let one = (few >> vec4<u32>(10u)) & LINED_FIELD;
  let two = few >> vec4<u32>(20u);
  return vec3<u32>(none.x + none.y + none.z + none.w, one.x + one.y + one.z + one.w, two.x + two.y + two.z + two.w);
}

// Counts the lines of the workgroup's squares (lined_parts), of `side`, for
// the column whose squares' pixels are `square`.
fn lined_count(index: i32, side: i32, square: vec2<u32>) {
  for (var i = index; i < ((side + 3) >> 2u) * LINED_SIDE; i = i + LINED_GROUP) {
    let at = 4 * LINED_WORDS * (i / LINED_SIDE);
    var counts = lined_four(at, square.x);
    if (LINED_WORDS > 1) {
      counts += lined_four(at + min(1, LINED_WORDS - 1), square.y);
    }
    lined_counts[i] = counts;
  }
}

// What a pixel asks for: the pixels that share the bits found of its middle,
// by their next two.
struct Ask {
  // All of the word where a bit is not one of those found, or is 0.
  skip_high: vec4<u32>,
  skip_low: vec4<u32>,
  not_high: vec4<u32>,
  not_low: vec4<u32>,
}

// The next two bits: where each is among the four it is of, whether it is
// of the four highest, and whether there are two.
struct Next {
  high: vec4<u32>,
  low: vec4<u32>,
  high_first: bool,
  low_first: bool,
  two: bool,
}

// `found` of the bits before `step`, two each.
fn lined_ask(found: u32, step: u32, highs: vec4<u32>, lows: vec4<u32>) -> Ask {
  var bits = 0u;
  var chosen = 0u;
  for (var before = 0u; before < step; before = before + 1u) {
    let pair = (found >> (2u * (step - 1u - before))) & 3u;
    bits |= highs[before] | lows[before];
    chosen |= select(0u, highs[before], pair > 1u) | select(0u, lows[before], (pair & 1u) != 0u);
  }
  return lined_ask_of(bits, chosen);
}

// The pixels that have, of their byte's `bits`, the `chosen` at 1.
fn lined_ask_of(bits: u32, chosen: u32) -> Ask {
  let fours = vec4<u32>(7u, 6u, 5u, 4u);
  let halves = vec4<u32>(3u, 2u, 1u, 0u);
  let one = vec4<u32>(1u);
  return Ask(
    ((vec4<u32>(bits) >> fours) & one) - one,
    ((vec4<u32>(bits) >> halves) & one) - one,
    ((vec4<u32>(chosen) >> fours) & one) - one,
    ((vec4<u32>(chosen) >> halves) & one) - one,
  );
}

// Which of the pixels whose bits these are are asked for.
fn lined_share(high: vec4<u32>, low: vec4<u32>, ask: Ask) -> u32 {
  let both = ((high ^ ask.not_high) | ask.skip_high) & ((low ^ ask.not_low) | ask.skip_low);
  return both.x & both.y & both.z & both.w;
}

// Which of a word's pixels are asked for, by their next two bits
// (lined_parts).
fn lined_part(i: i32, ask: Ask, next: Next) -> vec3<u32> {
  let four_high = lined_high[i];
  let four_low = lined_low[i];
  let share = lined_share(four_high, four_low, ask);
  let high = lined_one_of(select(four_low, four_high, next.high_first), next.high);
  let low = select(0u, lined_one_of(select(four_low, four_high, next.low_first), next.low), next.two);
  return vec3<u32>(share & ~(high | low), share & ~high, share & ~(high & low));
}

// A bit's place among the four it is of: all of the word where it is it.
fn lined_place(bit: u32) -> vec4<u32> {
  return select(vec4<u32>(0u), vec4<u32>(LINED_WHITE), vec4<u32>(bit) == vec4<u32>(3u, 2u, 1u, 0u));
}

fn lined_one_of(four: vec4<u32>, place: vec4<u32>) -> u32 {
  let on = four & place;
  return on.x | on.y | on.z | on.w;
}

@compute @workgroup_size(16, 16)
fn lined_run(
  @builtin(workgroup_id) id: vec3<u32>,
  @builtin(local_invocation_id) here: vec3<u32>,
  @builtin(local_invocation_index) local: u32,
) {
  let index = i32(local);
  let reach = i32(lined[1].x);
  let with_alpha = lined[1].y != 0u;
  let side = LINED_SIDE + 2 * reach;
  let first = vec2<i32>(held.grid_x0, held.grid_y0) + vec2<i32>(held_group(id).xy) * LINED_SIDE;
  let corner = first - vec2<i32>(reach);
  // Among the picture's lines: the word the workgroup's begin in, and where
  // in it.
  let begins = corner - vec2<i32>(held.grid_x0, held.grid_y0);
  let word = begins.x >> 5u;
  let into = u32(begins.x & 31);
  let place = vec2<i32>(here.xy);
  let at = first + place;
  let paper = vec4<i32>(lined[0]);
  let across = median_span(at.x, reach, paper.x, paper.z) - vec2<i32>(corner.x);
  let down = median_span(at.y, reach, paper.y, paper.w) - vec2<i32>(corner.y);
  let square = vec2<u32>(lined_within(across.x, across.y, 0), lined_within(across.x, across.y, 1));
  let all = u32((across.y - across.x) * (down.y - down.x));
  let own_alpha = held_straight(at.x, at.y).w;
  let puts = (own_alpha != 0u) | with_alpha;
  if (index == 0) {
    atomicStore(&lined_told, 0u);
    atomicStore(&lined_more, 0u);
  }
  workgroupBarrier();
  // Which pixels show; whether all do, and whether any is put.
  var hidden = 0u;
  for (var i = index; i < side * LINED_WORDS; i = i + LINED_GROUP) {
    let line = begins.y + i / LINED_WORDS;
    let on = i % LINED_WORDS;
    let pair = vec4<u32>(lined_shows(line, word + on), lined_shows(line, word + on + 1), 0u, 0u);
    let shown = lined_joined(pair.xxxx, pair.yyyy, into).x;
    lined_parts[i] = vec4<u32>(shown, 0u, 0u, shown);
    hidden |= ~shown & lined_within(0, side, on);
  }
  atomicOr(&lined_told, select(0u, 1u, puts) | select(0u, 2u, hidden != 0u));
  let told = workgroupUniformLoad(&lined_told);
  if (index == 0) {
    atomicStore(&lined_told, 0u);
  }
  var put = vec4<u32>(0u);
  if ((told & 1u) != 0u) {
    var showing = all;
    if ((told & 2u) != 0u) {
      lined_count(index, side, square);
      workgroupBarrier();
      showing = lined_added(down.x, down.y, place.x).x;
    }
    var made = vec4<u32>(0u);
    for (var channel = 0; channel < lined_channels(); channel = channel + 1) {
      workgroupBarrier();
      // Which bits some pixel has at 1, and which some has at 0.
      var ones = 0u;
      var zeros = 0u;
      for (var i = index; i < side * LINED_WORDS; i = i + LINED_GROUP) {
        let line = begins.y + i / LINED_WORDS;
        let on = i % LINED_WORDS;
        let high = lined_joined(
          lined_read(channel, line, word + on, 0),
          lined_read(channel, line, word + on + 1, 0),
          into,
        );
        let low = lined_joined(
          lined_read(channel, line, word + on, 1),
          lined_read(channel, line, word + on + 1, 1),
          into,
        );
        lined_high[i] = high;
        lined_low[i] = low;
        let within = vec4<u32>(lined_within(0, side, on));
        ones |= lined_bits_of(high & within, low & within);
        zeros |= lined_bits_of(~high & within, ~low & within);
      }
      atomicOr(&lined_told, ones | (zeros << 8u));
      let has = workgroupUniformLoad(&lined_told);
      if (index == 0) {
        atomicStore(&lined_told, 0u);
      }
      // The bits not all it reads has alike; those it has are the middle's.
      var left = has & (has >> 8u);
      var middle = has & 255u & ~left;
      // Of those found: the bits, two at a time, and what the pixel's are.
      var highs = vec4<u32>(0u);
      var lows = vec4<u32>(0u);
      var found = 0u;
      // How far the middle is into those that share its bits so far.
      var rank = (max(select(showing, all, channel == 3), 1u) - 1u) / 2u;
      for (var step = 0u; (step < 4u) & (left != 0u); step = step + 1u) {
        let high = 1u << (31u - countLeadingZeros(left));
        left = left & ~high;
        let low = select(0u, 1u << (31u - countLeadingZeros(left | 1u)), left != 0u);
        left = left & ~low;
        var asks = 1u;
        var more = 0u;
        if (step > 0u) {
          if (puts) {
            if (found < 32u) {
              atomicOr(&lined_told, 1u << found);
            } else {
              atomicOr(&lined_more, 1u << (found & 31u));
            }
          }
          asks = workgroupUniformLoad(&lined_told);
          if (step > 2u) {
            more = workgroupUniformLoad(&lined_more);
          }
          if (index == 0) {
            atomicStore(&lined_told, 0u);
            atomicStore(&lined_more, 0u);
          }
        }
        let next = Next(
          lined_place(countTrailingZeros(high) & 3u),
          lined_place(countTrailingZeros(low) & 3u),
          high > 15u,
          low > 15u,
          low != 0u,
        );
        // How many have each of the pixel's own asked for.
        var added = vec3<u32>(0u);
        if (countOneBits(asks) + countOneBits(more) > lined[1].z) {
          if (puts) {
            let ask = lined_ask(found, step, highs, lows);
            for (var line = down.x; line < down.y; line = line + 1) {
              added += countOneBits(lined_part(line * LINED_WORDS, ask, next) & vec3<u32>(square.x));
              if (LINED_WORDS > 1) {
                let i = line * LINED_WORDS + min(1, LINED_WORDS - 1);
                added += countOneBits(lined_part(i, ask, next) & vec3<u32>(square.y));
              }
            }
          }
          asks = 0u;
          more = 0u;
        }
        while ((asks | more) != 0u) {
          let late = asks == 0u;
          let asked = select(countTrailingZeros(asks), 32u + countTrailingZeros(more), late);
          if (late) {
            more = more & (more - 1u);
          } else {
            asks = asks & (asks - 1u);
          }
          let ask = lined_ask(asked, step, highs, lows);
          for (var i = index; i < side * LINED_WORDS; i = i + LINED_GROUP) {
            lined_parts[i] = vec4<u32>(lined_part(i, ask, next), lined_parts[i].w);
          }
          workgroupBarrier();
          lined_count(index, side, square);
          workgroupBarrier();
          if (found == asked) {
            added = lined_added(down.x, down.y, place.x);
          }
        }
        let past = vec3<u32>(rank) >= added;
        let pair = select(select(select(0u, 1u, past.x), 2u, past.y), 3u, past.z);
        rank -= select(select(select(0u, added.x, past.x), added.y, past.y), added.z, past.z);
        found = found * 4u + pair;
        middle |= select(0u, high, pair > 1u) | select(0u, low, (pair & 1u) != 0u);
        highs[step] = high;
        lows[step] = low;
      }
      made[channel] = middle * 257u;
      if (lined_finer()) {
        workgroupBarrier();
        for (var i = index; i < side * LINED_WORDS; i = i + LINED_GROUP) {
          let line = begins.y + i / LINED_WORDS;
          let on = i % LINED_WORDS;
          let past = lined_channels() + channel;
          lined_counts[2 * i] = lined_joined(lined_read(past, line, word + on, 0), lined_read(past, line, word + on + 1, 0), into);
          lined_counts[2 * i + 1] = lined_joined(lined_read(past, line, word + on, 1), lined_read(past, line, word + on + 1, 1), into);
        }
        workgroupBarrier();
        if (puts) {
          let ask = lined_ask_of(255u, middle);
          let any = select(0u, LINED_WHITE, channel == 3);
          var count = 0u;
          var sum = 0u;
          for (var i = down.x * LINED_WORDS; i < down.y * LINED_WORDS; i = i + 1) {
            let on = select(square.x, square.y, i % LINED_WORDS != 0);
            let share = lined_share(lined_high[i], lined_low[i], ask) & (lined_parts[i].w | any) & on;
            let high = countOneBits(lined_counts[2 * i] & vec4<u32>(share)) << vec4<u32>(7u, 6u, 5u, 4u);
            let low = countOneBits(lined_counts[2 * i + 1] & vec4<u32>(share)) << vec4<u32>(3u, 2u, 1u, 0u);
            let both = high + low;
            sum += both.x + both.y + both.z + both.w;
            count += countOneBits(share);
          }
          made[channel] = (middle << 8u) | ((sum + count / 2u) / count);
        }
      }
    }
    if (puts) {
      let alpha = select(own_alpha, made.w, with_alpha);
      put = vec4<u32>(blend_mul(made.x, alpha), blend_mul(made.y, alpha), blend_mul(made.z, alpha), alpha);
    }
  }
  held_write(at.x, at.y, put);
}

// Which of a channel's bits a word of `high`'s or `low`'s has any of.
fn lined_bits_of(high: vec4<u32>, low: vec4<u32>) -> u32 {
  let a = select(vec4<u32>(0u), vec4<u32>(128u, 64u, 32u, 16u), high != vec4<u32>(0u));
  let b = select(vec4<u32>(0u), vec4<u32>(8u, 4u, 2u, 1u), low != vec4<u32>(0u));
  return a.x | a.y | a.z | a.w | b.x | b.y | b.z | b.w;
}
