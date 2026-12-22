// V1, the cel pixel pass (gpu-census V1 — the app's
// `overwriteCelPixels`): the 색 편집 verbs over a cel's stored
// tiles, read from the pool's pages as they are stored — a colour under an
// alpha of 0 included, which 픽셀 비우기 leaves there on purpose
// (`CelPixelChannel.alpha`).
//
// A pixel takes part where its coverage is not 0 and, with a selector, the
// selector's key names its colour other than as the verb keeps; without
// one, where it has ink or the verb takes empty pixels too. ⛔A colour verb's
// selector (대상 색 변환) says which of its ink is WRITTEN instead, and all
// of it takes part (`cel_leaves`). A pixel taking
// part takes the incoming bytes on its channel's bytes — 0 where 2치화's cut
// is above its own byte —, blended by its coverage going forward, assigned
// as they are on an undo. What it held before goes out as runs, in walk
// order: consecutive pixels taking part whose channel bytes are equal share
// one. A run never crosses a tile — the app's recipe builder joins them.
//
// A tile is a workgroup and a row a lane, walking it as the app's loop does.
// The lanes' rows are joined by lane 0, in order, into where each row's
// pixels and runs start. The count entry puts each tile's pixels taking
// part and runs; the apply entry, given where every tile's start among all
// of them (cel_pixel/mod.rs adds them up between the two), puts the tile's
// new pixels and its runs; the ink entry, after it, the box the tile's new
// pixels' ink fills.
//
// Needs effects/key.wgsl, shared/premultiply.wgsl, walk.wgsl (with what it
// needs) and shared/ink_box.wgsl before it; defines key.wgsl's `key_word`.

struct CelPass {
  // In `given`, after this pass's tiles, WALK_TILE_WORDS each: the
  // selector's key run (key.wgsl's layout); the incoming bytes, four a
  // word, low first; where each of the pass's tiles' pixels and runs start
  // among the walk's, two words a tile (the apply entry's); the mask's rows
  // the pass's tiles lie on (mask.wgsl's layout).
  tables_at: u32,
  incoming_at: u32,
  starts_at: u32,
  mask_at: u32,
  // The walk index of the pass's first tile — the first of the new pixels
  // bound —, of the pixel the incoming bytes start at, and the word the
  // runs bound start at among all the walk's.
  first: u32,
  touched_first: u32,
  runs_base: u32,
  // The channel: its bytes, where byte i sits in a pixel's word (base + i ·
  // stride), and whether a pixel with no ink takes part.
  bytes: u32,
  base: u32,
  stride: u32,
  takes_empty: u32,
  // 0, or 1 with the selector's key run at `tables_at`.
  selects: u32,
  keeps_matches: u32,
  // 1: an undo — the incoming bytes are a recipe, the pixel of global walk
  // index i reading its entry at i · step, and nothing blends.
  is_undo: u32,
  step: u32,
  threshold: u32,
  // 1: going forward, the runs are put.
  puts_runs: u32,
  // 1: an undo by the recipe's runs — at `incoming_at`, how many reach
  // into the pass's pixels, then each one's end (the global walk index past
  // its last pixel) and value, byte i in bits 8i.
  by_runs: u32,
  // 0, every pixel covered whole; or 1 under the mask: its box's pixels
  // across, the rows of it the pass is given, and a row's words.
  masked: u32,
  mask_width: u32,
  mask_height: u32,
  mask_stride: u32,
}

// No value: a value is three bytes at most.
const CEL_NONE: u32 = 0xffffffffu;

@group(0) @binding(0) var<uniform> pass_: CelPass;
// The walked tiles' new pixels, tile after tile in walk order.
@group(0) @binding(2) var<storage, read_write> tiles_out: array<u32>;
// The count entry's two counts a walked tile; the apply entry's runs — a
// value and the rank in its tile of its first pixel; the ink entry's boxes.
@group(0) @binding(3) var<storage, read_write> put: array<u32>;

fn key_word(at: u32) -> u32 {
  return given[at];
}

// Each row's pixels taking part, its first and last value, and the runs
// starting in it after its first; once joined, where its pixels and runs
// start in the tile and the value before it.
var<workgroup> row_touched: array<u32, 128>;
var<workgroup> row_first: array<u32, 128>;
var<workgroup> row_last: array<u32, 128>;
var<workgroup> row_starts: array<u32, 128>;
var<workgroup> row_rank: array<u32, 128>;
var<workgroup> row_run: array<u32, 128>;
var<workgroup> row_before: array<u32, 128>;
var<workgroup> tile_counts: vec2<u32>;

