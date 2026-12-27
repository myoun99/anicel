// How much of a pixel a wipe leaves, by where on the paper it lies — fx
// Linear Wipe, Radial Wipe, Venetian Blinds and Iris Wipe: what it hides is
// what lies past a line, in a sector, in stripes or in a star, a pixel an
// edge crosses by how much of it lies past that (`WipeShape` has whose).
//
// ↩️By how far past it its middle lies alone till 2026-12-28, which is as
// much of it only where the edge runs along the pixels.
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
//   13, 14 the way's two shares (`wipe_past`), and 15, 16 the other's
// The table is the star's: for each half of a corner, clockwise from its
// first, which way it begins, which way lies past its edge, 65536 at once,
// how far that edge lies from the middle, 1024 to the pixel, and that way's
// two shares. The shares are `effects::wipe_shares`'.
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
// The numbers of a half of a corner.
const WIPE_HALF: u32 = 7u;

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

// Both of two shares of a pixel.
fn wipe_both(a: u32, b: u32) -> u32 {
  return (a * b + 32767u) / 65535u;
}

// An edge: which way lies past it, and what `wipe_past` takes of that.
struct WipeEdge {
  way: vec2<i32>,
  shares: vec2<u32>,
}

// How much of a pixel lies past an edge its middle is `far` past, of 65535:
// the area of the square there (Catmull, "A hidden-surface algorithm with
// anti-aliasing", 1978). The lesser side of the edge is a triangle where that
// leaves the square by two sides that meet, its area as the square of how
// far its corner lies past the edge, and a trapezoid where by two that do
// not, as how far off the middle that runs.
//
// The edge's first share is the triangle's, 65535 of 8 times how far the way
// goes across times down, 2^34 to one, and its second the trapezoid's, 65535
// of twice the more of the two, 2^31 to one.
fn wipe_past(far: i32, edge: WipeEdge) -> u32 {
  let steep = abs(edge.way);
  let most = max(steep.x, steep.y);
  let least = min(steep.x, steep.y);
  // Twice as far as that is, 65536 to the pixel.
  let off = min(abs(far), 1024) * 128;
  let corner = u32(max(most + least - off, 0));
  let triangle = wide_round(wide_by_u32(wide_mul_u32(corner, corner), edge.shares.x), 34u).x;
  let trapezoid = wide_round(wide_mul_u32(u32(max(most - off, 0)), edge.shares.y), 31u).x;
  let lesser = min(select(triangle, trapezoid, off <= most - least), 32768u);
  return select(lesser, 65535u - lesser, far > 0);
}

// How much lies past both of two edges a pixel lies past so much of each: no
// more than the lesser, and no less than the two are over one (Fréchet's
// bounds, 1951) — the one where they run side by side and `facing` alike,
// 65536 at once, the other where away from each other, as the two of a thin
// sector do, and where they are square to each other the one's share of the
// other's.
fn wipe_meet(a: u32, b: u32, facing: i32) -> u32 {
  let square = i32(wipe_both(a, b));
  let end = i32(select(max(a + b, 65535u) - 65535u, min(a, b), facing > 0));
  return u32(square + (((end - square) * min(abs(facing), 65536) + 32768) >> 16u));
}

// How much of a pixel `along` from where a stripe begins the stripes hide,
// they and what is left beside them `each` together, `hidden` of it: what
// lies past where one begins and not past where it ends, of the one it lies
// in and the ones either side. None is under a pixel, and an edge reaches no
// farther than 0.71 of one.
fn wipe_stripes(along: i32, each: i32, hidden: i32, edge: WipeEdge) -> u32 {
  let on = along - (along / each - select(0, 1, along % each < 0)) * each;
  var sum = 0;
  for (var one = -1; one <= 1; one = one + 1) {
    let far = on - one * each;
    sum += i32(wipe_past(far, edge)) - i32(wipe_past(far - hidden, edge));
  }
  return u32(clamp(sum, 0, 65535));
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
    at = select(at, next, (next < corners) & wipe_clockwise(wipe_told((first + next) * WIPE_HALF), place));
  }
  let half = (first + at) * WIPE_HALF;
  let edge = WipeEdge(wipe_told(half + 2u), bitcast<vec2<u32>>(wipe_told(half + 5u)));
  return wipe_past(bitcast<i32>(table_word(half + 4u)) - wipe_along(place, edge.way), edge);
}

// How much of the pixel at `at` is left, of 65535.
fn wipe_left(at: vec2<i32>) -> u32 {
  let on = clamp(at, wipe_pair(2u), wipe_pair(4u) - 1);
  let middle = on * 1024 - wipe_pair(6u) + 512;
  let edge = WipeEdge(wipe_pair(8u), vec2<u32>(law_word(13u), law_word(14u)));
  let other = WipeEdge(wipe_pair(10u), vec2<u32>(law_word(15u), law_word(16u)));
  switch law_word(0u) {
    case WIPE_LINE: {
      return 65535u - wipe_past(wipe_along(middle, edge.way), edge);
    }
    case WIPE_SECTOR: {
      let first = wipe_past(wipe_along(middle, edge.way), edge);
      let last = wipe_past(wipe_along(middle, other.way), other);
      let facing = wipe_along(edge.way, other.way);
      if (law_word(12u) == 0u) {
        return 65535u - wipe_meet(first, last, facing);
      }
      return wipe_meet(65535u - first, 65535u - last, facing);
    }
    case WIPE_STRIPES: {
      return 65535u - wipe_stripes(wipe_along(middle, edge.way), other.way.x, other.way.y, edge);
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
