// fx Median of a small square (median.rs): what median.wgsl puts, in one
// pass — each pixel's middle found two bits at a time from the highest, by
// how many of the square's that share those before them have each of the
// four (Ataman, Aatre and Wong 1980; Danielsson, "Getting the median
// faster", 1981).
//
// What a workgroup's squares read is no wider than a word has bits: a line
// of it is a word for each bit of a channel, so a square's line is counted
// at once.
//
// ↩️A bit at a time, and pixel by pixel, till 2026-12-27: 263 ms over a
// canvas of 2340 × 1654 at 6 pixels on the Galaxy Tab S9 Ultra, and 442 at
// 8.
//
// Needs held.wgsl and median_span.wgsl before it.

// The paper; how far a square reaches, and whether the alpha is a channel
// as the others are, not the pixel's own.
@group(0) @binding(3) var<uniform> near: array<vec4<u32>, 2>;

// A workgroup's side (median.rs's NEAREST).
const NEAR_SIDE: i32 = 16;
const NEAR_GROUP: i32 = NEAR_SIDE * NEAR_SIDE;
// The most pixels a line of it is, its side and as far as a square reaches
// either way: a word's bits.
const NEAR_LINE: i32 = 32;

// The first eight bits of the pixels read, four at a time, eight fours a
// line: of each of the first four from the lowest, and in the half of a byte
// over it the one four higher, a pixel a bit and a channel a byte. A clear
// pixel has no colour: it is a white, past every middle there is.
var<workgroup> near_fours: array<vec4<u32>, 256>;
// The same, a line's together: each of a channel's eight bits from the
// highest, the line's first pixel in the lowest place of a word.
var<workgroup> near_bits: array<vec4<u32>, 256>;
// Which of a line's pixels are not clear.
var<workgroup> near_shown: array<atomic<u32>, NEAR_LINE>;
// The eight bits past the first, of what is handed in as a plane: a stored
// pixel is a byte a channel, whose two halves are the same.
var<workgroup> near_past: array<u32, 1024>;

fn near_bytes(word: u32) -> vec4<u32> {
  return (vec4<u32>(word) >> vec4<u32>(0u, 8u, 16u, 24u)) & vec4<u32>(255u);
}

fn near_word(bytes: vec4<u32>) -> u32 {
  return bytes.x | (bytes.y << 8u) | (bytes.z << 16u) | (bytes.w << 24u);
}

// The pixel at `at`, straight, 16 bits a channel: nothing past the tiles.
fn near_pixel(at: vec2<i32>) -> vec4<u32> {
  if (held_tile_word(at.x, at.y) < 0) {
    return vec4<u32>(0u);
  }
  return held_straight(at.x, at.y);
}

// Four pixels, a word each, turned about: a word for each of four bits of
// their bytes' halves, a pixel a bit.
fn near_turned(pixels: vec4<u32>) -> vec4<u32> {
  let far = ((pixels.xy >> vec2<u32>(2u)) ^ pixels.zw) & vec2<u32>(0x33333333u);
  let half = vec4<u32>(pixels.xy ^ (far << vec2<u32>(2u)), pixels.zw ^ far);
  let by = ((half.xz >> vec2<u32>(1u)) ^ half.yw) & vec2<u32>(0x55555555u);
  let low = half.xz ^ (by << vec2<u32>(1u));
  let high = half.yw ^ by;
  return vec4<u32>(low.x, high.x, low.y, high.y);
}

// The bits found of a middle, two at a time: all of a word where the bit is
// 0, for what is turned by it is 1 where a pixel has the same.
struct NearFound {
  first: array<vec4<u32>, 2>,
  second: array<vec4<u32>, 2>,
  third: array<vec4<u32>, 2>,
  last: array<vec4<u32>, 2>,
}

// Which pixels of the line whose bits begin at `line` share the first `done`
// bits found.
fn near_share(line: i32, done: i32, found: NearFound) -> vec4<u32> {
  var share = vec4<u32>(0xffffffffu);
  if (done > 0) {
    share &= (near_bits[line] ^ found.first[0]) & (near_bits[line + 1] ^ found.first[1]);
  }
  if (done > 2) {
    share &= (near_bits[line + 2] ^ found.second[0]) & (near_bits[line + 3] ^ found.second[1]);
  }
  if (done > 4) {
    share &= (near_bits[line + 4] ^ found.third[0]) & (near_bits[line + 5] ^ found.third[1]);
  }
  if (done > 6) {
    share &= (near_bits[line + 6] ^ found.last[0]) & (near_bits[line + 7] ^ found.last[1]);
  }
  return share;
}

