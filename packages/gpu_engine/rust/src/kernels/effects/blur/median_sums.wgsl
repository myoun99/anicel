// How a column's window is kept between the passes of a median (median.wgsl)
// where a pixel read may be no byte, as those an op before it made are: a
// word a value, its count and above those nine bits the sum of what its
// pixels are past it.

// The words a window takes.
const MEDIAN_WORDS: u32 = 16u;

fn median_keep(word: u32, window: Sixteen) {
  median_keep_four(word, window.a);
  median_keep_four(word + 4u, window.b);
  median_keep_four(word + 8u, window.c);
  median_keep_four(word + 12u, window.d);
}

fn median_keep_four(word: u32, four: vec4<u32>) {
  median_columns[word] = four.x;
  median_columns[word + 1u] = four.y;
  median_columns[word + 2u] = four.z;
  median_columns[word + 3u] = four.w;
}

fn median_four(word: u32) -> vec4<u32> {
  return vec4<u32>(
    median_columns[word],
    median_columns[word + 1u],
    median_columns[word + 2u],
    median_columns[word + 3u],
  );
}

fn median_kept(word: u32) -> Window {
  let a = median_four(word);
  let b = median_four(word + 4u);
  let c = median_four(word + 8u);
  let d = median_four(word + 12u);
  let bits = vec4<u32>(MEDIAN_COUNT_BITS);
  let count = vec4<u32>(MEDIAN_COUNT);
  return Window(
    Sixteen(a & count, b & count, c & count, d & count),
    Sixteen(a >> bits, b >> bits, c >> bits, d >> bits),
  );
}
