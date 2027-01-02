// The law that draws a picture bent as a net of bicubic patches (colour.rs) —
// fx Warp's one, fx Mesh Warp's many —: a pixel is read from the place on the
// paper that is drawn where its middle lies, between the four pixels it falls
// between, premultiplied, and nothing where none is — or, where a pixel takes
// in more than one of them, the mean of as many such places spread over it, as
// placed.wgsl lays a picture smaller.
//
// ⛔NO PATCH IS DEFINED HERE — the app says the places they are drawn by
// (`core/warped_patch.dart`), and `warped.rs` finds where on the paper the
// middle of every so many-th pixel is drawn from, and how that way turns
// there: this reads between those. The words, i32s all but the last:
//   0…3   the paper's left, top, right and bottom
//   4…7   the pixels it lays, their left, top, right and bottom
//   8, 9  the first of the blocks known, across and down, 64 pixels a side
//         and counted from the canvas's own corner
//   10    how many of them lie in a row
// The table is two words for each block, row after row: where in the table
// its places begin, and how far apart they lie, 2^that pixels — or
// WARPED_NOTHING, where nothing is drawn. Its places are six i32s each, row
// after row, the last of either way the next block's first: where from the
// paper's corner, 1024 to the pixel, and how far the way across there, and
// the one down, leaves the straight one by the next place, both ways in one:
// half its turn, times how far apart they lie squared, 8192 to the pixel,
// less than 2^20 — or, the first of these WARPED_FOLDED, that nothing is drawn
// before the next ones: the patch turns over there, or is not near. Or that is
// WARPED_BY_PIXEL, where the net lies over itself (`warped/lapped.rs`), and the
// word after it how far on from its block's first place the pixels before the
// next ones begin, row after row and eight words each: where one is drawn
// from, and the ways from there to the pixel beside it and to the one under
// it, 8192 to the pixel — or WARPED_FOLDED, that nothing is drawn on it —; and
// how much of it is, of 65536, and how far on from that first place what the
// rest of it is drawn from is told, as it is — 0 where nothing is: an edge of
// the net goes through it.
//
// Needs round.wgsl before it.

const WARPED_BLOCK: u32 = 6u;
const WARPED_NOTHING: u32 = 0xffffffffu;
const WARPED_FOLDED: u32 = 0x80000000u;
const WARPED_BY_PIXEL: u32 = 0x80000001u;
// How much finer than a place the sums between two of them count.
const WARPED_FINER: u32 = 3u;
// How many of the paper's pixels one may be wide for one place to stand for
// it, that fine: a pixel and a half.
const WARPED_ONE_TAP: i32 = 12288;
// The longest way from a pixel to the next one, that fine: what seven of it
// and seven of the other still add up to in an i32.
const WARPED_LONGEST: i32 = 134217728;

fn warped_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

fn warped_pair(at: u32) -> vec2<i32> {
  return vec2<i32>(bitcast<i32>(table_word(at)), bitcast<i32>(table_word(at + 1u)));
}

// `part` of 2^`bits` of all of `far`: what is past an i32 of their product
// told apart.
fn warped_part(far: vec2<i32>, part: i32, bits: u32) -> vec2<i32> {
  let whole = far >> vec2<u32>(bits);
  return whole * part + (((far - (whole << vec2<u32>(bits))) * part) >> vec2<u32>(bits));
}

// A way from one place to the next, 2^`bits` pixels on, as that of one pixel.
fn warped_way(far: vec2<i32>, bits: u32) -> vec2<i32> {
  return clamp(far >> vec2<u32>(bits), vec2<i32>(-WARPED_LONGEST), vec2<i32>(WARPED_LONGEST));
}

struct WarpedPlace {
  // From the paper's corner, ROUND_PARTS to the pixel.
  at: vec2<i32>,
  // How far off the next pixel across is drawn from, and the next one down,
  // WARPED_FINER finer.
  across: vec2<i32>,
  down: vec2<i32>,
  drawn: bool,
  // How much of the pixel that is, of 65536, and where the rest is told.
  part: u32,
  rest: u32,
}

