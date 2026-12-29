// A halftone over one straight pixel: fx Halftone. A screen of cells laid any
// way over the plane, in each a dot of ink as large a share of it as the
// picture is dark there — by the pixel's own darkness, so what is finer than
// a cell shows in the shape of its dot (a spot function's threshold, as a
// raster image processor has one: Ulichney, "Digital Halftoning", 1987).
//
// ⛔NO SCREEN IS DEFINED HERE — the app makes the words from the effect
// (`core/halftone.dart`, which has what each shape is and runs the same steps
// over the one pixel the eyedropper reads), and `effects::screened_words`
// holds them to what the sums here do. They are six, its host reading them
// through
//   fn law_word(at: u32) -> u32
// :
//   0     dots (0), diamonds (1) or lines (2)
//   1     one ink for the picture's light (0), the picture's own colours for
//         it (1), or an ink a channel, each by a screen of its own (2)
//   2, 3  the ink and the ground between the dots, R|G<<8|B<<16
//   4     how much of the ground there is, of 65535
//   5     how many pixels a cell is wide, sixteen to one
// Its table, through
//   fn table_word(at: u32) -> u32
// , is the height that so much of a dot stands over, an i32, 65536 at the middle
// of a cell's side, for each 256th from none of it to all — what the app found
// for cells of this size, so that in the mean as much of a pixel is covered:
// a dot is not so much larger than one that its edge's width were nothing —,
// then three lattices' thirteens (lattice.wgsl): red's, green's and blue's, the
// first the one ink's.
//
// Needs shared/wide.wgsl, shared/luma.wgsl, blend/blend.wgsl (whose
// isqrt_round it takes) and effects/lattice.wgsl.

const SCREENED_DIAMONDS: u32 = 1u;
const SCREENED_LINES: u32 = 2u;
const SCREENED_ONE_INK: u32 = 0u;
const SCREENED_EACH: u32 = 2u;
const SCREENED_HEIGHTS: u32 = 257u;
const SCREENED_LATTICE: u32 = 13u;
const SCREENED_HALF: i32 = 32768;

// How high a dot stands so far from its middle one way, 65536 at the middle
// and none half a cell off: a parabola to a quarter and its like turned over
// from there — a circle about the middle, and about where four meet, a square
// on its corner between them.
fn screened_high(off: u32) -> i32 {
  let left = 32768u - off;
  return bitcast<i32>(select((left * left) >> 13u, 65536u - ((off * off) >> 13u), off <= 16384u));
}

// The height that `ink` of 65535 stands over.
fn screened_over(ink: u32) -> i32 {
  let part = ink + (ink >> 15u);
  let at = min(part >> 8u, 255u);
  let here = bitcast<i32>(table_word(at));
  let next = bitcast<i32>(table_word(at + 1u));
  return here + (((next - here) * bitcast<i32>(part - (at << 8u)) + 128) >> 8u);
}

// How much of a pixel, of 65536, a line covers: half as wide as `half`, its
// middle `off` from the pixel's, all 65536 to a cell.
fn screened_line(half: u32, off: u32) -> i32 {
  let wide = bitcast<i32>((half * law_word(5u)) >> 8u);
  let far = bitcast<i32>((off * law_word(5u)) >> 8u);
  // 4096 to a pixel.
  return max(min(wide, far + 2048) - max(-wide, far - 2048), 0) * 16;
}

// How much of a pixel, of 65535, a round dot covers that so much `ink` is
// told, its middle `off` from the pixel's: as far as the pixel's middle is
// from its edge, by how high it stands there over what is to be covered and
// how steeply that falls — a sixteenth of it to a cell, and no less than half
// a pixel from the top.
fn screened_dot(off: vec2<u32>, ink: u32) -> u32 {
  let nearer = min(off, vec2<u32>(32768u) - off);
  let steep = isqrt_round(nearer.x * nearer.x + nearer.y * nearer.y);
  let size = law_word(5u);
  let falls = bitcast<i32>(max(steep, 524288u / size));
  let high = screened_high(off.x) + screened_high(off.y);
  let past = (high - screened_over(ink)) * bitcast<i32>(size);
  return u32(clamp(SCREENED_HALF + clamp(past, -128 * falls, 128 * falls) * 256 / falls, 0, 65535));
}

