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
// Needs shared/wide.wgsl, shared/luma.wgsl, shared/premultiply.wgsl, light.wgsl, held.wgsl
// (the tiles in and out) and edge.wgsl.

// The gather's own words: the light; the picture and the paper,
// [left, top, right, bottom); what it reads past the paper (edge.wgsl); the
// fringe's share (Q.16, to 1); the table's reach, rows and levels; what of
// a blur map's pixel names its level (MAP_*); the first row the sums hold
// — of the picture's columns, every row the band's gather reads, past
// the paper each as its edge reads it —; and
// where the chunk of the band this gather puts begins, its first column
// and row, and the band's end, [put_top, put_bottom) its rows (lens.rs's
// `bands`; a chunk a submit of its own, the shared `chunks`).
struct Gather {
  light: Light,
  picture_left: i32,
  picture_top: i32,
  picture_right: i32,
  picture_bottom: i32,
  paper_left: i32,
  paper_top: i32,
  paper_right: i32,
  paper_bottom: i32,
  edge: u32,
  fringe: u32,
  reach: u32,
  rows: u32,
  levels: u32,
  channel: u32,
  sums_top: i32,
  put_left: i32,
  put_top: i32,
  put_bottom: i32,
}

// A map's channel: one of its premultiplied bytes, red to alpha, or its luma.
const MAP_LUMA: u32 = 4u;

@group(0) @binding(3) var<uniform> gather: Gather;
@group(0) @binding(4) var<storage, read> gather_sums: array<u32>;
@group(0) @binding(5) var<storage, read> gather_table: array<u32>;
@group(0) @binding(6) var<storage, read> gather_map: array<u32>;

// The sum of row y of the picture up to column x, each channel.
fn gather_sum(x: i32, y: i32) -> array<Wide, 4> {
  let width = u32(gather.picture_right - gather.picture_left);
  let at = held_plane_word(x, y, gather.picture_left, gather.sums_top, width, 8u);
  return array<Wide, 4>(
    Wide(gather_sums[at], gather_sums[at + 1u]),
    Wide(gather_sums[at + 2u], gather_sums[at + 3u]),
    Wide(gather_sums[at + 4u], gather_sums[at + 5u]),
    Wide(gather_sums[at + 6u], gather_sums[at + 7u]),
  );
}

// Row y's pixels from column a to b that lie in `first` … `last`, summed:
// two reads of its sums.
fn gather_between(a: i32, b: i32, first: i32, last: i32, y: i32) -> array<Wide, 4> {
  var sum = array<Wide, 4>();
  let left = max(a, first);
  let right = min(b, last);
  if (left > right) {
    return sum;
  }
  sum = gather_sum(right, y);
  if (left > gather.picture_left) {
    let before = gather_sum(left - 1, y);
    for (var c = 0u; c < 4u; c++) {
      sum[c] = wide_sub(sum[c], before[c]);
    }
  }
  return sum;
}

// Adds `count` of the pixel at (x, y), as the light reads it, to `sum`.
fn gather_add_pixel(sum: ptr<function, array<Wide, 4>>, x: i32, y: i32, count: i32) {
  let pixel = light_read(held_straight(x, y), gather.light);
  for (var c = 0u; c < 4u; c++) {
    (*sum)[c] = wide_add((*sum)[c], wide_mul_u32(pixel[c], u32(count)));
  }
}

// Row y's pixels from column a to b summed, as the edge has it: nothing
// past the paper — the picture, where there is none —, its edge pixels
// again, or its pixels mirrored or wrapped round however far (edge.wgsl).
fn gather_row(a: i32, b: i32, y: i32) -> array<Wide, 4> {
  let first = gather.paper_left;
  let last = gather.paper_right - 1;
  if (gather.edge == EDGE_REFLECT || gather.edge == EDGE_WRAP) {
    var sum = gather_edge_run(b - first + 1, y);
    let before = gather_edge_run(a - first, y);
    for (var c = 0u; c < 4u; c++) {
      sum[c] = wide_sub(sum[c], before[c]);
    }
    return sum;
  }
  var sum = gather_between(a, b, first, last, y);
  if (gather.edge != EDGE_REPEAT) {
    return sum;
  }
  // How far the row reaches past each edge — none or less where it ends
  // short of it (a count of none would add nothing: `>= 0` is one guard) —
  // of the row the sums hold it as, inside the paper.
  let read = edge_at(y, gather.paper_top, gather.paper_bottom, EDGE_REPEAT);
  let before = min(b, first - 1) - a + 1;
  if (before > 0) {
    gather_add_pixel(&sum, first, read, before);
  }
  let after = b - max(a, last + 1) + 1;
  if (after > 0) {
    gather_add_pixel(&sum, last, read, after);
  }
  return sum;
}

// Row y's first `q` pixels of the paper, summed (q of none to its width).
fn gather_paper(q: i32, y: i32) -> array<Wide, 4> {
  let first = gather.paper_left;
  return gather_between(first, first + q - 1, first, gather.paper_right - 1, y);
}

