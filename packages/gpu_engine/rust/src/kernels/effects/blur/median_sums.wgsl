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

// The counts of a window, and the sums above them.
struct Window {
  counts: Sixteen,
  past: Sixteen,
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

fn window_none() -> Window {
  return Window(sixteen_none(), sixteen_none());
}

fn window_and(window: Window, word: u32) -> Window {
  let column = median_kept(word);
  return Window(sixteen_and(window.counts, column.counts), sixteen_and(window.past, column.past));
}

fn window_less(window: Window, word: u32) -> Window {
  let column = median_kept(word);
  return Window(sixteen_less(window.counts, column.counts), sixteen_less(window.past, column.past));
}

fn window_counts(window: Window) -> Sixteen {
  return window.counts;
}

// The one of sixteen numbers that `value` names.
fn sixteen_at(numbers: Sixteen, value: u32) -> u32 {
  let on4 = (value & 4u) != 0u;
  let four = select(select(numbers.a, numbers.b, on4), select(numbers.c, numbers.d, on4), (value & 8u) != 0u);
  let two = select(four.xy, four.zw, (value & 2u) != 0u);
  return select(two.x, two.y, (value & 1u) != 0u);
}

// What the middle is past its sixteenth, `found` of it (median_found's): the
// mean of the pixels that share its byte.
fn window_middle(window: Window, found: Found) -> u32 {
  let sum = sixteen_at(window.past, found.value);
  return (found.value << 8u) | ((sum + found.count / 2u) / found.count);
}
