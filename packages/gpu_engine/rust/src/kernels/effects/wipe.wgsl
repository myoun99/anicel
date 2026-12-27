// How much of a pixel a wipe leaves, by where on the paper it lies — fx
// Linear Wipe, Radial Wipe, Venetian Blinds and Iris Wipe: what it hides is
// what lies past a line, in a sector, in stripes or in a star, a pixel an
// edge crosses by how far past it its middle lies (`WipeShape` has whose).
//
// ↩️Till 2026-12-26 the four were 「After Effects' own (🔬AE 2027, 2026-12-23,
// card what-moves-the-pixels-joins-the-fx-list): what it hides is what lies
// past a line, in a sector, in stripes or in a star, a pixel an edge crosses
// as much as lies past it」 (card effects-made-our-own-way).
//
// ⛔NO WIPE IS DEFINED HERE — the app makes the words and the table from the
// effect (`WipeShape`), and `effects::wipe_words` holds them to what the
// sums here do. The words, i32s all but the first two:
//   0     what it hides (the four below)
//   1     whether it puts how much is left alone, black — for a blur to
//         soften, and `matte.wgsl` to lay the picture under — or the pixel,
//         that much of it
//   2…5   the paper's left, top, right and bottom
//   6, 7  a place on the line, the point the sector or the star is about, or
//         where a stripe begins: across and down, 1024 to the pixel
//   8, 9  which way lies past the line, or past the sector's first edge, or
//         the stripes follow each other: 65536 at once
//   10, 11 and past its other edge — or how wide a stripe and what is left
//         beside it are together, and how much of that is hidden, 1024 to
//         the pixel — or, 10, how many corners the star has
//   12    whether the sector is what lies past either edge (1) or both (0)
// The table is the star's: for each half of a corner, clockwise from its
// first, which way it begins, which way lies past its edge, 65536 at once,
// and how far that edge lies from the middle, 1024 to the pixel.
//
// 🚨PAST THE PAPER A PIXEL GOES AS THE PAPER'S NEAREST DOES (캔버스 베이스
// 2026-12-24): ink lies past it, and a wipe that is done hides that too; a
// feather blurs the edge repeated.
//
// A pixel lies at its middle. ↩️One of a stripe lay at its corner, a 16th of
// a pixel on: a blind stood half a pixel off the line and the sector that
// share its edge.
//
// Needs shared/wide.wgsl.

const WIPE_LINE: u32 = 0u;
const WIPE_SECTOR: u32 = 1u;
const WIPE_STRIPES: u32 = 2u;

fn wipe_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

fn wipe_pair(at: u32) -> vec2<i32> {
  return vec2<i32>(wipe_word(at), wipe_word(at + 1u));
}

fn wipe_told(at: u32) -> vec2<i32> {
  return vec2<i32>(bitcast<i32>(table_word(at)), bitcast<i32>(table_word(at + 1u)));
}

// How far `place` lies along `way`, 1024 to the pixel.
fn wipe_along(place: vec2<i32>, way: vec2<i32>) -> i32 {
  let sum = wide_add(wide_mul_i32(place.x, way.x), wide_mul_i32(place.y, way.y));
  return bitcast<i32>(wide_round(sum, 16u).x);
}

// How much of a pixel lies past an edge its middle is `far` past, of 65535.
fn wipe_past(far: i32) -> u32 {
  return (u32(clamp(far + 512, 0, 1024)) * 65535u + 512u) >> 10u;
}

// Both of two shares of a pixel.
fn wipe_both(a: u32, b: u32) -> u32 {
  return (a * b + 32767u) / 65535u;
}

// How much is hidden from where a stripe begins up to `along`, stripes and
// what is left beside them `each` together, `hidden` of it.
fn wipe_hidden(along: i32, each: i32, hidden: i32) -> i32 {
  let whole = along / each - select(0, 1, along % each < 0);
  return whole * hidden + min(along - whole * each, hidden);
}

// Whether `place` lies clockwise of `way`, within half a turn.
fn wipe_clockwise(way: vec2<i32>, place: vec2<i32>) -> bool {
  return !wide_negative(wide_sub(wide_mul_i32(way.x, place.y), wide_mul_i32(way.y, place.x)));
}

// How much of the star's middle side a pixel at `place` it hides: past the edge
// of the half corner it lies in.
fn wipe_star(place: vec2<i32>) -> u32 {
  let corners = law_word(10u);
  let first = select(corners, 0u, wipe_clockwise(wipe_told(0u), place));
  var at = 0u;
  for (var step = 8u; step > 0u; step >>= 1u) {
    let next = at + step;
    // Read past a star's last half too, which the table holds: a branch in
    // the loop would be one an Adreno has gone wrong by (way.wgsl's
    // `way_reads`).
    at = select(at, next, (next < corners) & wipe_clockwise(wipe_told((first + next) * 5u), place));
  }
  let half = (first + at) * 5u;
  return wipe_past(wipe_told(half + 4u).x - wipe_along(place, wipe_told(half + 2u)));
}

// How much of the pixel at `at` is left, of 65535.
fn wipe_left(at: vec2<i32>) -> u32 {
  let on = clamp(at, wipe_pair(2u), wipe_pair(4u) - 1);
  let middle = on * 1024 - wipe_pair(6u) + 512;
  let way = wipe_pair(8u);
  let other = wipe_pair(10u);
  switch law_word(0u) {
    case WIPE_LINE: {
      return 65535u - wipe_past(wipe_along(middle, way));
    }
    case WIPE_SECTOR: {
      let first = wipe_past(wipe_along(middle, way));
      let last = wipe_past(wipe_along(middle, other));
      if (law_word(12u) == 0u) {
        return 65535u - wipe_both(first, last);
      }
      return wipe_both(65535u - first, 65535u - last);
    }
    case WIPE_STRIPES: {
      let along = wipe_along(middle, way);
      let hidden = wipe_hidden(along + 512, other.x, other.y) - wipe_hidden(along - 512, other.x, other.y);
      return 65535u - (u32(hidden) * 65535u + 512u) / 1024u;
    }
    default: {
      return 65535u - wipe_star(middle);
    }
  }
}

// What a wipe puts at `at`: as much of `pixel` as it leaves — or how much
// that is alone.
fn wipe_at(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let left = wipe_left(at);
  if (law_word(1u) != 0u) {
    return vec4<u32>(0u, 0u, 0u, left);
  }
  return vec4<u32>(
    wipe_both(pixel.x, left),
    wipe_both(pixel.y, left),
    wipe_both(pixel.z, left),
    wipe_both(pixel.w, left),
  );
}
