// A camera lens blur's iris gathered out of its row sums — the app's
// iris_gather.frag, by gpu-int-spec-canvas 1b (4/4): every pixel of the
// picture the mean of the pixels about it whose centres its iris covers,
// each row of it two reads of that row's sums (sums.wgsl), its rows out of
// the iris's table (iris_table.wgsl) at the level the pixel reads — the
// first, or the one a blur map names. The fringe pushes a share of the
// core's light out to the edge; past the picture there is nothing, or past
// the paper it reads as its edge has it (edge.wgsl), and what is drawn is
// cut to the paper. What is gathered is stored through the light
// (light.wgsl), as the sums read it.
//
// The iris is one circle for every channel, or one for each colour, each as
// big as it is told: what gives a lamp's circle a rim of colour (lens.rs's
// `colours`). ⛔ONE KERNEL FOR BOTH: each channel reads its own circle's run of
// a row, which of them that is a word of the pass (gather_circle), and an
// edge pixel out of the row's sums as everything else is. ↩️Three circles had
// a kernel of their own, a row's reads written out for each and every edge
// pixel in them read through the light's divisions again: compiled where the
// first lens that parted its colours was run, it stopped the canvas for 11 to
// 17 seconds (card the-first-tamaboke-stops-the-canvas-while-its-shader-is-
// made, 2026-12-31). 🔬To build on the Surface 9.1 s then and 2.4 the one
// circle's, 1.1 this one for both.
//
// Needs shared/wide.wgsl, shared/luma.wgsl, shared/premultiply.wgsl, light.wgsl, held.wgsl
// (the tiles in and out), lit.wgsl and edge.wgsl.

// The gather's own words: the light; the pixels it puts of the band, and
// the paper it reads — the picture where it keeps to none, or the light the
// circle before handed on —, each [left, top, right, bottom); what is read
// past the paper (edge.wgsl), and what a row's sums are read by there; the
// fringe's share (Q.16, to 1); the table's reach, rows and levels, and the
// iris's circles, 1 or 3; what of a blur map's pixel names its level
// (MAP_*); how much of a colour past white is kept (Q.16, to 1:
// light.wgsl); the first column the sums hold, how many, and the first row
// — every row the band's gather reads, past the paper each as its edge
// reads it —; and where the chunk of the band this gather puts begins, its
// first column and row (lens.rs's `bands`; a chunk a submit of its own, the
// shared `chunks`).
struct Gather {
  light: Light,
  drawn_left: i32,
  drawn_top: i32,
  drawn_right: i32,
  drawn_bottom: i32,
  paper_left: i32,
  paper_top: i32,
  paper_right: i32,
  paper_bottom: i32,
  edge: u32,
  across: u32,
  fringe: u32,
  reach: u32,
  rows: u32,
  levels: u32,
  circles: u32,
  channel: u32,
  preserves: u32,
  sums_left: i32,
  sums_width: u32,
  sums_top: i32,
  put_left: i32,
  put_top: i32,
}

// A map's channel: one of its premultiplied bytes, red to alpha, or its luma.
const MAP_LUMA: u32 = 4u;

@group(0) @binding(3) var<uniform> gather: Gather;
@group(0) @binding(4) var<storage, read> gather_sums: array<u32>;
@group(0) @binding(5) var<storage, read> gather_table: array<u32>;
@group(0) @binding(6) var<storage, read> gather_map: array<u32>;

// Four sums of two words each, a channel's in each lane.
struct GatherSum {
  low: vec4<u32>,
  high: vec4<u32>,
}

fn gather_plus(a: GatherSum, b: GatherSum) -> GatherSum {
  let low = a.low + b.low;
  return GatherSum(low, a.high + b.high + select(vec4<u32>(0u), vec4<u32>(1u), low < a.low));
}

// The most pixels of a row whose sum is one word: each is under 2^23
// (light.wgsl).
const GATHER_IN_A_WORD: i32 = 512;

// The sums' words at `at`.
fn gather_words(at: vec4<u32>) -> vec4<u32> {
  return vec4<u32>(gather_sums[at.x], gather_sums[at.y], gather_sums[at.z], gather_sums[at.w]);
}

