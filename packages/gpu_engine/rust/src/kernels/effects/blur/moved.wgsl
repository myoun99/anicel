// The laws that read each pixel from another place (colour.rs) — fx Twirl,
// Spherize, Bulge, Ripple, Wave Warp and Optics Compensation —: a table says
// from where by how far out from a centre a pixel lies, or how far along a
// line, and it is what lies between the four pixels it falls between,
// premultiplied, and nothing where nothing lies. After Effects' own places to
// a tenth of a pixel and less at the rms (검증 2026-12-23, on
// what-moves-the-pixels-joins-the-fx-list).
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words and the table from it
// (`MovedAbout`), and `effects::moved_words` holds them to what the sums here
// do. The words, i32s all but the tenth:
//   0, 1  the centre, or where the line begins, across and down, 1024 to the
//         pixel: a pixel lies at its top left corner
//   2, 3  how many of the table's steps a pixel goes, across and down, 65536
//         to the step — along the line, its two together
//   4…7   the pixels that move: their left, top, right and bottom. Every
//         other is as it was
//   8     how far past those a pixel that moves is read from
//   9     how far from itself one is, at the most (`Moved::reads`, both)
//   10    how it goes (the bits below)
//   11    how far along its table a line begins, 65536 to the step
//   12…15 what it lets go of the pixels at: the paper's left, top, right and
//         bottom — or, by the middle, that, across and down —, 1024 to the
//         pixel
//   16, 17 and how much of its whole each pixel from there is, across and
//         down, 2^24 to the whole
// The table: at each of its 2048 steps, and where the last one ends, two
// numbers — how many times its own way from the centre a pixel is read from,
// 2^24 at once, along that way and along it a quarter turned clockwise; or
// how many pixels from itself, 16384 to the pixel, across and down, or the
// first of them outward from the centre. After it, at each of 128 steps of
// what is let go of and where the last one ends, how much of a move is left,
// 65536 at once.
//
// Needs shared/wide.wgsl and round.wgsl before it.

const MOVED_STEPS: u32 = 2048u;
const MOVED_EASE: u32 = 2u * (MOVED_STEPS + 1u);

// Along a line, over and over, not out from a centre.
const MOVED_LINE: u32 = 1u;
// What the table says: pixels across and down, or pixels outward — else how
// many times its own way.
const MOVED_PIXELS: u32 = 2u;
const MOVED_OUTWARD: u32 = 4u;
// Past the table's end nothing is, where every pixel else is as it was.
const MOVED_NOTHING: u32 = 8u;
// Let go of towards the paper's left, top, right and bottom — across and down
// each its own share, one of the other, or the lesser of them eased — or
// towards the middle.
const MOVED_LEFT: u32 = 16u;
const MOVED_TOP: u32 = 32u;
const MOVED_RIGHT: u32 = 64u;
const MOVED_BOTTOM: u32 = 128u;
const MOVED_LESSER: u32 = 256u;
const MOVED_MIDDLE: u32 = 512u;
const MOVED_LETS_GO: u32 =
  MOVED_LEFT | MOVED_TOP | MOVED_RIGHT | MOVED_BOTTOM | MOVED_MIDDLE;

fn moved_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// How far along the table `far` — a pixel's way from the centre, across or
// down, 1024 to the pixel — goes at `each` step's worth: 65536 to the step.
// Along a line its low word is whole tables and what is left.
fn moved_steps(far: i32, each: i32) -> Wide {
  return wide_shr(wide_mul_i32(far, each), 10u);
}

// Whether that is on the table, one way or the other.
fn moved_reaches(steps: Wide) -> bool {
  return wide_fits(steps) && abs(bitcast<i32>(steps.x)) < i32(MOVED_STEPS << 16u);
}

// What the table says `on` — of 65536 — of the way from `step` to the next.
fn moved_told(step: u32, on: u32) -> vec2<i32> {
  let here = vec2<u32>(table_word(2u * step), table_word(2u * step + 1u));
  let next = vec2<u32>(table_word(2u * step + 2u), table_word(2u * step + 3u));
  let first = bitcast<vec2<i32>>(here);
  let apart = bitcast<vec2<i32>>(next) - first;
  return first + vec2<i32>(
    bitcast<i32>(wide_round(wide_mul_i32(apart.x, i32(on)), 16u).x),
    bitcast<i32>(wide_round(wide_mul_i32(apart.y, i32(on)), 16u).x),
  );
}

// a · x + b · y, the times 2^24 at once: under 2^31 whole
// (effects::moved_words).
fn moved_sum(a: i32, x: i32, b: i32, y: i32) -> i32 {
  return bitcast<i32>(wide_round(wide_add(wide_mul_i32(a, x), wide_mul_i32(b, y)), 24u).x);
}

