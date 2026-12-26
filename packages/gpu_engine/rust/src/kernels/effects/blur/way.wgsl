// One pass of a blur laid a way at a time (ways.rs), and the pixel it reads:
// what the Gaussian (gaussian.wgsl), a box (boxed.wgsl) and the most or the
// least about a pixel (extreme.wgsl) all go by.
//
// Needs held.wgsl and edge.wgsl before it.

// Along the rows (down 0) or the columns (down 1), how many pixels it reads
// either side and how far apart, the pixels it puts — [first, end) along,
// lines [line_first, line_end) across —, how it reads past [edge_first,
// edge_end) along and [cross_first, cross_end) across, a word of its
// kernel's own, and whether it is the first of its blur's passes, reading
// what was handed in (1), and the last, putting what is handed out (2)
// (ways.rs's `Pass::words`).
struct WayPass {
  down: u32,
  each_side: u32,
  stride: u32,
  first: i32,
  end: i32,
  line_first: i32,
  line_end: i32,
  edge: u32,
  edge_first: i32,
  edge_end: i32,
  cross_first: i32,
  cross_end: i32,
  own: u32,
  ends: u32,
}

@group(0) @binding(3) var<uniform> way_: WayPass;

// Whether the pass reads anything at `p` along `line`: past the picture
// nothing, where its edge has it so.
//
// 🚨IT HAS NO `&&` AND NO `||`, AND WHAT IT ANSWERS IS SELECTED BY, NEVER
// BRANCHED ON (board a-box-blur-and-minimax-lay-wrong-pixels-on-the-galaxy,
// 검증/메인PC 12-25): once the first turn of a tap's loop had found nothing
// to read, the Galaxy Tab's Adreno read nothing for the rest of it, inside
// the picture as well — a box of a part of a pixel lost the pixel before it
// all along the run a line begins with. It is the short circuits, asked in
// the loop, that it goes wrong by: `&` and `|` in their stead alone, the
// tap still leaving at once where this says so, had every pixel right. That
// branch went with them, a tap's cost being the same either way — but for
// the Gaussian's, which are put by before any is summed: it branches on this
// (gaussian.wgsl). `ways_tests.rs` reads this file for both.
fn way_reads(line: i32, p: i32) -> bool {
  let at = vec2<i32>(p, line);
  let first = vec2<i32>(way_.edge_first, way_.cross_first);
  let end = vec2<i32>(way_.edge_end, way_.cross_end);
  return (way_.edge != EDGE_NOTHING) | (all(at >= first) & all(at < end));
}

// Where the pixel the pass reads at `p` along `line` lies: past the picture,
// as its edge has it (edge.wgsl) — the nearest inside where that is nothing,
// which a pass's source holds as it does where that repeats (ways.rs's
// `read`). ⚠️No test tells that from `p` itself where nothing is read
// past: a pixel its source has none of reads clear, and is set aside.
fn way_place(line: i32, p: i32) -> vec2<i32> {
  let edge = select(way_.edge, EDGE_REPEAT, way_.edge == EDGE_NOTHING);
  let at = edge_at(p, way_.edge_first, way_.edge_end, edge);
  let across = edge_at(line, way_.cross_first, way_.cross_end, edge);
  if (way_.down == 1u) {
    return vec2<i32>(across, at);
  }
  return vec2<i32>(at, across);
}

// The pixel the pass reads at `p` along `line`.
fn way_tap(line: i32, p: i32) -> vec4<u32> {
  let place = way_place(line, p);
  return select(vec4<u32>(0u), held_read(place.x, place.y), way_reads(line, p));
}

// Puts `pixel` at `p` along `line`.
fn way_put(line: i32, p: i32, pixel: vec4<u32>) {
  if (way_.down == 1u) {
    held_write(line, p, pixel);
  } else {
    held_write(p, line, pixel);
  }
}
