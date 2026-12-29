// Where a pixel lies on a lattice of cells, laid any way over the plane:
// twelve words of its host's table, read through
//   fn table_word(at: u32) -> u32
// from the one its first is — the cells a pixel across, a pixel down and the
// first one lie at, across and then down, each in 2^-32ths of one, its low
// word first (the app's `NoiseLattice`). What a noise is drawn on (perlin.wgsl)
// and a halftone's screen lies by (screened.wgsl).
//
// Needs shared/wide.wgsl.

fn lattice_entry(at: u32) -> Wide {
  return Wide(table_word(at), table_word(at + 1u));
}

// `v` pixels of `each` cells: what is past 2^32 of those comes round.
fn lattice_steps(each: Wide, v: i32) -> Wide {
  let word = bitcast<u32>(v);
  let steps = wide_by_u32(each, word);
  return Wide(steps.x, steps.y - select(0u, each.x, v < 0));
}

// Where along one side of its lattice the pixel at `at` lies.
fn lattice_side(entries: u32, at: vec2<i32>) -> Wide {
  let across = lattice_steps(lattice_entry(entries), at.x);
  let down = lattice_steps(lattice_entry(entries + 2u), at.y);
  return wide_add(wide_add(across, down), lattice_entry(entries + 4u));
}
