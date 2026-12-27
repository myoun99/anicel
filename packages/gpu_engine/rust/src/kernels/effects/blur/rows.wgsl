// The law that lays a picture a row at a time (colour.rs) — fx Corner Pin
// where its corners cross or one lies in among the others, and no one map
// lays them —: each row of what it lays has the runs it is drawn in, each
// told at as many places along it where in the picture it is read from. A
// pixel is read from between the two it lies between, between the four pixels
// that falls between, premultiplied, the paper's edge held; one a run covers
// a part of is that much there.
//
// ↩️A run was read evenly from its one end to its other till 2026-12-28.
// Till the 26th it said 「🔬AE 2027, 2026-12-25, card what-moves-the-pixels-
// joins-the-fx-list: under half of 255 where a run is wide」, and 「↩️After
// Effects does so at a run's left end and leaves its last pixel out at the
// right: here both ends are alike」. `PictureByRows` has what changed.
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words and the table from it
// (`PictureByRows`), and `effects::rows_words` holds them to what the sums
// here do. The words, i32s all but the fifth:
//   0…3    the paper's left, top, right and bottom
//   4      how often a pixel is halved: the mean of as many places, 2 to
//          that a side
//   5      how often a run is halved into its even spans, 2 to that of them
//   6…9    the pixels it lays, their left, top, right and bottom
// The table: for each row of those — or for each part of one, where a pixel
// is halved — two runs, i32s but the third, one of no width where there is
// none:
//   0, 1   where it begins and ends, 1024 to the pixel
//   2      a u32, how much of a span a 1024th of a pixel is: 2^35 to one
//   3…     by each end of a span, the first's beginning first: where it is
//          read from, across and down from the paper's corner, 1024 to the
//          pixel — a pixel lies at its top left corner
//
// Needs shared/wide.wgsl and round.wgsl before it.

const ROWS_RUNS: u32 = 2u;
// A run's words before its spans' ends.
const ROWS_RUN_HEAD: u32 = 3u;

fn rows_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

fn rows_run_word(at: u32) -> i32 {
  return bitcast<i32>(table_word(at));
}

// Where the end `end` of the table's spans is read from.
fn rows_end(end: u32) -> vec2<i32> {
  return vec2<i32>(rows_run_word(end), rows_run_word(end + 1u));
}

// What the run at `run` of the table lays on the part of a pixel that begins
// at `left` and is `wide`, read by where its middle lies: as much of it as it
// covers, of 1024.
fn rows_run(run: u32, left: i32, wide: i32) -> vec4<u32> {
  let begins = rows_run_word(run);
  let ends = rows_run_word(run + 1u);
  let covers = min(left + wide, ends) - max(left, begins);
  if (covers <= 0) {
    return vec4<u32>(0u);
  }
  let spans = 1u << law_word(5u);
  let along = u32(clamp(left + wide / 2, begins, ends) - begins);
  let place = min(wide_shr(wide_mul_u32(along, table_word(run + 2u)), 19u).x, spans << 16u);
  let span = min(place >> 16u, spans - 1u);
  let part = i32(place - (span << 16u));
  let first = run + ROWS_RUN_HEAD + 2u * span;
  let begun = rows_end(first);
  let apart = rows_end(first + 2u) - begun;
  let moved = vec2<i32>(
    bitcast<i32>(wide_round(wide_mul_i32(apart.x, part), 16u).x),
    bitcast<i32>(wide_round(wide_mul_i32(apart.y, part), 16u).x),
  );
  let paper = vec4<i32>(colour_words[0]);
  let last = (paper.zw - paper.xy - 1) * ROUND_PARTS;
  let own = clamp(begun + moved, vec2<i32>(0), last);
  return round_between(paper.xy * ROUND_PARTS + own, ROUND_PAPER) * u32(covers);
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn rows_at(at: vec2<i32>) -> vec4<u32> {
  let first = vec2<i32>(rows_word(6u), rows_word(7u));
  if (any(at < first) | any(at >= vec2<i32>(rows_word(8u), rows_word(9u)))) {
    return vec4<u32>(0u);
  }
  let halved = law_word(4u);
  let words = ROWS_RUN_HEAD + 2u * ((1u << law_word(5u)) + 1u);
  let taps = 1u << halved;
  let wide = ROUND_PARTS >> halved;
  var sum = vec4<u32>(0u);
  for (var j = 0u; j < taps; j = j + 1u) {
    let row = ((u32(at.y - first.y) << halved) + j) * ROWS_RUNS * words;
    for (var i = 0u; i < taps; i = i + 1u) {
      let left = at.x * ROUND_PARTS + i32(i) * wide;
      sum += rows_run(row, left, wide) + rows_run(row + words, left, wide);
    }
  }
  return (sum + (512u << halved)) >> vec4<u32>(10u + halved);
}