// `pixels` outward, 16384 to the pixel, 1024 to it given: the way a pixel
// `along` the table across and down lies, `out` of it in all — nowhere at the
// centre.
fn moved_outward(pixels: i32, along: vec2<i32>, out: u32) -> vec2<i32> {
  let over = 17u - min(countLeadingZeros(out), 17u);
  let far = i32(max(out >> over, 1u));
  let once = ((along >> vec2<u32>(over)) * 16384) / far;
  return vec2<i32>(
    bitcast<i32>(wide_round(wide_mul_i32(pixels, once.x), 18u).x),
    bitcast<i32>(wide_round(wide_mul_i32(pixels, once.y), 18u).x),
  );
}

// How much of its whole `far` is, 1024 to the pixel, `each` of them that much:
// none to 65536.
fn moved_part(far: i32, each: i32) -> u32 {
  if (far <= 0) {
    return 0u;
  }
  let part = wide_shr(wide_mul_i32(far, each), 18u);
  return select(min(part.x, 65536u), 65536u, part.y != 0u);
}

// How much of its move the pixel at `at` keeps, of 65536.
fn moved_kept(at: vec2<i32>, how: u32) -> u32 {
  let place = at * ROUND_PARTS;
  let first = place - vec2<i32>(moved_word(12u), moved_word(13u));
  let last = vec2<i32>(moved_word(14u), moved_word(15u)) - place;
  let each = vec2<i32>(moved_word(16u), moved_word(17u));
  if ((how & MOVED_MIDDLE) != 0u) {
    let across = moved_part(abs(first.x), each.x) >> 1u;
    let down = moved_part(abs(first.y), each.y) >> 1u;
    return min((across * across + down * down) >> 14u, 65536u);
  }
  var across = 65536u;
  var down = 65536u;
  if ((how & MOVED_LEFT) != 0u) {
    across = moved_part(first.x, each.x);
  }
  if ((how & MOVED_RIGHT) != 0u) {
    across = min(across, moved_part(last.x, each.x));
  }
  if ((how & MOVED_TOP) != 0u) {
    down = moved_part(first.y, each.y);
  }
  if ((how & MOVED_BOTTOM) != 0u) {
    down = min(down, moved_part(last.y, each.y));
  }
  if ((how & MOVED_LESSER) == 0u) {
    return ((across >> 1u) * (down >> 1u)) >> 14u;
  }
  let lesser = min(across, down);
  if (lesser == 65536u) {
    return table_word(MOVED_EASE + 128u);
  }
  let here = table_word(MOVED_EASE + (lesser >> 9u));
  let next = table_word(MOVED_EASE + (lesser >> 9u) + 1u);
  return (here * (512u - (lesser & 511u)) + next * (lesser & 511u) + 256u) >> 9u;
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn moved_at(at: vec2<i32>) -> vec4<u32> {
  let first = vec2<i32>(moved_word(4u), moved_word(5u));
  let end = vec2<i32>(moved_word(6u), moved_word(7u));
  if (any(at < first) || any(at >= end)) {
    return round_read(at);
  }
  let how = law_word(10u);
  let way = at * ROUND_PARTS - vec2<i32>(moved_word(0u), moved_word(1u));
  let across = moved_steps(way.x, moved_word(2u));
  let down = moved_steps(way.y, moved_word(3u));
  let along = vec2<i32>(bitcast<i32>(across.x), bitcast<i32>(down.x));
  var out = MOVED_STEPS << 16u;
  if ((how & MOVED_LINE) != 0u) {
    out = (across.x + down.x + law_word(11u)) & (out - 1u);
  } else if (moved_reaches(across) && moved_reaches(down)) {
    out = wide_isqrt(wide_add(wide_mul_i32(along.x, along.x), wide_mul_i32(along.y, along.y)));
  }
  if (out >= MOVED_STEPS << 16u) {
    if ((how & MOVED_NOTHING) != 0u) {
      return vec4<u32>(0u);
    }
    return round_read(at);
  }
  let told = moved_told(out >> 16u, out & 65535u);
  var by: vec2<i32>;
  if ((how & MOVED_PIXELS) != 0u) {
    by = (told + 8) >> vec2<u32>(4u);
  } else if ((how & MOVED_OUTWARD) != 0u) {
    by = moved_outward(told.x, along, out);
  } else {
    by = vec2<i32>(
      moved_sum(way.x, told.x, -way.y, told.y),
      moved_sum(way.y, told.x, way.x, told.y),
    ) - way;
  }
  if ((how & MOVED_LETS_GO) != 0u) {
    let kept = i32(moved_kept(at, how));
    by = vec2<i32>(
      bitcast<i32>(wide_round(wide_mul_i32(by.x, kept), 16u).x),
      bitcast<i32>(wide_round(wide_mul_i32(by.y, kept), 16u).x),
    );
  }
  return round_between(at * ROUND_PARTS + by);
}