// How much of it a square on its corner covers, half as wide as `half`: what
// two lines across each other both do.
fn screened_square(half: u32, off: vec2<u32>) -> u32 {
  // By the root of a half, and none farther than a cell reaches the pixel.
  let along = (min(off.x + off.y, 65536u) * 46341u) >> 16u;
  let across = ((max(off.x, off.y) - min(off.x, off.y)) * 46341u) >> 16u;
  let one = min(u32(screened_line(half, along)), W_ONE);
  return blend_mul(one, min(u32(screened_line(half, across)), W_ONE));
}

// How much of it the diamonds of so much `ink` cover: the cell's own, and the
// two whose corners it touches. Past a half of a cell what is left are such
// squares, about where four cells meet.
fn screened_diamonds(off: vec2<u32>, ink: u32) -> u32 {
  let left = ink > 32767u;
  let less = select(ink, W_ONE - ink, left);
  let from_middle = select(off, vec2<u32>(32768u) - off, left);
  let half = isqrt_round(less << 14u);
  let beside = screened_square(half, vec2<u32>(65536u - from_middle.x, from_middle.y));
  let under = screened_square(half, vec2<u32>(from_middle.x, 65536u - from_middle.y));
  let taken = min(screened_square(half, from_middle) + beside + under, W_ONE);
  return select(taken, W_ONE - taken, left);
}

// How much of the pixel at `at`, of 65535, `ink` of 65535 covers by the
// screen `which`.
fn screened_taken(which: u32, at: vec2<i32>, ink: u32) -> u32 {
  let lattice = SCREENED_HEIGHTS + which * SCREENED_LATTICE;
  let across = bitcast<i32>((lattice_side(lattice, at).x >> 16u)) - SCREENED_HALF;
  let down = bitcast<i32>((lattice_side(lattice + 6u, at).x >> 16u)) - SCREENED_HALF;
  let off = vec2<u32>(u32(abs(across)), u32(abs(down)));
  switch law_word(0u) {
    case SCREENED_DIAMONDS: {
      return screened_diamonds(off, ink);
    }
    case SCREENED_LINES: {
      // The next one along may reach into the pixel too.
      let half = (ink + 1u) >> 1u;
      let both = screened_line(half, off.y) + screened_line(half, 65536u - off.y);
      return min(u32(both), W_ONE);
    }
    default: {
      return screened_dot(off, ink);
    }
  }
}

fn screened_part(colour: vec3<u32>, share: u32) -> vec3<u32> {
  return vec3<u32>(blend_mul(colour.x, share), blend_mul(colour.y, share), blend_mul(colour.z, share));
}

// The pixel at `at`, straight, screened, as it is put.
fn screened_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let inks = law_word(1u);
  let each = inks == SCREENED_EACH;
  let dark = select(vec3<u32>(W_ONE - luma(pixel.xyz)), vec3<u32>(W_ONE) - pixel.xyz, each);
  var taken = vec3<u32>(screened_taken(0u, at, dark.x));
  if (each) {
    taken.y = screened_taken(1u, at, dark.y);
    taken.z = screened_taken(2u, at, dark.z);
  }
  let any = max(max(taken.x, taken.y), taken.z);
  let own = select(pixel.xyz, blend_unpack8(law_word(2u)).xyz, inks == SCREENED_ONE_INK);
  // What an ink takes of its channel is dark: the rest of what is covered is
  // not.
  let inked = select(screened_part(own, any), vec3<u32>(any) - taken, each);
  let ground = blend_mul(W_ONE - any, law_word(4u));
  let made = min(inked + screened_part(blend_unpack8(law_word(3u)).xyz, ground), vec3<u32>(any + ground));
  return vec4<u32>(screened_part(made, pixel.w), blend_mul(any + ground, pixel.w));
}
