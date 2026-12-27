// fx Compound Blur (compound.rs): each pixel laid by a Gaussian of its own,
// as wide as another row is bright there — `sigma` of a pixel at the most, by
// told.wgsl's `told_bright`.
//
// A wide one is laid over the picture made smaller: halved again and again,
// premultiplied (Burt and Adelson, "The Laplacian pyramid as a compact image
// code", 1983), the level a pixel reads picked by how wide its own is
// (Williams, "Pyramidal parametrics", 1983). What the halving blurred by
// already is taken from what is left to lay, variance from variance, so what
// is laid is that wide and no wider, and one level goes on where the one
// before it leaves off:
//   each texel of the five by five about it, by 1, 4, 6, 4 and 1 a way, one
//   whose texels lie 2^k pixels apart is blurred by a variance of
//   (4^k - 1) / 3;
//   the least left to lay by is seven twelfths of a texel's square, so level
//   k is read from a variance of 11 · 4^k / 12 - 1 / 3 on: the least that
//   leaves of a line a pixel wide less than a hundredth of white by where
//   between the texels it lay.
// The most left is then ten thirds, the picture itself read up to that too,
// and eleven texels a way hold three of its sigmas.
//
// The levels are counted from the paper's corner, so a part of a picture
// halves as the whole of it does. Nothing lies past them.
//
// ↩️A draft of it, never landed, was held to seventeen of After Effects
// 2027's (2026-12-25, card what-another-row-tells-joins-the-fx-list), its
// levels weighed and picked as those were. This is another formula (card
// effects-made-our-own-way).
//
// Needs what told.wgsl does, that, and held.wgsl.

const COMPOUND_LEVELS: u32 = 10u;

struct Compound {
  // The paper's first pixel.
  corner: vec2<i32>,
  // The most a pixel is blurred by, 65536ths of a pixel, and whether it is
  // where the row is dark (1).
  sigma: u32,
  inverts: u32,
  // The level a pass halves into, from 1 on.
  into: u32,
  compound_pad0: u32,
  compound_pad1: u32,
  compound_pad2: u32,
  // Where each level lies among them all: its first texel across and down —
  // i32s —, how many it has across, and down 16 bits up, and its first word.
  // ⛔No struct of its own: an Adreno read the fields of an array of them
  // wrong in a uniform (메인PC 검증 2026-12-26).
  at: array<vec4<u32>, COMPOUND_LEVELS>,
}

@group(0) @binding(3) var<uniform> compound: Compound;
// The tiles of the row that tells it.
@group(0) @binding(4) var<storage, read> compound_row: array<u32>;
// The levels one after another, two words a texel: as they are made, and as
// they are read.
@group(0) @binding(5) var<storage, read_write> compound_made: array<u32>;
@group(0) @binding(6) var<storage, read> compound_held: array<u32>;

fn told_word(at: u32) -> u32 {
  return compound_row[at];
}

fn compound_size(level: vec4<u32>) -> vec2<u32> {
  return vec2<u32>(level.z & 0xffffu, level.z >> 16u);
}

// Where `texel` of `level`, one it has, begins among the words of them all.
fn compound_word(level: vec4<u32>, texel: vec2<i32>) -> u32 {
  let place = vec2<u32>(texel - bitcast<vec2<i32>>(level.xy));
  return level.w + (place.y * (level.z & 0xffffu) + place.x) * 2u;
}

// `texel` of the level over the one a pass halves into: nothing where there is
// none.
fn compound_above(texel: vec2<i32>) -> vec4<u32> {
  if (compound.into == 1u) {
    return held_seen(compound.corner + texel);
  }
  let level = compound.at[compound.into - 2u];
  if (any(vec2<u32>(texel - bitcast<vec2<i32>>(level.xy)) >= compound_size(level))) {
    return vec4<u32>(0u);
  }
  let word = compound_word(level, texel);
  return blend_unpack16(vec2<u32>(compound_made[word], compound_made[word + 1u]));
}


// The weights of five texels a way, of 16.
fn compound_sixteenths(way: i32) -> u32 {
  return select(select(1u, 4u, abs(way) == 1), 6u, way == 0);
}