@compute @workgroup_size(NEAR_SIDE, NEAR_SIDE)
fn near_run(
  @builtin(workgroup_id) id: vec3<u32>,
  @builtin(local_invocation_id) here: vec3<u32>,
  @builtin(local_invocation_index) index: u32,
) {
  let reach = i32(near[1].x);
  let side = NEAR_SIDE + 2 * reach;
  let first = vec2<i32>(held.grid_x0, held.grid_y0) + vec2<i32>(held_group(id).xy) * NEAR_SIDE;
  let corner = first - vec2<i32>(reach);
  let finer = held.source_tiles != 1u;
  if (index < u32(NEAR_LINE)) {
    atomicStore(&near_shown[index], 0u);
  }
  workgroupBarrier();
  let fours = (side + 3) / 4;
  for (var i = i32(index); i < side * fours; i = i + NEAR_GROUP) {
    let line = i / fours;
    let four = i % fours;
    var pixels = vec4<u32>(0u);
    var shown = 0u;
    for (var on = 0; on < 4; on = on + 1) {
      let seen = near_pixel(corner + vec2<i32>(4 * four + on, line));
      let clear = seen.w == 0u;
      let pixel = select(seen, vec4<u32>(65535u, 65535u, 65535u, 0u), clear);
      let word = near_word(pixel >> vec4<u32>(8u));
      pixels = select(pixels, vec4<u32>(word), vec4<i32>(0, 1, 2, 3) == vec4<i32>(on));
      shown |= select(1u, 0u, clear) << u32(on);
      if (finer) {
        near_past[NEAR_LINE * line + 4 * four + on] = near_word(pixel & vec4<u32>(255u));
      }
    }
    near_fours[8 * line + four] = near_turned(pixels);
    atomicOr(&near_shown[line], shown << u32(4 * four));
  }
  workgroupBarrier();
  for (var i = i32(index); i < 8 * side; i = i + NEAR_GROUP) {
    let line = i & ~7;
    let bit = 7u - (u32(i) & 7u);
    var bits = vec4<u32>(0u);
    for (var four = 0; four < fours; four = four + 1) {
      let halves = near_fours[line + four][bit & 3u] >> (bit & 4u);
      bits |= near_bytes(halves & 0x0f0f0f0fu) << vec4<u32>(u32(4 * four));
    }
    near_bits[i] = bits;
  }
  workgroupBarrier();
  let place = vec2<i32>(here.xy);
  let at = first + place;
  let own_alpha = held_straight(at.x, at.y).w;
  let with_alpha = near[1].y != 0u;
  var put = vec4<u32>(0u);
  if ((own_alpha != 0u) | with_alpha) {
    let paper = vec4<i32>(near[0]);
    let across = median_span(at.x, reach, paper.x, paper.z) - vec2<i32>(corner.x);
    let down = median_span(at.y, reach, paper.y, paper.w) - vec2<i32>(corner.y);
    let wide = u32(across.y - across.x);
    let square = ((1u << wide) - 1u) << u32(across.x);
    var shown = 0u;
    for (var y = down.x; y < down.y; y = y + 1) {
      shown += countOneBits(atomicLoad(&near_shown[y]) & square);
    }
    let all = wide * u32(down.y - down.x);
    // How far the middle is into those that share its bits so far.
    var rank = (max(vec4<u32>(shown, shown, shown, all), vec4<u32>(1u)) - 1u) / 2u;
    var middle = vec4<u32>(0u);
    var found: NearFound;
    for (var done = 0; done < 8; done = done + 2) {
      // How many of those have their next two bits at 0, at 1 or under, and
      // at 2 or under.
      var none = vec4<u32>(0u);
      var one = vec4<u32>(0u);
      var two = vec4<u32>(0u);
      for (var y = down.x; y < down.y; y = y + 1) {
        let share = near_share(8 * y, done, found) & vec4<u32>(square);
        let high = near_bits[8 * y + done];
        let low = near_bits[8 * y + done + 1];
        none += countOneBits(share & ~(high | low));
        one += countOneBits(share & ~high);
        two += countOneBits(share & ~(high & low));
      }
      let past_none = rank >= none;
      let past_one = rank >= one;
      let past_two = rank >= two;
      let low = (past_none & !past_one) | past_two;
      middle = (middle << vec4<u32>(2u))
        | select(vec4<u32>(0u), vec4<u32>(2u), past_one)
        | select(vec4<u32>(0u), vec4<u32>(1u), low);
      rank -= select(select(select(vec4<u32>(0u), none, past_none), one, past_one), two, past_two);
      let turns = array<vec4<u32>, 2>(
        select(vec4<u32>(0xffffffffu), vec4<u32>(0u), past_one),
        select(vec4<u32>(0xffffffffu), vec4<u32>(0u), low),
      );
      if (done == 0) {
        found.first = turns;
      } else if (done == 2) {
        found.second = turns;
      } else if (done == 4) {
        found.third = turns;
      } else {
        found.last = turns;
      }
    }
    var made = middle * 257u;
    if (finer) {
      var count = vec4<u32>(0u);
      var sum = vec4<u32>(0u);
      for (var y = down.x; y < down.y; y = y + 1) {
        let shows = atomicLoad(&near_shown[y]);
        let share = near_share(8 * y, 8, found) & vec4<u32>(shows, shows, shows, 0xffffffffu) & vec4<u32>(square);
        count += countOneBits(share);
        for (var x = across.x; x < across.y; x = x + 1) {
          let past = near_bytes(near_past[NEAR_LINE * y + x]);
          sum += past * ((share >> vec4<u32>(u32(x))) & vec4<u32>(1u));
        }
      }
      made = (middle << vec4<u32>(8u)) | ((sum + count / 2u) / count);
    }
    let alpha = select(own_alpha, made.w, with_alpha);
    put = vec4<u32>(blend_mul(made.x, alpha), blend_mul(made.y, alpha), blend_mul(made.z, alpha), alpha);
  }
  held_write(at.x, at.y, put);
}