// Where the pixel `own` of a block is drawn from, by its places 2^`bits`
// apart, `row` words from one of them to the one under it: between the four
// round it, the first of them at `upper`, and off that as that one turns.
fn warped_place(own: vec2<u32>, upper: u32, row: u32, bits: u32) -> WarpedPlace {
  let part = vec2<i32>(own & vec2<u32>((1u << bits) - 1u));
  let under = upper + row;
  let finer = vec2<u32>(WARPED_FINER);
  let begins = warped_pair(upper) << finer;
  let falls = warped_pair(under) << finer;
  let goes = (warped_pair(upper + 6u) << finer) - begins;
  let under_goes = (warped_pair(under + 6u) << finer) - falls;
  let above = begins + warped_part(goes, part.x, bits);
  let apart = falls + warped_part(under_goes, part.x, bits) - above;
  let turns = warped_pair(upper + 2u);
  let falling = warped_pair(upper + 4u);
  let left = vec2<i32>(1i << bits) - part;
  let far = part * left;
  let twice = vec2<u32>(2u * bits);
  let off = ((turns * far.x) >> twice) + ((falling * far.y) >> twice);
  let across = goes + warped_part(under_goes - goes, part.y, bits) - ((turns * (left.x - part.x)) >> vec2<u32>(bits));
  let down = apart - ((falling * (left.y - part.y)) >> vec2<u32>(bits));
  return WarpedPlace(
    (above + warped_part(apart, part.y, bits) - off + 4) >> finer,
    warped_way(across, bits),
    warped_way(down, bits),
    table_word(upper + 2u) != WARPED_FOLDED,
    65536u,
    0u,
  );
}

// Where a pixel is drawn from that is told by itself, `at` that.
fn warped_alone(at: u32) -> WarpedPlace {
  return WarpedPlace(
    warped_pair(at),
    warped_pair(at + 2u),
    warped_pair(at + 4u),
    table_word(at + 2u) != WARPED_FOLDED,
    table_word(at + 6u),
    table_word(at + 7u),
  );
}

// The picture at a place from the paper's corner.
fn warped_between(place: vec2<i32>) -> vec4<u32> {
  let paper = vec4<i32>(colour_words[0]);
  return round_between(paper.xy * ROUND_PARTS + place, ROUND_PAPER);
}

// What is drawn on a pixel as wide as the way to the ones beside it says: one
// place, or 2, 4 or 8 a side.
fn warped_drawn(place: WarpedPlace) -> vec4<u32> {
  let spans = abs(place.across) + abs(place.down);
  let wide = max(spans.x, spans.y);
  let halved = select(0u, 1u, wide > WARPED_ONE_TAP)
    + select(0u, 1u, wide > 2 * WARPED_ONE_TAP)
    + select(0u, 1u, wide > 4 * WARPED_ONE_TAP);
  if (halved == 0u) {
    return warped_between(place.at);
  }
  let taps = 1i << halved;
  let bits = halved + 1u + WARPED_FINER;
  let half = 1i << (bits - 1u);
  var sum = vec4<u32>(0u);
  for (var j = 0; j < taps; j = j + 1) {
    for (var i = 0; i < taps; i = i + 1) {
      let way = place.across * (2 * i + 1 - taps) + place.down * (2 * j + 1 - taps);
      sum += warped_between(place.at + ((way + half) >> vec2<u32>(bits)));
    }
  }
  return (sum + (1u << (2u * halved - 1u))) >> vec4<u32>(2u * halved);
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn warped_at(at: vec2<i32>) -> vec4<u32> {
  let first = vec2<i32>(warped_word(4u), warped_word(5u));
  let end = vec2<i32>(warped_word(6u), warped_word(7u));
  if (any(at < first) | any(at >= end)) {
    return vec4<u32>(0u);
  }
  let block = vec2<u32>((at >> vec2<u32>(WARPED_BLOCK)) - vec2<i32>(warped_word(8u), warped_word(9u)));
  let head = 2u * (block.y * law_word(10u) + block.x);
  let bits = table_word(head + 1u);
  if (bits == WARPED_NOTHING) {
    return vec4<u32>(0u);
  }
  let own = vec2<u32>(at & vec2<i32>((1i << WARPED_BLOCK) - 1));
  let cell = own >> vec2<u32>(bits);
  let row = 6u * ((1u << (WARPED_BLOCK - bits)) + 1u);
  let known = table_word(head);
  let upper = known + cell.y * row + 6u * cell.x;
  var place: WarpedPlace;
  if (table_word(upper + 2u) == WARPED_BY_PIXEL) {
    let part = own & vec2<u32>((1u << bits) - 1u);
    place = warped_alone(known + table_word(upper + 3u) + 8u * ((part.y << bits) + part.x));
  } else {
    place = warped_place(own, upper, row, bits);
  }
  if (!place.drawn) {
    return vec4<u32>(0u);
  }
  // The parts are 65536 in all, so this is 65535 · 65536 at most.
  var sum = vec4<u32>(0u);
  for (var sides = select(1u, 2u, place.rest != 0u); sides > 0u; sides = sides - 1u) {
    sum += warped_drawn(place) * place.part;
    if (sides > 1u) {
      place = warped_alone(known + place.rest);
    }
  }
  return (sum + 32768u) >> vec4<u32>(16u);
}