@compute @workgroup_size(8, 8)
fn compound_half(@builtin(global_invocation_id) here: vec3<u32>) {
  let level = compound.at[compound.into - 1u];
  let place = held_id(here).xy;
  if (any(place >= compound_size(level))) {
    return;
  }
  let texel = bitcast<vec2<i32>>(level.xy) + vec2<i32>(place);
  var sum = vec4<u32>(0u);
  for (var y = -2; y <= 2; y = y + 1) {
    for (var x = -2; x <= 2; x = x + 1) {
      sum += compound_above(2 * texel + vec2<i32>(x, y)) * (compound_sixteenths(x) * compound_sixteenths(y));
    }
  }
  let word = compound_word(level, texel);
  let pair = blend_pack16((sum + 128u) >> vec4<u32>(8u));
  compound_made[word] = pair.x;
  compound_made[word + 1u] = pair.y;
}

// How wide the Gaussian of the pixel `at` is, 65536ths of a pixel.
fn compound_sigma(at: vec2<i32>) -> u32 {
  let bright = told_bright(at);
  let told = select(bright, 65535u - bright, compound.inverts == 1u);
  let whole = compound.sigma >> 16u;
  // 65536 of its whole pixels are 65535 of them and one more.
  return whole * told + blend_mul(whole, told) + blend_mul(compound.sigma & 65535u, told);
}

// A third, 2^28 at one.
const COMPOUND_THIRD: u32 = 89478485u;

// The level a Gaussian of `sigma` is laid over, and how fast what is left of
// it there falls: by half, 2^-11 of as often as the square of a texel's way
// goes into this.
fn compound_asks(sigma: u32) -> vec2<u32> {
  // How often it is halved until it is under two pixels, and its variance
  // then, 2^28 at one: under four.
  let halved = max(firstLeadingBit(sigma | 1u), 16u) - 16u;
  let over = sigma >> (halved + 1u);
  let variance = (over * over) >> 2u;
  // A third of a pixel's square more; and eleven thirds of a texel's are
  // 11 / 12 of a texel's of the next level.
  let all = variance + (COMPOUND_THIRD >> (2u * halved));
  let next = select(0u, 1u, all >= 11u * COMPOUND_THIRD);
  let level = halved + next;
  let left = (all >> (2u * next)) - COMPOUND_THIRD;
  // log2(e) / 2 over it; of so little that a pixel on is less than a 65536th
  // it is as good as none.
  return vec2<u32>(level, min(96817625u / max(left >> 12u, 1u), 20u << 11u));
}

// 2^-`power`, 65535 at none, `power` 2^23 at one: the part of it by the four
// powers that go through it at none, at one and at Chebyshev's three between,
// to three 65536ths.
fn compound_falls(power: vec4<u32>) -> vec4<u32> {
  let part = (power >> vec4<u32>(7u)) & vec4<u32>(65535u);
  let fourth = 3492u - ((448u * part) >> vec4<u32>(16u));
  let third = 15698u - ((fourth * part) >> vec4<u32>(16u));
  let second = 45422u - ((third * part) >> vec4<u32>(16u));
  return (65535u - ((second * part) >> vec4<u32>(16u))) >> min(power >> vec4<u32>(23u), vec4<u32>(31u));
}

// What the eleven texels a way weigh, 65536 between them: of the five before
// the middle one the four nearest it, the nearest first, those of the five
// after it, the farthest before and after, and the middle one.
struct CompoundWay {
  before: vec4<u32>,
  after: vec4<u32>,
  ends: vec2<u32>,
  middle: u32,
}

// `past` is how far past the middle one the pixel lies, 1024ths of a texel.
fn compound_way(past: i32, falls: u32) -> CompoundWay {
  let whole = vec4<i32>(1024, 2048, 3072, 4096);
  let before = compound_weighs(whole + past, falls);
  let after = compound_weighs(whole - past, falls);
  let rest = compound_weighs(vec4<i32>(past, 5120 + past, 5120 - past, 5120 - past), falls);
  let sum = dot(before + after, vec4<u32>(1u)) + rest.x + rest.y + rest.z;
  // Each its part of 65536, and what they fall short to the middle one.
  let share = 0xffffffffu / sum;
  let shares = (before * share) >> vec4<u32>(16u);
  let others = (after * share) >> vec4<u32>(16u);
  let ends = (rest.yz * share) >> vec2<u32>(16u);
  return CompoundWay(shares, others, ends, 65536u - dot(shares + others, vec4<u32>(1u)) - ends.x - ends.y);
}

