// What a law that makes a pixel of others reads them by: of the ones round
// it fx Sharpen (sharpen.wgsl), Find Edges (edges.wgsl), Emboss and Color
// Emboss (emboss.wgsl), and of the ones it is moved from what the fx list has
// under Distort (moved.wgsl, placed.wgsl, rows.wgsl, tiled.wgsl, polar.wgsl).
//
// Needs held.wgsl before it, and colour.wgsl's words of the law.

// How many parts a pixel is counted by where what lies between two is read.
const ROUND_PARTS: i32 = 1024;
const ROUND_PART_BITS: u32 = 10u;

// The picture's pixel at `at`, premultiplied on the 16-bit scale — nothing
// past the tiles handed in, which hold all there is of it.
fn round_read(at: vec2<i32>) -> vec4<u32> {
  if (held_tile_word(at.x, at.y) < 0) {
    return vec4<u32>(0u);
  }
  return held_read(at.x, at.y);
}

// And the one `there` as it is seen from `at`, whose pixel the law makes: on
// the paper the paper's edge stands in for what lies past it, so that a
// colour that fills it ends in no edge; past it the picture is as it lies.
// The paper is the law's first four words.
fn round_seen(there: vec2<i32>, at: vec2<i32>) -> vec4<u32> {
  if (on_the_paper(0u, at)) {
    let paper = vec4<i32>(colour_words[0]);
    return round_read(clamp(there, paper.xy, paper.zw - 1));
  }
  return round_read(there);
}

// What lies between four pixels, `a` and `b` over `c` and `d`: `part` of the
// way across and down, of 1024. 65535 · 1024 · 1024 is past a u32, so 22
// bits of what lies between two go down, and the four under them — a
// sixtieth of the last bit put — do not.
fn round_mixed(a: vec4<u32>, b: vec4<u32>, c: vec4<u32>, d: vec4<u32>, part: vec2<u32>) -> vec4<u32> {
  let above = a * (1024u - part.x) + b * part.x;
  let below = c * (1024u - part.x) + d * part.x;
  let both = (above >> vec4<u32>(4u)) * (1024u - part.y) + (below >> vec4<u32>(4u)) * part.y;
  return (both + 32768u) >> vec4<u32>(16u);
}

// What a law that reads its pixels from far away finds past the paper, the
// law's first four words: the picture as it lies, what lies as far in from
// the paper's other side, or nothing.
const ROUND_ALL: u32 = 0u;
const ROUND_WRAPS: u32 = 1u;
const ROUND_PAPER: u32 = 2u;

fn round_far(there: vec2<i32>, past: u32) -> vec4<u32> {
  if (past == ROUND_WRAPS) {
    let paper = vec4<i32>(colour_words[0]);
    let size = paper.zw - paper.xy;
    let own = (there - paper.xy) % size;
    return round_read(paper.xy + own + select(vec2<i32>(0), size, own < vec2<i32>(0)));
  }
  // Set aside, not left by a branch: a law's loops ask it tap after tap, and
  // way.wgsl's `way_reads` has what an Adreno made of one.
  let gone = (past == ROUND_PAPER) & !on_the_paper(0u, there);
  return select(round_read(there), vec4<u32>(0u), gone);
}

// The picture at `place`, ROUND_PARTS to the pixel, a pixel lying at its top
// left corner: between the four pixels it falls between, premultiplied, one
// of them `past` the paper as that says.
fn round_between(place: vec2<i32>, past: u32) -> vec4<u32> {
  let first = place >> vec2<u32>(ROUND_PART_BITS);
  return round_mixed(
    round_far(first, past),
    round_far(first + vec2<i32>(1, 0), past),
    round_far(first + vec2<i32>(0, 1), past),
    round_far(first + vec2<i32>(1, 1), past),
    vec2<u32>(place & vec2<i32>(ROUND_PARTS - 1)),
  );
}

// `share` — of 4096 — times how far two are `apart`: under 2^32 for a share
// and an `apart` whose product is under 2^40.
fn round_times(apart: vec4<i32>, share: u32) -> vec4<i32> {
  let far = vec4<u32>(abs(apart));
  let times = (far >> vec4<u32>(8u)) * share + (((far & vec4<u32>(255u)) * share) >> vec4<u32>(8u));
  return sign(apart) * vec4<i32>((times + 8u) >> vec4<u32>(4u));
}

// `laid` of 65536 of `made` over what `was`.
fn round_laid(was: vec3<u32>, made: vec3<u32>, laid: u32) -> vec3<u32> {
  return (was * (65536u - laid) + made * laid + 32768u) >> vec3<u32>(16u);
}
