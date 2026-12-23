// One pass of a blur laid a way at a time (ways.rs), and the pixel it reads:
// what the Gaussian (gaussian.wgsl) and a box (boxed.wgsl) both go by.
//
// Needs held.wgsl and edge.wgsl before it.

// Along the rows (down 0) or the columns (down 1), how many pixels it reads
// either side and how far apart, the pixels it puts — [first, end) along,
// lines [line_first, line_end) across —, how it reads past [edge_first,
// edge_end) along and [cross_first, cross_end) across, and a word of its
// kernel's own (ways.rs's `Pass::words`).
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
}

@group(0) @binding(3) var<uniform> way_: WayPass;

// The pixel the pass reads at `p` along `line`: past the picture, as its
// edge has it (edge.wgsl).
fn way_tap(line: i32, p: i32) -> vec4<u32> {
  var at = p;
  var across = line;
  if (p < way_.edge_first || p >= way_.edge_end
      || line < way_.cross_first || line >= way_.cross_end) {
    if (way_.edge == EDGE_NOTHING) {
      return vec4<u32>(0u);
    }
    at = edge_at(p, way_.edge_first, way_.edge_end, way_.edge);
    across = edge_at(line, way_.cross_first, way_.cross_end, way_.edge);
  }
  if (way_.down == 1u) {
    return held_read(across, at);
  }
  return held_read(at, across);
}

// Puts `pixel` at `p` along `line`.
fn way_put(line: i32, p: i32, pixel: vec4<u32>) {
  if (way_.down == 1u) {
    held_write(line, p, pixel);
  } else {
    held_write(p, line, pixel);
  }
}
