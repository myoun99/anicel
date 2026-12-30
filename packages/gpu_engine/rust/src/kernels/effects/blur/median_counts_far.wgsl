// How a column's window is kept between the passes of a median (median.wgsl)
// where every pixel read is a byte, as a picture's tiles are, and a square
// reaches farther than a count of a byte tells (median.rs's BYTES_REACH): by
// its counts alone, ten bits each and three to a word. A middle is then the
// byte its count is of.
//
// 🔬In the sums' sixteen words (median_sums.wgsl) such a median takes twice
// as long: 199 and 244 ms of noise 2048 a side at 140 and 255 either way
// where these take 98 and 117 (Surface Pro 11, beside other work,
// 캔버스 베이스 2026-12-27).

// The words a window takes: the first four hold the values from 0, 4 and 8
// on, a value of each to a word, and the last two those from 12 on.
const MEDIAN_WORDS: u32 = 6u;
const MEDIAN_SECOND: vec4<u32> = vec4<u32>(10u);
const MEDIAN_THIRD: vec4<u32> = vec4<u32>(20u);

// The counts of a square, a word each: more than two to one hold.
alias Window = Sixteen;

fn median_keep(word: u32, window: Sixteen) {
  let count = vec4<u32>(MEDIAN_COUNT);
  let first = (window.a & count) | ((window.b & count) << MEDIAN_SECOND) | ((window.c & count) << MEDIAN_THIRD);
  let past = window.d & count;
  let last = past.xy | (past.zw << MEDIAN_SECOND.xy);
  median_columns[word] = first.x;
  median_columns[word + 1u] = first.y;
  median_columns[word + 2u] = first.z;
  median_columns[word + 3u] = first.w;
  median_columns[word + 4u] = last.x;
  median_columns[word + 5u] = last.y;
}

fn median_kept(word: u32) -> Sixteen {
  let first = vec4<u32>(
    median_columns[word],
    median_columns[word + 1u],
    median_columns[word + 2u],
    median_columns[word + 3u],
  );
  let last = vec2<u32>(median_columns[word + 4u], median_columns[word + 5u]);
  let count = vec4<u32>(MEDIAN_COUNT);
  return Sixteen(
    first & count,
    (first >> MEDIAN_SECOND) & count,
    (first >> MEDIAN_THIRD) & count,
    vec4<u32>(last, last >> MEDIAN_SECOND.xy) & count,
  );
}

fn window_none() -> Window {
  return sixteen_none();
}

fn window_and(window: Window, word: u32) -> Window {
  return sixteen_and(window, median_kept(word));
}

fn window_less(window: Window, word: u32) -> Window {
  return sixteen_less(window, median_kept(word));
}

fn window_counts(window: Window) -> Sixteen {
  return window;
}

// What the middle is past its sixteenth, `found` of it (median_found's).
fn window_middle(_window: Window, found: Found) -> u32 {
  return (found.value << 8u) | (median.high << 4u) | found.value;
}
