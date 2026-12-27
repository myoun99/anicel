// The picture laid over and over, smaller — fx Motion Tile —: a wall of
// tiles, the paper's own picture in each, and a pixel the mean of what it
// covers of them, premultiplied.
//
// Each column of tiles is pushed down as much past the one before it — or
// each row to the right — so a wall runs in even steps, and pushed by half a
// tile lies as bricks do.
//
// ↩️Till 2026-12-28 every other one was pushed and the ones between lay
// still, as After Effects 2027's had been seen to do, which no source said
// (🗣️유저 12-28: every such effect set up anew — card effects-made-our-own-
// way-Q1). The mean and the wall itself are what a wall of tiles is.
//
// The wall is told as it lies in the picture's own pixels, unfolded: tile
// after tile of the paper's, the first — where the tile's middle was put —
// from 0 on, and a pixel covers so many of them.
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words from it
// (`TiledWall`), and `effects::tiled_words` holds them to what the sums here
// do. The words:
//   0…3    the paper's left, top, right and bottom, i32s
//   4      how it goes (the bits below)
//   5, 6   how many of the picture's pixels one covers across, 2^24 to the
//          pixel, its low word first, and 7, 8 down
//   9, 10  where on the wall the canvas' pixel 0 begins, across, as those,
//          and 11, 12 down: signed
//   13, 14 how far each column of tiles is pushed down past the one before
//          it, as those: signed — or, by its bit, each row to the right
//   15…18  what is laid of the wall, its left, top, right and bottom, 1024
//          to the pixel, i32s: a pixel a side runs through is that share
//          there
//
// Needs shared/wide.wgsl and round.wgsl before it.

// Every other tile is turned over, across and down.
const TILED_MIRRORS: u32 = 1u;
// Rows are pushed, not columns.
const TILED_ROWS: u32 = 2u;

const TILED_PIXEL_BITS: u32 = 24u;
// How many of the picture's pixels a pixel is the mean of at the most, a
// side: all it covers while that is seven, however it lies; so many places
// spread evenly over it past that.
const TILED_TAPS: u32 = 8u;

fn tiled_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

fn tiled_pair(at: u32) -> Wide {
  return Wide(law_word(at), law_word(at + 1u));
}

// What a pixel that begins at `place` and covers `wide` takes for its `tap`:
// a pixel of the wall, and how much of it, 1024 at all of one.
fn tiled_tap(place: Wide, wide: Wide, tap: u32) -> vec2<i32> {
  if ((wide.y != 0u) | (wide.x > (TILED_TAPS - 1u) << TILED_PIXEL_BITS)) {
    let there = wide_add(place, wide_shr(wide_by_u32(wide, 2u * tap + 1u), 4u));
    return vec2<i32>(bitcast<i32>(wide_shr(there, TILED_PIXEL_BITS).x), 1024);
  }
  let first = bitcast<i32>(wide_shr(place, TILED_PIXEL_BITS).x);
  let begins = place.x & ((1u << TILED_PIXEL_BITS) - 1u);
  let from_here = max(begins, tap << TILED_PIXEL_BITS);
  let to_here = min(begins + wide.x, (tap + 1u) << TILED_PIXEL_BITS);
  let taken = (max(to_here, from_here) - from_here + 8192u) >> 14u;
  return vec2<i32>(first + i32(tap), i32(taken));
}

// Which of a paper's `size` pixels the wall's one at `at` is, and which of
// its tiles it lies in, from the first.
fn tiled_in(at: i32, size: i32) -> vec2<i32> {
  let tile = at / size - select(0, 1, at % size < 0);
  let own = at - tile * size;
  let turned = ((tile & 1) == 1) & ((law_word(4u) & TILED_MIRRORS) != 0u);
  return vec2<i32>(select(own, size - 1 - own, turned), tile);
}

// How much of the pixel at `at` is laid, of 65535.
fn tiled_laid(at: vec2<i32>) -> u32 {
  let first = max(at * ROUND_PARTS, vec2<i32>(tiled_word(15u), tiled_word(16u)));
  let end = min((at + 1) * ROUND_PARTS, vec2<i32>(tiled_word(17u), tiled_word(18u)));
  let covers = vec2<u32>(max(end - first, vec2<i32>(0)));
  return min((covers.x * covers.y) >> 4u, W_ONE);
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn tiled_at(at: vec2<i32>) -> vec4<u32> {
  let laid = tiled_laid(at);
  if (laid == 0u) {
    return vec4<u32>(0u);
  }
  let paper = vec4<i32>(colour_words[0]);
  let size = paper.zw - paper.xy;
  // The tiles pushed are told by the side that is not: columns by where they
  // lie across, rows by down.
  let rows = (law_word(4u) & TILED_ROWS) != 0u;
  let across = tiled_pair(5u);
  let down = tiled_pair(7u);
  let from_left = wide_add(tiled_pair(9u), wide_mul(across, wide(at.x)));
  let from_top = wide_add(tiled_pair(11u), wide_mul(down, wide(at.y)));
  let covers = select(across, down, rows);
  let other = select(down, across, rows);
  let place = select(from_left, from_top, rows);
  let beside = select(from_top, from_left, rows);
  let pushed = tiled_pair(13u);
  var sum = vec4<u32>(0u);
  var whole = 0u;
  for (var i = 0u; i < TILED_TAPS; i = i + 1u) {
    let tap = tiled_tap(place, covers, i);
    if (tap.y == 0) {
      continue;
    }
    let own = tiled_in(tap.x, select(size.x, size.y, rows));
    let begins = wide_sub(beside, wide_mul(pushed, wide(own.y)));
    // Under 2^16 · 7 · 1024 and what rounding adds, a u32 with room.
    var line = vec4<u32>(0u);
    var all = 0u;
    for (var j = 0u; j < TILED_TAPS; j = j + 1u) {
      let next = tiled_tap(begins, other, j);
      if (next.y == 0) {
        continue;
      }
      let along = tiled_in(next.x, select(size.y, size.x, rows)).x;
      let there = select(vec2<i32>(own.x, along), vec2<i32>(along, own.x), rows);
      line += held_seen(paper.xy + there) * u32(next.y);
      all += u32(next.y);
    }
    sum += ((line + all / 2u) / all) * u32(tap.y);
    whole += u32(tap.y);
  }
  let mean = (sum + whole / 2u) / whole;
  return vec4<u32>(blend_mul(mean.x, laid), blend_mul(mean.y, laid), blend_mul(mean.z, laid), blend_mul(mean.w, laid));
}
