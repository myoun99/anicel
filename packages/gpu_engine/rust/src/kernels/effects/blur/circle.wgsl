// The one circle a camera lens blur gathers all of a pixel's light by:
// gather.wgsl's half that says which of the iris's table a channel reads —
// circles.wgsl is the other, a circle for each colour.

// A level's shapes in the table — its outline (0) and its core (1) —, and
// the words of its head.
const GATHER_SHAPES: u32 = 2u;
const GATHER_HEAD: u32 = 4u;

// The centres a level's outline (k 0) or core (k 1) covers, each channel's,
// out of its head's words from `head` on.
fn gather_covered(head: u32, k: u32) -> vec4<u32> {
  return vec4<u32>(gather_table[head + 1u + k]);
}

// Adds to `sum` the pixels about (x, y) that a level's outline or core
// covers on the table's row `row`, which is the picture's row `row_y`.
fn gather_add_row(sum: ptr<function, array<Wide, 4>>, level: u32, k: u32, row: u32, x: i32, row_y: i32) {
  let run = gather_run(level * GATHER_SHAPES + k, row);
  let read = gather_row(x + run.x, x + run.y, row_y);
  for (var c = 0u; c < 4u; c++) {
    (*sum)[c] = wide_add((*sum)[c], read[c]);
  }
}
