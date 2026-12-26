// fx Mosaic, a way a pass (mosaic.rs): the paper cut into blocks alike,
// each one colour — the mean of the pixels in it, one that two share by how
// much of it lies in each, or the pixel its middle lies in alone —, and laid
// back, a pixel two blocks share mixed of both as much: what is there taken
// by its area, both times. ↩️Alone it was the last pixel a block touches, as
// After Effects' came out, till 2026-12-26 (card
// effects-made-our-own-way).
//
// Pixels and blocks lie along a way in one length both divide: a pixel as
// many of its units as there are blocks along the paper, a block as many as
// there are pixels. So the four passes — the pixels of a row into its
// blocks, those of a column into theirs, and each back — are one: a cell's
// pixel the mean of the other kind's that lie in it. Past the paper the
// blocks go on.
//
// Needs held.wgsl before it.

struct MosaicPass {
  // Along the rows (0) or the columns (1).
  down: u32,
  // How long a cell it puts is, and one it reads.
  mine: i32,
  theirs: i32,
  // Whether a cell is the one its middle lies in alone.
  alone: u32,
  // The cells it puts: [first, end) along, lines [line_first, line_end).
  first: i32,
  end: i32,
  line_first: i32,
  line_end: i32,
  // Where the paper begins along the way, in the cells it reads and in
  // those it puts: blocks are counted from it.
  reads_from: i32,
  puts_from: i32,
  // Whether it reads what was handed in, not a plane that holds all it
  // reads.
  handed: u32,
}

@group(0) @binding(3) var<uniform> mosaic: MosaicPass;

// a over b (b > 0), rounded down.
fn mosaic_floor(a: i32, b: i32) -> i32 {
  return a / b - select(0, 1, a % b < 0);
}

// What it reads at `p` along `line`: past the tiles handed in, nothing.
fn mosaic_read(line: i32, p: i32) -> vec4<u32> {
  let place = select(vec2<i32>(p, line), vec2<i32>(line, p), mosaic.down == 1u);
  if (mosaic.handed == 1u && held_tile_word(place.x, place.y) < 0) {
    return vec4<u32>(0u);
  }
  return held_read(place.x, place.y);
}

@compute @workgroup_size(8, 8, 1)
fn mosaic_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let id = held_id(here);
  let p = mosaic.first + i32(id.x);
  let line = mosaic.line_first + i32(id.y);
  if (p >= mosaic.end || line >= mosaic.line_end) {
    return;
  }
  let theirs = mosaic.theirs;
  let low = (p - mosaic.puts_from) * mosaic.mine;
  let high = low + mosaic.mine;
  var made: vec4<u32>;
  if (mosaic.alone == 1u) {
    // Twice over, so that a middle is a whole number: under 2^31, a cell no
    // farther than 2^18 pixels of 4000 units.
    made = mosaic_read(line, mosaic_floor(low + high, 2 * theirs) + mosaic.reads_from);
  } else {
    // The shares sum to `mine`, 65536 at most, and with half of one for the
    // rounding 65535 under each stays a u32.
    let last = mosaic_floor(high - 1, theirs);
    var sum = vec4<u32>(u32(mosaic.mine) / 2u);
    for (var at = mosaic_floor(low, theirs); at <= last; at++) {
      let share = min(high, (at + 1) * theirs) - max(low, at * theirs);
      sum += u32(share) * mosaic_read(line, at + mosaic.reads_from);
    }
    made = sum / u32(mosaic.mine);
  }
  if (mosaic.down == 1u) {
    held_write(line, p, made);
  } else {
    held_write(p, line, made);
  }
}