// Row y's `m` pixels from the paper's first column on as the edge reads
// them, mirrored or wrapped round, summed — of `m` less than none, the
// sum from there to the paper's first taken away: the sum of the paper's
// period (its width wrapped, twice it mirrored) as many times as `m` goes
// round it, and the rest — a mirror's second half the paper whole, then
// back from its last.
fn gather_edge_run(m: i32, y: i32) -> array<Wide, 4> {
  let n = gather.paper_right - gather.paper_left;
  let mirrors = gather.edge == EDGE_REFLECT;
  let period = select(n, 2 * n, mirrors);
  let q = edge_modulo(m, period);
  let turns = (m - q) / period;
  let whole = gather_paper(n, y);
  var sum = gather_paper(min(q, n), y);
  if (q > n) {
    let back = gather_paper(2 * n - q, y);
    for (var c = 0u; c < 4u; c++) {
      sum[c] = wide_sub(wide_add(sum[c], whole[c]), back[c]);
    }
  }
  let times = u32(abs(turns)) * select(1u, 2u, mirrors);
  for (var c = 0u; c < 4u; c++) {
    var round = wide_by_u32(whole[c], times);
    if (turns < 0) {
      round = wide_neg(round);
    }
    sum[c] = wide_add(sum[c], round);
  }
  return sum;
}

// The level pixel (x, y) reads: the first, or its blur map's value through
// the channel — of the map's pixel premultiplied, as the app's texture
// holds it.
fn gather_level(x: i32, y: i32) -> u32 {
  if (gather.levels == 1u) {
    return 0u;
  }
  let word = premultiply8(gather_map[held_tile_word(x, y)]);
  let bytes = vec4<u32>(word & 0xffu, (word >> 8u) & 0xffu, (word >> 16u) & 0xffu, word >> 24u);
  if (gather.channel == MAP_LUMA) {
    return luma(bytes.xyz);
  }
  return bytes[gather.channel];
}

// Level `level`'s outline (k 0) or core (k 1) on table row `row`: its left
// and right column about the pixel.
fn gather_run(level: u32, k: u32, row: u32) -> vec2<i32> {
  let at = ((level * 2u + k) * gather.rows + row) * 2u;
  return vec2<i32>(bitcast<i32>(gather_table[at]), bitcast<i32>(gather_table[at + 1u]));
}

@compute @workgroup_size(8, 8, 1)
fn iris_gather(@builtin(global_invocation_id) id: vec3<u32>) {
  let x = gather.put_left + i32(id.x);
  let y = gather.put_top + i32(id.y);
  // Only the paper is drawn — the picture, where it keeps to none: the tiles
  // out hold nothing past it already —, of the band's rows. For the work
  // alone, the rows: past them the band after puts its own, and the sums a
  // row there would read are past the band's (mutant b26, 11-07 — no value
  // tells the guard from its absence). A chunk's groups end where the next
  // chunk's begin, so none of them is put twice.
  let on_paper = x >= gather.paper_left && x < gather.paper_right
    && y >= gather.paper_top && y < gather.paper_bottom;
  if (!on_paper || y >= gather.put_bottom) {
    return;
  }
  let level = gather_level(x, y);
  let head = gather.levels * 2u * gather.rows * 2u + level * 4u;
  // The level's own reach, and the core only where a fringe pushes from it
  // — for the work alone: past its reach a level's runs are empty, and
  // what is not pushed the core does not weigh (gather mutants g20 and
  // g21, 11-05: no value tells either from the table's whole reach).
  let reach = i32(gather_table[head]);
  let fringed = gather.fringe > 0u;
  let on_outline = gather_table[head + 1u];
  let on_core = gather_table[head + 2u];
  var outline = array<Wide, 4>();
  var core = array<Wide, 4>();
  for (var dy = -reach; dy <= reach; dy++) {
    // Past the paper the sums hold each row as the edge reads it; past
    // the picture, where it reads nothing, there is nothing.
    let row_y = y + dy;
    let off = row_y < gather.picture_top || row_y >= gather.picture_bottom;
    if (gather.edge == EDGE_NOTHING && off) {
      // Never read: past the plane a device reads 0 — DX12 here, so no
      // test of this machine tells this from its absence (gather mutant
      // g28, 11-05) — or any word of it (Metal clamps the index).
      continue;
    }
    let row = u32(dy + i32(gather.reach));
    let run = gather_run(level, 0u, row);
    let sum = gather_row(x + run.x, x + run.y, row_y);
    for (var c = 0u; c < 4u; c++) {
      outline[c] = wide_add(outline[c], sum[c]);
    }
    if (fringed) {
      let run = gather_run(level, 1u, row);
      let sum = gather_row(x + run.x, x + run.y, row_y);
      for (var c = 0u; c < 4u; c++) {
        core[c] = wide_add(core[c], sum[c]);
      }
    }
  }
  // The outline's pixels weigh 2^16, the core's 2^16 less the share
  // pushed — where the edge holds a pixel the core does not.
  let pushed = select(0u, gather.fringe, on_outline > on_core);
  let weight = wide_sub(wide_mul_u32(on_outline, 65536u), wide_mul_u32(on_core, pushed));
  var mean: vec4<u32>;
  if (wide_less(Wide(0u, 0u), weight)) {
    for (var c = 0u; c < 4u; c++) {
      let kept = wide128_add(
        wide_mul128(outline[c], Wide(65536u, 0u)),
        wide128_neg(wide_mul128(core[c], Wide(pushed, 0u))),
      );
      // A mean of pixels, so no channel past the brightest: under 2^23.
      mean[c] = wide128_divr(kept, weight, 23u).x;
    }
  } else {
    // An iris that covers no centre — a blur map's in focus — is the pixel.
    mean = light_read(held_straight(x, y), gather.light);
  }
  // Stored as a picture stores it, or handed on unrounded (I-226 ①).
  if (held.target_tiles == 1u) {
    pixels_out[held_tile_word(x, y)] = light_stored(mean, gather.light);
  } else {
    held_write(x, y, light_handed(mean, gather.light));
  }
}