// The coverage over pixel (x, y) of the tile: every pixel's whole with no
// mask.
fn cel_coverage(tile: u32, x: u32, y: u32) -> u32 {
  if (pass_.masked == 0u) {
    return 255u;
  }
  let mask = MaskPlane(pass_.mask_at, pass_.mask_width, pass_.mask_height, pass_.mask_stride);
  return walk_coverage(mask, tile, x, y);
}

// Where channel byte `i` sits in a pixel's word, in bits.
fn cel_shift(i: u32) -> u32 {
  return (pass_.base + i * pass_.stride) * 8u;
}

// The channel's bytes of `texel`, byte i in bits 8i.
fn cel_value(texel: u32) -> u32 {
  var value = 0u;
  for (var i = 0u; i < pass_.bytes; i++) {
    value |= ((texel >> cel_shift(i)) & 0xffu) << (8u * i);
  }
  return value;
}

// Whether the selector takes `texel` by its colour.
fn cel_selected(texel: u32) -> bool {
  let rgb = vec3<u32>(texel & 0xffu, (texel >> 8u) & 0xffu, (texel >> 16u) & 0xffu);
  // The run's one key: named or not, against what the verb keeps.
  let named = (key_naming(pass_.tables_at, rgb) & 1u) != 0u;
  return named != (pass_.keeps_matches != 0u);
}

// `celPixelParticipates`: whether `texel` under `coverage` takes part.
fn cel_takes_part(texel: u32, coverage: u32) -> bool {
  if (coverage == 0u) {
    return false;
  }
  if (pass_.selects != 0u && pass_.takes_empty != 0u) {
    return cel_selected(texel);
  }
  return pass_.takes_empty != 0u || (texel >> 24u) != 0u;
}

// `celPixelIsLeft`: whether `texel`, taking part, keeps its bytes going
// forward — a colour verb's selector not taking it.
fn cel_leaves(texel: u32) -> bool {
  return pass_.selects != 0u && pass_.takes_empty == 0u && pass_.is_undo == 0u
    && !cel_selected(texel);
}

// The incoming byte `at`.
fn cel_incoming(at: u32) -> u32 {
  return (given[pass_.incoming_at + at / 4u] >> ((at % 4u) * 8u)) & 0xffu;
}

// `older + (incoming - older) * coverage / 255`, the integer mul-div-255:
// the app's `_blend`.
fn cel_blend(older: u32, incoming: u32, coverage: u32) -> u32 {
  return div255_round(incoming * coverage + older * (255u - coverage));
}

// The end of the pass's run `run` of the recipe's, by runs.
fn cel_run_end(run: u32) -> u32 {
  return given[pass_.incoming_at + 1u + run * 2u];
}

// The first of the pass's runs of the recipe's that `index`, a global walk
// index, is before the end of. ⚠️No pin tells it from 0: a row walking
// from the pass's first run lands the same — searched, a row walks no run
// that ends before it (mutant 브러시/렌더링 12-04).
fn cel_run_of(index: u32) -> u32 {
  var low = 0u;
  var high = given[pass_.incoming_at];
  while (low < high) {
    let middle = (low + high) / 2u;
    if (cel_run_end(middle) <= index) {
      low = middle + 1u;
    } else {
      high = middle;
    }
  }
  return low;
}

// `texel`, taking part under `coverage`, as the pass leaves it — `index`
// its global walk index, `run` the value of the recipe's run it is in, by
// runs.
fn cel_written(texel: u32, coverage: u32, index: u32, run: u32) -> u32 {
  if (cel_leaves(texel)) {
    return texel;
  }
  var out = texel;
  for (var i = 0u; i < pass_.bytes; i++) {
    let shift = cel_shift(i);
    let older = (texel >> shift) & 0xffu;
    let nth = (index - pass_.touched_first) * pass_.step + i;
    let laid = cel_incoming(select(i, nth, pass_.is_undo != 0u));
    let source = select(laid, (run >> (8u * i)) & 0xffu, pass_.by_runs != 0u);
    // No byte is under a cut of 0 — C's `threshold > 0 &&` before the same
    // test says nothing more.
    let wanted = select(source, 0u, older < pass_.threshold);
    let whole = pass_.is_undo != 0u || coverage == 255u;
    let byte = select(cel_blend(older, wanted, coverage), wanted, whole);
    out = (out & ~(0xffu << shift)) | (byte << shift);
  }
  return out;
}

