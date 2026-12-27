// How a column's window is kept between the passes of a median (median.wgsl)
// where every pixel read is a byte, as a picture's tiles are: by its counts
// alone, ten bits each and three to a word. What its pixels are past their
// sixteenth of a sixteenth is how many there are times the byte.

// The words a window takes.
const MEDIAN_WORDS: u32 = 6u;

fn median_three(a: u32, b: u32, c: u32) -> u32 {
  return a | (b << 10u) | (c << 20u);
}

fn median_keep(word: u32, window: Sixteen) {
  let a = window.a & vec4<u32>(MEDIAN_COUNT);
  let b = window.b & vec4<u32>(MEDIAN_COUNT);
  let c = window.c & vec4<u32>(MEDIAN_COUNT);
  let d = window.d & vec4<u32>(MEDIAN_COUNT);
  median_columns[word] = median_three(a.x, a.y, a.z);
  median_columns[word + 1u] = median_three(a.w, b.x, b.y);
  median_columns[word + 2u] = median_three(b.z, b.w, c.x);
  median_columns[word + 3u] = median_three(c.y, c.z, c.w);
  median_columns[word + 4u] = median_three(d.x, d.y, d.z);
  median_columns[word + 5u] = d.w;
}

fn median_three_of(word: u32) -> vec3<u32> {
  return (vec3<u32>(median_columns[word]) >> vec3<u32>(0u, 10u, 20u)) & vec3<u32>(1023u);
}

fn median_kept(word: u32) -> Window {
  let p = median_three_of(word);
  let q = median_three_of(word + 1u);
  let r = median_three_of(word + 2u);
  let s = median_three_of(word + 3u);
  let t = median_three_of(word + 4u);
  let a = vec4<u32>(p, q.x);
  let b = vec4<u32>(q.yz, r.xy);
  let c = vec4<u32>(r.z, s);
  let d = vec4<u32>(t, median_columns[word + 5u]);
  let first = vec4<u32>((median.high & 15u) << 4u) + vec4<u32>(0u, 1u, 2u, 3u);
  return Window(
    Sixteen(a, b, c, d),
    Sixteen(a * first, b * (first + 4u), c * (first + 8u), d * (first + 12u)),
  );
}