// Row y's pixels from column `left` to `right`, both in the paper, each
// channel its own run of them, summed: two reads of its sums, none where it
// has no pixel.
//
// ⚡OF THE SUMS' LOW WORDS ALONE where every run's own sum is one word: less
// each other they are it, whatever their high words hold.
fn gather_between(left: vec4<i32>, right: vec4<i32>, y: i32) -> GatherSum {
  let row = held_plane_word(gather.sums_left, y, gather.sums_left, gather.sums_top, gather.sums_width, 8u);
  let channel = vec4<u32>(0u, 2u, 4u, 6u);
  let none = vec4<u32>(0u);
  let some = left <= right;
  let begun = left > vec4<i32>(gather.sums_left);
  let last = row + vec4<u32>(right - gather.sums_left) * 8u + channel;
  let before = select(last, row + vec4<u32>(left - 1 - gather.sums_left) * 8u + channel, begun);
  let to = gather_words(last);
  let from_ = select(none, gather_words(before), begun);
  var high = none;
  if (any(right - left >= vec4<i32>(GATHER_IN_A_WORD))) {
    let borrow = select(none, vec4<u32>(1u), to < from_);
    high = gather_words(last + 1u) - select(none, gather_words(before + 1u), begun) - borrow;
  }
  return GatherSum(select(none, to - from_, some), select(none, high, some));
}

// Adds each channel's `count` of row y's pixel at column x to `sum`, none
// where it is none or less: what the row's sums grow by there, so as the
// light reads it.
fn gather_add_pixel(sum: ptr<function, GatherSum>, x: i32, y: i32, count: vec4<i32>) {
  let pixel = gather_between(vec4<i32>(x), vec4<i32>(x), y).low;
  for (var c = 0u; c < 4u; c++) {
    let more = wide_add(Wide((*sum).low[c], (*sum).high[c]), wide_mul_u32(pixel[c], u32(max(count[c], 0))));
    (*sum).low[c] = more.x;
    (*sum).high[c] = more.y;
  }
}

// Row y's pixels from column a to b summed, each channel's own run of them,
// as the edge has it: nothing past the paper — the picture, where there is
// none —, its edge pixels again, or its pixels mirrored or wrapped round
// however far (edge.wgsl).
fn gather_row(a: vec4<i32>, b: vec4<i32>, y: i32) -> GatherSum {
  let first = gather.paper_left;
  let last = gather.paper_right - 1;
  if (gather.across == EDGE_REFLECT || gather.across == EDGE_WRAP) {
    // What is read from the paper's first column on up to b, less what is
    // before a.
    let end = gather_edge_run(b - first + 1);
    let start = gather_edge_run(a - first);
    let paper = gather_between(vec4<i32>(first), vec4<i32>(last), y);
    let more = gather_between(vec4<i32>(first), first + end.rest - 1, y);
    let less = gather_between(vec4<i32>(first), first + start.rest - 1, y);
    var sum = GatherSum();
    for (var c = 0u; c < 4u; c++) {
      let round = wide_by_u32(Wide(paper.low[c], paper.high[c]), u32(end.papers[c] - start.papers[c]));
      let on = gather_facing(Wide(more.low[c], more.high[c]), end.back[c]);
      let off = gather_facing(Wide(less.low[c], less.high[c]), start.back[c]);
      let all = wide_add(round, wide_sub(on, off));
      sum.low[c] = all.x;
      sum.high[c] = all.y;
    }
    return sum;
  }
  var sum = gather_between(max(a, vec4<i32>(first)), min(b, vec4<i32>(last)), y);
  if (gather.across != EDGE_REPEAT) {
    return sum;
  }
  // How far the row reaches past each edge, none or less where it ends short
  // of it.
  let before = min(b, vec4<i32>(first - 1)) - a + 1;
  if (any(before > vec4<i32>(0))) {
    gather_add_pixel(&sum, first, y, before);
  }
  let after = b - max(a, vec4<i32>(last + 1)) + 1;
  if (any(after > vec4<i32>(0))) {
    gather_add_pixel(&sum, last, y, after);
  }
  return sum;
}