// What a texel weighs that lies `far` from the pixel, 1024ths of one: 65535
// where it lies there. Its square is 2^12 at one, and 25 of them the most of
// a pixel, which lies past none: under 2^32 by the most it falls by.
fn compound_weighs(far: vec4<i32>, falls: u32) -> vec4<u32> {
  return compound_falls(((vec4<u32>(far * far) + 128u) >> vec4<u32>(8u)) * falls);
}

// A pixel of the picture, or a texel of a level whose words begin at `word`.
fn compound_read(level: u32, texel: vec2<i32>, word: u32, on: i32) -> vec4<u32> {
  if (level == 0u) {
    return held_seen(compound.corner + texel + vec2<i32>(on, 0));
  }
  let first = u32(i32(word) + 2 * on);
  return blend_unpack16(vec2<u32>(compound_held[first], compound_held[first + 1u]));
}

// The eleven texels across about `texel`.
fn compound_line(level: u32, texel: vec2<i32>, way: CompoundWay) -> vec4<u32> {
  let word = compound_word(compound.at[max(level, 1u) - 1u], texel);
  let sum = compound_read(level, texel, word, 0) * way.middle
    + compound_read(level, texel, word, -1) * way.before.x + compound_read(level, texel, word, 1) * way.after.x
    + compound_read(level, texel, word, -2) * way.before.y + compound_read(level, texel, word, 2) * way.after.y
    + compound_read(level, texel, word, -3) * way.before.z + compound_read(level, texel, word, 3) * way.after.z
    + compound_read(level, texel, word, -4) * way.before.w + compound_read(level, texel, word, 4) * way.after.w
    + compound_read(level, texel, word, -5) * way.ends.x + compound_read(level, texel, word, 5) * way.ends.y;
  return (sum + 32768u) >> vec4<u32>(16u);
}

// The two lines `far` over and under the middle one's.
fn compound_lines(level: u32, texel: vec2<i32>, far: i32, way: CompoundWay, weigh: vec2<u32>) -> vec4<u32> {
  if ((weigh.x | weigh.y) == 0u) {
    return vec4<u32>(0u);
  }
  return compound_line(level, texel - vec2<i32>(0, far), way) * weigh.x
    + compound_line(level, texel + vec2<i32>(0, far), way) * weigh.y;
}

@compute @workgroup_size(8, 8)
fn compound_lay(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = held_id(here).xy;
  if (any(place >= vec2<u32>(held.grid_columns, held.grid_rows) * TILE_SIDE)) {
    return;
  }
  let at = vec2<i32>(held.grid_x0, held.grid_y0) + vec2<i32>(place);
  let asks = compound_asks(compound_sigma(at));
  let level = asks.x;
  let from_corner = at - compound.corner;
  let texel = (from_corner + ((1 << level) >> 1u)) >> vec2<u32>(level);
  let past = ((from_corner - (texel << vec2<u32>(level))) << vec2<u32>(10u)) >> vec2<u32>(level);
  let across = compound_way(past.x, asks.y);
  let down = compound_way(past.y, asks.y);
  let sum = compound_line(level, texel, across) * down.middle
    + compound_lines(level, texel, 1, across, vec2<u32>(down.before.x, down.after.x))
    + compound_lines(level, texel, 2, across, vec2<u32>(down.before.y, down.after.y))
    + compound_lines(level, texel, 3, across, vec2<u32>(down.before.z, down.after.z))
    + compound_lines(level, texel, 4, across, vec2<u32>(down.before.w, down.after.w))
    + compound_lines(level, texel, 5, across, down.ends);
  held_write(at.x, at.y, (sum + 32768u) >> vec4<u32>(16u));
}