// Lane `y`'s row of the tile, summed; then lane 0 joins the rows.
fn cel_rows(tile: u32, y: u32) {
  var touched = 0u;
  var first = CEL_NONE;
  var last = CEL_NONE;
  var starts = 0u;
  for (var x = 0u; x < TILE_SIDE; x++) {
    let texel = walk_texel(tile, x, y);
    if (!cel_takes_part(texel, cel_coverage(tile, x, y))) {
      continue;
    }
    let value = cel_value(texel);
    if (first == CEL_NONE) {
      first = value;
    } else if (value != last) {
      starts += 1u;
    }
    last = value;
    touched += 1u;
  }
  row_touched[y] = touched;
  row_first[y] = first;
  row_last[y] = last;
  row_starts[y] = starts;
  workgroupBarrier();
  if (y == 0u) {
    var rank = 0u;
    var runs = 0u;
    var before = CEL_NONE;
    for (var row = 0u; row < TILE_SIDE; row++) {
      row_rank[row] = rank;
      row_run[row] = runs;
      row_before[row] = before;
      if (row_touched[row] > 0u) {
        runs += row_starts[row] + u32(row_first[row] != before);
        before = row_last[row];
        rank += row_touched[row];
      }
    }
    tile_counts = vec2<u32>(rank, runs);
  }
  workgroupBarrier();
}

@compute @workgroup_size(128, 1, 1)
fn cel_count(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) y: u32) {
  let tile = group.x;
  cel_rows(tile, y);
  if (y == 0u) {
    let at = walk_tile(tile, 2u) * 2u;
    put[at] = tile_counts.x;
    put[at + 1u] = tile_counts.y;
  }
}

@compute @workgroup_size(128, 1, 1)
fn cel_apply(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) y: u32) {
  let tile = group.x;
  cel_rows(tile, y);
  let index = walk_tile(tile, 2u);
  let local = index - pass_.first;
  let row = local * TILE_TEXELS + y * TILE_SIDE;
  let start = given[pass_.starts_at + local * 2u];
  var rank = row_rank[y];
  var run = (given[pass_.starts_at + local * 2u + 1u] + row_run[y]) * 2u - pass_.runs_base;
  var last = row_before[y];
  // The row's pixels walk the recipe's runs forward from the one its first
  // is in, by runs: none is read a pixel.
  var recipe_run = 0u;
  var recipe_runs = 0u;
  if (pass_.by_runs != 0u) {
    recipe_run = cel_run_of(start + rank);
    recipe_runs = given[pass_.incoming_at];
  }
  for (var x = 0u; x < TILE_SIDE; x++) {
    let texel = walk_texel(tile, x, y);
    let coverage = cel_coverage(tile, x, y);
    if (!cel_takes_part(texel, coverage)) {
      tiles_out[row + x] = texel;
      continue;
    }
    var value_of_run = 0u;
    if (pass_.by_runs != 0u) {
      while (recipe_run + 1u < recipe_runs && cel_run_end(recipe_run) <= start + rank) {
        recipe_run += 1u;
      }
      value_of_run = given[pass_.incoming_at + 2u + recipe_run * 2u];
    }
    let value = cel_value(texel);
    // An undo binds the boxes where the runs go (the ink entry's, four words
    // a walked tile): a run written there would lie over a box a pass before
    // this one folded, so this guard keeps the writes off.
    if (value != last && pass_.puts_runs != 0u) {
      put[run] = value;
      put[run + 1u] = rank;
      run += 2u;
    }
    last = value;
    tiles_out[row + x] = cel_written(texel, coverage, start + rank, value_of_run);
    rank += 1u;
  }
}

// The box each of the pass's new tiles' ink fills, as the apply entry left
// the tile — four words a walked tile, by its walk index, in `put`.
@compute @workgroup_size(128, 1, 1)
fn cel_ink(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) lane: u32) {
  let tile = group.x;
  ink_box_start(lane);
  var found = ink_none();
  // Neighbouring lanes read neighbouring words, as the ink scan's do.
  for (var i = lane; i < TILE_TEXELS; i += 128u) {
    found = ink_box_take(found, i, tiles_out[tile * TILE_TEXELS + i]);
  }
  let box = ink_box_folded(found);
  if (lane == 0u) {
    let at = (pass_.first + tile) * 4u;
    put[at] = box.x;
    put[at + 1u] = box.y;
    put[at + 2u] = box.z;
    put[at + 3u] = box.w;
  }
}