// Pixels from the paper's first column on as a mirror or a wrap reads them:
// the paper whole so many times over, and its first `rest` pixels more — or,
// where the mirror is on its way `back`, fewer.
struct GatherRun {
  papers: vec4<i32>,
  rest: vec4<i32>,
  back: vec4<bool>,
}

// `m` of them — of `m` less than none, those from there to the paper's first
// taken away. They go round by the paper's width, or by twice it where they
// turn back from its last pixel: once they do, the paper is there twice but
// for what they have not come back over.
fn gather_edge_run(m: vec4<i32>) -> GatherRun {
  let n = gather.paper_right - gather.paper_left;
  let papers = select(1, 2, gather.across == EDGE_REFLECT);
  let round = papers * n;
  // Rounded down, where a division rounds to none.
  let turns = select(m, m - round + 1, m < vec4<i32>(0)) / round;
  let q = m - turns * round;
  let back = q > vec4<i32>(n);
  return GatherRun(turns * papers + select(vec4<i32>(0), vec4<i32>(2), back), select(q, 2 * n - q, back), back);
}

fn gather_facing(sum: Wide, back: bool) -> Wide {
  return select(sum, wide_neg(sum), back);
}

// The level pixel (x, y) reads: the first, or its blur map's value through
// the channel — of the map's pixel premultiplied, as the app's texture
// holds it —, nothing where the map has none `there`.
fn gather_level(x: i32, y: i32, there: bool) -> u32 {
  if (gather.levels == 1u) {
    return 0u;
  }
  var word = 0u;
  if (there) {
    word = premultiply8(gather_map[held_tile_word(x, y)]);
  }
  let bytes = vec4<u32>(word & 0xffu, (word >> 8u) & 0xffu, (word >> 16u) & 0xffu, word >> 24u);
  if (gather.channel == MAP_LUMA) {
    return luma(bytes.xyz);
  }
  return bytes[gather.channel];
}

// Which of the iris's circles each channel reads: the one there is, or the
// red the first, the green and the alpha the second, the blue the third.
fn gather_circle() -> vec4<u32> {
  return min(vec4<u32>(0u, 1u, 2u, 1u), vec4<u32>(gather.circles - 1u));
}

// The centres a level's outlines (k 0) or cores (k 1) cover, each channel's,
// out of its head's words from `head` on.
fn gather_covered(head: u32, k: u32) -> vec4<u32> {
  let at = vec4<u32>(head + 1u + k) + 2u * gather_circle();
  return vec4<u32>(gather_table[at.x], gather_table[at.y], gather_table[at.z], gather_table[at.w]);
}

// The columns about a pixel a row of the iris covers, each channel's own.
struct GatherLies {
  left: vec4<i32>,
  right: vec4<i32>,
}

// The table's shapes `shape` on its row `row`.
fn gather_lies(shape: vec4<u32>, row: u32) -> GatherLies {
  let at = (shape * gather.rows + row) * 2u;
  let left = vec4<u32>(gather_table[at.x], gather_table[at.y], gather_table[at.z], gather_table[at.w]);
  let right = vec4<u32>(
    gather_table[at.x + 1u], gather_table[at.y + 1u], gather_table[at.z + 1u], gather_table[at.w + 1u],
  );
  return GatherLies(bitcast<vec4<i32>>(left), bitcast<vec4<i32>>(right));
}

// Adds what the shapes `shape` cover of the picture's row `row_y`, their own
// row `row`, about column x to `sum`.
fn gather_add_row(sum: ptr<function, GatherSum>, shape: vec4<u32>, row: u32, x: i32, row_y: i32) {
  let lies = gather_lies(shape, row);
  *sum = gather_plus(*sum, gather_row(x + lies.left, x + lies.right, row_y));
}

