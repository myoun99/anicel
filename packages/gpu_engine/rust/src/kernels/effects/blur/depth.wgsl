// How deep within its picture each pixel lies, as an alpha of no colour
// (colour.rs): what fx Roughen Edges eats a picture's edges by.
//
// As deep as the nearest edge is far: of the nearest in each column, told
// first, the nearest of all, told along the rows (Felzenszwalb and
// Huttenlocher, "Distance transforms of sampled functions", 2012). An edge
// goes through a pixel that is partly covered, as far past the pixel's near
// side as it is covered (Gustavson and Strand, "Anti-aliased Euclidean
// distance transform", 2011), so the middle of one half covered; and through
// the near side of one that is clear.
//
// Far of it is told in fewer steps, to the same bits: down a column first by
// the pixels beside one and then by what those put, that many apart; and
// along a row stretch by stretch, none looked through that holds nothing
// nearer than is found already.
//
// ⛔NO DEPTH IS DEFINED HERE — the app makes the words
// (`core/depth_within.dart`), and `effects::depth_words` holds them to what
// the sums here do:
//   0  how much a pixel of depth is, of the 16-bit scale: what is put is how
//      many there are and half of one, as much as a pixel half covered is
//   1  how many it looks at either way: past the last one is as deep as any
//   2  how many pixels each is from the one before
//   3  what it does (the DEPTH_s)
//
// Needs shared/isqrt.wgsl and held.wgsl before it.

// Down the columns, by how much of each pixel is covered (covered.wgsl).
const DEPTH_COVERED: u32 = 0u;
// And again, by what that put.
const DEPTH_DOWN: u32 = 1u;
// The nearest of a stretch of a row, a colour beside what a pixel is told.
const DEPTH_STRETCH: u32 = 2u;
// Along the rows, as many pixels as word 1 says, by stretches as long as
// word 2 does.
const DEPTH_ACROSS: u32 = 3u;

// How deep a pixel lies by itself: as much of one as is covered, and as deep
// as any where it all is.
fn depth_covered(covered: u32, pixel: u32) -> u32 {
  return select(covered * pixel / W_ONE, W_ONE, covered == W_ONE);
}

fn depth_down(at: vec2<i32>, pixel: u32) -> u32 {
  let count = law_word(1u);
  let step = law_word(2u);
  let first = law_word(3u) == DEPTH_COVERED;
  let own = held_seen(at).w;
  var depth = select(own, depth_covered(own, pixel), first);
  // The nearest first: none farther than what is found is nearer.
  for (var by = step; (by <= count * step) & (by * pixel < depth); by += step) {
    let off = vec2<i32>(0, i32(by));
    let either = min(held_seen(at - off).w, held_seen(at + off).w);
    depth = min(depth, by * pixel + select(either, depth_covered(either, pixel), first));
  }
  return depth;
}

// How deep one is by an edge `down`, told in its column, `across` pixels
// away: that many pixels and as much of one as it goes past its near side —
// by as deep as any, as deep.
fn depth_by(across: u32, down: u32, pixel: u32) -> u32 {
  // Both under 2^10 pixels: 4096 times their squares hold in a u32. The root
  // is 64 to a pixel, and what is left of it over makes it 256.
  let squares = (across * across + (down / pixel) * (down / pixel)) << 12u;
  let root = isqrt_round(squares);
  let left = 2 * (bitcast<i32>(squares) - bitcast<i32>(root * root)) / bitcast<i32>(max(root, 1u));
  let far = (bitcast<u32>(bitcast<i32>(4u * root) + left) * pixel + 128u) >> 8u;
  return min(far + down % pixel, W_ONE);
}

// The nearest by the columns `off` pixels to one side, as many either way as
// a stretch holds.
fn depth_through(at: vec2<i32>, off: i32, side: i32, pixel: u32, found: u32) -> u32 {
  let half = i32(law_word(2u) / 2u);
  let reach = i32(law_word(1u));
  var depth = found;
  for (var far = off - half; far <= min(off + half, reach); far++) {
    let down = held_seen(at + vec2<i32>(side * far, 0)).w;
    depth = min(depth, depth_by(u32(abs(far)), down, pixel));
  }
  return depth;
}

// No nearer than any of a stretch's: `gap` to the first, and as many whole
// pixels down as the nearest of them. What it goes past one is left out: one
// a whole pixel farther down may go past none.
fn depth_no_nearer(gap: u32, nearest: u32, pixel: u32) -> u32 {
  return depth_by(gap, select(nearest - nearest % pixel, W_ONE, nearest == W_ONE), pixel);
}

fn depth_across(at: vec2<i32>, pixel: u32) -> u32 {
  let reach = law_word(1u);
  let step = law_word(2u);
  let own = held_seen(at);
  var depth = own.w;
  if (step == 1u) {
    for (var by = 1u; (by <= reach) & (by * pixel < depth); by++) {
      let off = vec2<i32>(i32(by), 0);
      let one = depth_by(by, held_seen(at - off).w, pixel);
      let other = depth_by(by, held_seen(at + off).w, pixel);
      depth = min(depth, min(one, other));
    }
    return depth;
  }
  if (depth_no_nearer(0u, own.x, pixel) < depth) {
    depth = depth_through(at, 0, 1, pixel, depth);
  }
  for (var off = step; (off - step / 2u <= reach) & ((off - step / 2u) * pixel < depth); off += step) {
    let gap = off - step / 2u;
    if (depth_no_nearer(gap, held_seen(at - vec2<i32>(i32(off), 0)).x, pixel) < depth) {
      depth = depth_through(at, i32(off), -1, pixel, depth);
    }
    if (depth_no_nearer(gap, held_seen(at + vec2<i32>(i32(off), 0)).x, pixel) < depth) {
      depth = depth_through(at, i32(off), 1, pixel, depth);
    }
  }
  return depth;
}

fn depth_at(at: vec2<i32>) -> vec4<u32> {
  let pixel = law_word(0u);
  let what = law_word(3u);
  if (what == DEPTH_STRETCH) {
    let own = held_seen(at).w;
    let half = i32(law_word(1u));
    var nearest = own;
    for (var by = 1; by <= half; by++) {
      let off = vec2<i32>(by, 0);
      nearest = min(nearest, min(held_seen(at - off).w, held_seen(at + off).w));
    }
    return vec4<u32>(nearest, 0u, 0u, own);
  }
  if (what == DEPTH_ACROSS) {
    return vec4<u32>(0u, 0u, 0u, depth_across(at, pixel));
  }
  return vec4<u32>(0u, 0u, 0u, depth_down(at, pixel));
}
