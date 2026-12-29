// The laws that lay a whole picture elsewhere (colour.rs) — fx Offset,
// Mirror, Corner Pin and Magnify —: a pixel is read where one map lands it
// (shared/resample_place.wgsl), between the four pixels it falls between,
// premultiplied, and nothing where nothing lies — or, where a pixel takes in
// more than one of them, the mean of as many such places spread over it.
//
// ↩️Till 2026-12-26 it said 「as After Effects makes a corner pin smaller (🔬AE
// 2027, 2026-12-24, card what-moves-the-pixels-joins-the-fx-list: 2 by 2 at a
// half's size, under 1 of 255 at the rms)」 (card effects-made-our-own-way).
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words and the map from it
// (`PlacedPicture`), and `effects::placed_words` holds them to what the sums
// here do. The words, i32s all but the fifth and the last four:
//   0…3    the paper's left, top, right and bottom
//   4      how it goes (the bits below)
//   5…8    the pixels it lays, their left, top, right and bottom: the map is
//          from those, their first pixel its first
//   9, 10  a point of the line it lays past, from the first pixel's middle,
//          or the lens' middle, across and down, 1024 to the pixel
//   11, 12 the way out of the line, 65536 long
//   13     how far from the lens' middle its table begins, 1024 to the pixel
//   14     how many steps of that a pixel is, 2^24 to one (soft_taken)
//   15     whether it is a square, as far across and down (1), or a disc (0)
//   16     how much of the lens is laid, of 65535
//   17     the blend it is laid by (blend.wgsl's), or by itself, the picture
//          gone (PLACED_ALONE)
// The table is the map's words (resample_map), then how much of a pixel the
// lens takes, by how far from its middle that lies — a square's across, and
// down as much.
//
// Needs shared/wide.wgsl, soft.wgsl, shared/resample_place.wgsl and
// round.wgsl before it.

// Its two low bits say what is read past the paper (round.wgsl's `past`).
const PLACED_READS: u32 = 3u;
// Only past the line is it laid, and only in the lens: every other pixel is
// as it was — where neither is, nothing.
const PLACED_PAST: u32 = 4u;
const PLACED_LENS: u32 = 8u;
// The map lands nothing anywhere (`ResampleMap::facing`).
const PLACED_NOWHERE: u32 = 16u;

const PLACED_ALONE: u32 = 32u;

// How many source pixels a pixel may be wide for one place to stand for it,
// Q.16: a pixel and a half — over one turned to its diagonal's √2.
const PLACED_ONE_TAP: u32 = 98304u;

fn placed_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

fn placed_map() -> ResampleMap {
  return resample_map(array<u32, RESAMPLE_MAP_WORDS>(
    table_word(0u), table_word(1u), table_word(2u), table_word(3u),
    table_word(4u), table_word(5u), table_word(6u), table_word(7u),
    table_word(8u), table_word(9u), table_word(10u), table_word(11u),
    table_word(12u), table_word(13u), table_word(14u), table_word(15u),
  ));
}

// The picture at `place`, Q.16 as resample_locate lands one.
fn placed_between(place: vec2<i32>) -> vec4<u32> {
  return round_between((place + 32) >> vec2<u32>(6u), law_word(4u) & PLACED_READS);
}

// How far from a pixel's middle its `tap` of 2^`halved` lies, Q.16.
fn placed_offset(tap: i32, halved: u32) -> i32 {
  return (2 * tap + 1 - (1i << halved)) << (15u - halved);
}

// What the map lands on the pixel at `at`, as wide as that is: one place, or
// 2, 4 or 8 a side.
fn placed_landed(at: vec2<i32>) -> vec4<u32> {
  let own = at - vec2<i32>(placed_word(5u), placed_word(6u));
  let map = placed_map();
  var point: ResamplePoint;
  if (!resample_locate(map, own.x, own.y, &point)) {
    return vec4<u32>(0u);
  }
  let wide = max(point.extent.x, point.extent.y);
  let halved = select(0u, 1u, wide > PLACED_ONE_TAP)
    + select(0u, 1u, wide > 2u * PLACED_ONE_TAP)
    + select(0u, 1u, wide > 4u * PLACED_ONE_TAP);
  if (halved == 0u) {
    return placed_between(vec2<i32>(point.u, point.v));
  }
  let taps = 1i << halved;
  var sum = vec4<u32>(0u);
  for (var j = 0; j < taps; j = j + 1) {
    let row = resample_row_move(map, point, placed_offset(j, halved));
    for (var i = 0; i < taps; i = i + 1) {
      var there: vec2<i32>;
      if (resample_moved(map, point, placed_offset(i, halved), row, &there)) {
        sum += placed_between(there);
      }
    }
  }
  return (sum + (1u << (2u * halved - 1u))) >> vec4<u32>(2u * halved);
}

// Whether `at` lies past the line.
fn placed_past(at: vec2<i32>) -> bool {
  let way = at * ROUND_PARTS - vec2<i32>(placed_word(9u), placed_word(10u));
  let past = wide_add(wide_mul_i32(way.x, placed_word(11u)), wide_mul_i32(way.y, placed_word(12u)));
  return wide_less(Wide(0u, 0u), past);
}

// How much of a pixel `far` from the lens' middle it takes, of 65535.
fn placed_taken(far: i32) -> u32 {
  return soft_taken(RESAMPLE_MAP_WORDS, far - placed_word(13u), law_word(14u));
}

// How much of the pixel at `at` the lens takes, of 65535, by its middle.
fn placed_in_lens(at: vec2<i32>) -> u32 {
  let middle = at * ROUND_PARTS + ROUND_PARTS / 2;
  let way = abs(middle - vec2<i32>(placed_word(9u), placed_word(10u)));
  if (law_word(15u) != 0u) {
    return blend_mul(placed_taken(way.x), placed_taken(way.y));
  }
  return placed_taken(i32(wide_isqrt(wide_add(wide_mul_i32(way.x, way.x), wide_mul_i32(way.y, way.y)))));
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn placed_at(at: vec2<i32>) -> vec4<u32> {
  let how = law_word(4u);
  let first = vec2<i32>(placed_word(5u), placed_word(6u));
  let end = vec2<i32>(placed_word(7u), placed_word(8u));
  let lays = all(at >= first) & all(at < end) & ((how & PLACED_NOWHERE) == 0u);
  if ((how & PLACED_LENS) != 0u) {
    let taken = select(0u, blend_mul(placed_in_lens(at), law_word(16u)), lays);
    let was = held_apart(held_seen(at));
    if (taken == 0u) {
      return select(held_seen(at), vec4<u32>(0u), law_word(17u) == PLACED_ALONE);
    }
    let there = held_apart(placed_landed(at));
    let shown = vec4<u32>(there.xyz, blend_mul(there.w, taken));
    if (law_word(17u) == PLACED_ALONE) {
      return blend_premultiplied(shown);
    }
    return blend_premultiplied(blend_composite(law_word(17u), shown, was));
  }
  if (((how & PLACED_PAST) != 0u) & !(lays & placed_past(at))) {
    return held_seen(at);
  }
  if (!lays) {
    return vec4<u32>(0u);
  }
  return placed_landed(at);
}
