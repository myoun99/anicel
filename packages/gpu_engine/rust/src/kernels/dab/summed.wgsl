// A tip's summed table and the picture beside it (mod.rs `Texture::summed`),
// made on the plan from the tip's alphas where the plan places it: the
// table's (side + 1)² words from `at`, each the sum of the alphas above and
// left of it, a row and a column of 0 before the first; then the picture,
// side + 5 bytes a row and as many rows — the tip two texels on each way —,
// four bytes a word, the first in its low byte, and one word more.
//
// Two dispatches, one after the other: `summed_rows` sums each row along
// itself, a workgroup a row, and lays the picture past them; then
// `summed_columns` sums each column of that down, a workgroup a column.
// Each workgroup scans its line together, each lane a run of it, so no lane
// walks a line alone: one workgroup walking them all, a lane a line, took
// the RTX 4080 ~170 µs for a tip 256 a side (12-18, the main PC).
// Sums wrap in u32 as the kernel's reads of them do (dab.wgsl
// `dab_tip_boxed`), so the order they are added in is no matter.

@group(0) @binding(0) var<storage, read_write> plan: array<u32>;
// Its head — where the table goes, the tip's side, the picture's words, a
// word unused — then the alphas, row after row, four a word, the first in
// its low byte.
@group(0) @binding(1) var<storage, read> tip: array<u32>;

const SUMMING_LANES: u32 = 256u;
const SUMMING_HEAD: u32 = 4u;

var<workgroup> summing_runs: array<u32, 256>;

fn summed_alpha(side: u32, row: u32, column: u32) -> u32 {
  let at = row * side + column;
  return (tip[SUMMING_HEAD + (at >> 2u)] >> ((at & 3u) * 8u)) & 255u;
}

// The lanes' runs of a line `length` long: as many to each, the last
// shorter where they don't come out even.
fn summing_run(length: u32) -> u32 {
  return (length + SUMMING_LANES - 1u) / SUMMING_LANES;
}

// What the runs before `lane`'s sum to, of each lane's `own`: an inclusive
// scan of them across the workgroup, read one lane back.
fn summed_before(lane: u32, own: u32) -> u32 {
  summing_runs[lane] = own;
  workgroupBarrier();
  for (var reach = 1u; reach < SUMMING_LANES; reach = reach << 1u) {
    var further = 0u;
    if (lane >= reach) {
      further = summing_runs[lane - reach];
    }
    workgroupBarrier();
    summing_runs[lane] += further;
    workgroupBarrier();
  }
  if (lane == 0u) {
    return 0u;
  }
  return summing_runs[lane - 1u];
}

// Workgroup r of the first side + 1 sums row r along it — the first row
// 0s, and the first word of each —; those past them lay the picture, a
// word a lane.
@compute @workgroup_size(256)
fn summed_rows(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_index) lane: u32,
) {
  let at = tip[0];
  let side = tip[1];
  let width = side + 1u;
  if (group.x < width) {
    let row = group.x;
    let run = summing_run(side);
    let first = min(lane * run, side);
    let last = min(first + run, side);
    var own = 0u;
    if (row > 0u) {
      for (var column = first; column < last; column += 1u) {
        own += summed_alpha(side, row - 1u, column);
      }
    }
    var along = summed_before(lane, own);
    let start = at + row * width;
    if (lane == 0u) {
      plan[start] = 0u;
    }
    for (var column = first; column < last; column += 1u) {
      if (row > 0u) {
        along += summed_alpha(side, row - 1u, column);
      }
      plan[start + column + 1u] = along;
    }
    return;
  }
  let word = (group.x - width) * SUMMING_LANES + lane;
  if (word >= tip[2]) {
    return;
  }
  let wide = side + 5u;
  var bytes = 0u;
  for (var k = 0u; k < 4u; k += 1u) {
    let byte = word * 4u + k;
    let row = byte / wide;
    let column = byte % wide;
    if (row >= 2u && row < side + 2u && column >= 2u && column < side + 2u) {
      bytes |= summed_alpha(side, row - 2u, column - 2u) << (k * 8u);
    }
  }
  plan[at + width * width + word] = bytes;
}

// Workgroup c sums column c + 1 of what `summed_rows` laid down it, from
// the second row: the first is 0s, as is the first column.
@compute @workgroup_size(256)
fn summed_columns(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_index) lane: u32,
) {
  let at = tip[0];
  let side = tip[1];
  let width = side + 1u;
  let column = at + group.x + 1u;
  let run = summing_run(side);
  let first = min(lane * run, side) + 1u;
  let last = min(first + run, width);
  var own = 0u;
  for (var row = first; row < last; row += 1u) {
    own += plan[column + row * width];
  }
  var down = summed_before(lane, own);
  for (var row = first; row < last; row += 1u) {
    let word = column + row * width;
    down += plan[word];
    plan[word] = down;
  }
}
