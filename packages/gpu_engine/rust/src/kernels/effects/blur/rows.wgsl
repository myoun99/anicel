// The law that lays a picture a row at a time (colour.rs) — fx Corner Pin
// where its corners cross or one lies in among the others, and no one map
// lays them —: each row of what it lays has the runs it is drawn in, and a
// pixel of one is read as far along the picture's own line from the run's one
// end to its other as it lies between them, between the four pixels it falls
// between, premultiplied, the paper's edge held. A pixel a run covers a part
// of is that much there.
//
// ↩️Till 2026-12-26 it said 「🔬AE 2027, 2026-12-25, card what-moves-the-
// pixels-joins-the-fx-list: under half of 255 where a run is wide」, and
// 「↩️After Effects does so at a run's left end and leaves its last pixel out
// at the right: here both ends are alike」. `PictureByRows` has what changed.
//
// ⛔NO EFFECT IS DEFINED HERE — the app makes the words and the table from it
// (`PictureByRows`), and `effects::rows_words` holds them to what the sums
// here do. The words, i32s all but the fifth:
//   0…3    the paper's left, top, right and bottom
//   4      how often a pixel is halved: the mean of as many places, 2 to
//          that a side
//   5…8    the pixels it lays, their left, top, right and bottom
// The table: for each row of those — or for each part of one, where a pixel
// is halved — two runs, i32s, one of no width where there is none:
//   0, 1   where it begins and ends, 1024 to the pixel
//   2, 3   where its beginning is read from, across and down from the
//          paper's corner, 1024 to the pixel: a pixel lies at its top left
//          corner
//   4, 5   how much farther each pixel on is, 65536 to the pixel
//
// Needs shared/wide.wgsl and round.wgsl before it.

const ROWS_RUNS: u32 = 2u;
const ROWS_RUN_WORDS: u32 = 6u;

fn rows_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

fn rows_run_word(at: u32) -> i32 {
  return bitcast<i32>(table_word(at));
}

// What the run at `run` of the table lays on the part of a pixel that begins
// at `left` and is `wide`, read by where its middle would be were it the
// pixel's own: as much of it as it covers, of 1024.
fn rows_run(run: u32, left: i32, wide: i32) -> vec4<u32> {
  let begins = rows_run_word(run);
  let covers = min(left + wide, rows_run_word(run + 1u)) - max(left, begins);
  if (covers <= 0) {
    return vec4<u32>(0u);
  }
  let along = left + (wide - ROUND_PARTS) / 2 - begins;
  let moved = vec2<i32>(
    bitcast<i32>(wide_round(wide_mul_i32(along, rows_run_word(run + 4u)), 16u).x),
    bitcast<i32>(wide_round(wide_mul_i32(along, rows_run_word(run + 5u)), 16u).x),
  );
  let paper = vec4<i32>(colour_words[0]);
  let last = (paper.zw - paper.xy - 1) * ROUND_PARTS;
  let own = clamp(vec2<i32>(rows_run_word(run + 2u), rows_run_word(run + 3u)) + moved, vec2<i32>(0), last);
  return round_between(paper.xy * ROUND_PARTS + own, ROUND_PAPER) * u32(covers);
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn rows_at(at: vec2<i32>) -> vec4<u32> {
  let first = vec2<i32>(rows_word(5u), rows_word(6u));
  if (any(at < first) | any(at >= vec2<i32>(rows_word(7u), rows_word(8u)))) {
    return vec4<u32>(0u);
  }
  let halved = law_word(4u);
  let taps = 1u << halved;
  let wide = ROUND_PARTS >> halved;
  var sum = vec4<u32>(0u);
  for (var j = 0u; j < taps; j = j + 1u) {
    let row = ((u32(at.y - first.y) << halved) + j) * ROWS_RUNS * ROWS_RUN_WORDS;
    for (var i = 0u; i < taps; i = i + 1u) {
      let left = at.x * ROUND_PARTS + i32(i) * wide;
      sum += rows_run(row, left, wide) + rows_run(row + ROWS_RUN_WORDS, left, wide);
    }
  }
  return (sum + (512u << halved)) >> vec4<u32>(10u + halved);
}
