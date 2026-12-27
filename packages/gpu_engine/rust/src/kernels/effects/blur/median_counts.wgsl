// How a column's window is kept between the passes of a median (median.wgsl)
// where every pixel read is a byte, as a picture's tiles are, and a square
// reaches no farther than a count of a byte tells (median.rs's
// BYTES_REACH): by its counts alone, a byte each. A middle is then the
// byte its count is of.
//
// 🔬What a pass along the rows takes is mostly what it reads: of noise 2048 a
// side at 20 either way those of a picture took 36 ms at six words a pixel
// (median_counts_far.wgsl) and take 30 at these four, and at eight they took
// more than at six (Surface Pro 11, 캔버스 베이스 2026-12-27).

// The words a window takes: the first holds the values 0, 4, 8 and 12, and
// so each after it.
const MEDIAN_WORDS: u32 = 4u;
const MEDIAN_EVEN: vec4<u32> = vec4<u32>(0x00ff00ffu);

// The counts of a square, two to a word: of the values from 0 and from 8 on,
// and of those from 4 and from 12.
struct Window {
  even: vec4<u32>,
  odd: vec4<u32>,
}

fn median_keep(word: u32, window: Sixteen) {
  let count = vec4<u32>(255u);
  let kept = (window.a & count) | ((window.b & count) << vec4<u32>(8u))
      | ((window.c & count) << vec4<u32>(16u)) | (window.d << vec4<u32>(24u));
  median_columns[word] = kept.x;
  median_columns[word + 1u] = kept.y;
  median_columns[word + 2u] = kept.z;
  median_columns[word + 3u] = kept.w;
}

fn median_kept(word: u32) -> Window {
  let kept = vec4<u32>(
    median_columns[word],
    median_columns[word + 1u],
    median_columns[word + 2u],
    median_columns[word + 3u],
  );
  return Window(kept & MEDIAN_EVEN, (kept >> vec4<u32>(8u)) & MEDIAN_EVEN);
}

fn window_none() -> Window {
  return Window(vec4<u32>(0u), vec4<u32>(0u));
}

fn window_and(window: Window, word: u32) -> Window {
  let column = median_kept(word);
  return Window(window.even + column.even, window.odd + column.odd);
}

fn window_less(window: Window, word: u32) -> Window {
  let column = median_kept(word);
  return Window(window.even - column.even, window.odd - column.odd);
}

fn window_counts(window: Window) -> Sixteen {
  let half = vec4<u32>(16u);
  let count = vec4<u32>(0xffffu);
  return Sixteen(window.even & count, window.odd & count, window.even >> half, window.odd >> half);
}

// What the middle is past its sixteenth, `found` of it (median_found's).
fn window_middle(_window: Window, found: Found) -> u32 {
  return (found.value << 8u) | (median.high << 4u) | found.value;
}