@compute @workgroup_size(8, 8, 1)
fn iris_gather(@builtin(global_invocation_id) id: vec3<u32>) {
  let x = gather.put_left + i32(id.x);
  let y = gather.put_top + i32(id.y);
  // The band's own columns and rows: past them the last groups' pixels have
  // no sums to read, which hold what the band takes and no more, and no
  // place in a circle's light (lit.wgsl). A chunk's groups end where the
  // next chunk's begin, so none of them is put twice. Of what a lens draws,
  // only the paper — the tiles out hold nothing past it already —; of the
  // light a circle hands the next, all it takes, past the paper as if that
  // went on there: the second blurs what the first would have.
  let drawn = x >= gather.drawn_left && x < gather.drawn_right
    && y >= gather.drawn_top && y < gather.drawn_bottom;
  if (!drawn) {
    return;
  }
  // The pixel it is of the paper, past it as its edge has it, or none.
  let own_x = edge_at(x, gather.paper_left, gather.paper_right, gather.edge);
  let own_y = edge_at(y, gather.paper_top, gather.paper_bottom, gather.edge);
  let there = own_x >= gather.paper_left && own_x < gather.paper_right
    && own_y >= gather.paper_top && own_y < gather.paper_bottom;
  let level = gather_level(own_x, own_y, there);
  // A level's shapes in the table — each circle's outline and core, circle
  // after circle —, and the words of its head (iris.rs).
  let shapes = 2u * gather.circles;
  let head = gather.levels * shapes * gather.rows * 2u + level * (shapes + 2u);
  // The level's own reach, and the core only where a fringe pushes from it
  // — for the work alone: past its reach a level's runs are empty, and
  // what is not pushed the core does not weigh (gather mutants g20 and
  // g21, 11-05: no value tells either from the table's whole reach).
  let reach = i32(gather_table[head]);
  let fringed = gather.fringe > 0u;
  let outlines = level * shapes + 2u * gather_circle();
  let on_outline = gather_covered(head, 0u);
  let on_core = gather_covered(head, 1u);
  var outline = GatherSum();
  var core = GatherSum();
  for (var dy = -reach; dy <= reach; dy++) {
    // Past the paper the sums hold each row as the edge reads it, or there
    // is nothing.
    let row_y = y + dy;
    let off = row_y < gather.paper_top || row_y >= gather.paper_bottom;
    if (gather.edge == EDGE_NOTHING && off) {
      // Never read: past the plane a device reads 0 — DX12 here, so no
      // test of this machine tells this from its absence (gather mutant
      // g28, 11-05) — or any word of it (Metal clamps the index).
      continue;
    }
    let row = u32(dy + i32(gather.reach));
    gather_add_row(&outline, outlines, row, x, row_y);
    if (fringed) {
      gather_add_row(&core, outlines + 1u, row, x, row_y);
    }
  }
  var mean: vec4<u32>;
  // Whether a level's outline covers a centre is one answer for every
  // channel: each covers its own pixel's at any radius but none.
  if (on_outline.w > 0u) {
    for (var c = 0u; c < 4u; c++) {
      // The outline's pixels weigh 2^16, the core's 2^16 less the share
      // pushed — where the edge holds a pixel the core does not.
      let pushed = select(0u, gather.fringe, on_outline[c] > on_core[c]);
      let weight = wide_sub(wide_mul_u32(on_outline[c], 65536u), wide_mul_u32(on_core[c], pushed));
      let kept = wide128_add(
        wide_times_u32(Wide(outline.low[c], outline.high[c]), 65536u),
        wide128_neg(wide_times_u32(Wide(core.low[c], core.high[c]), pushed)),
      );
      // A mean of pixels, so no channel past the brightest: under 2^23.
      mean[c] = wide128_divr(kept, weight, 23u).x;
    }
  } else if (there) {
    // An iris that covers no centre — a blur map's in focus — is the pixel.
    mean = lit_read(own_x, own_y, gather.light);
  }
  // Handed to the circle that softens it, stored as a picture stores it, or
  // handed on unrounded (I-226 ①).
  if (held.target_tiles == HELD_LIT) {
    lit_write(x, y, mean);
  } else if (held.target_tiles == 1u) {
    pixels_out[held_tile_word(x, y)] = light_stored(mean, gather.light, gather.preserves);
  } else {
    held_write(x, y, light_handed(mean, gather.light, gather.preserves));
  }
}
