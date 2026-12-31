// A camera lens blur whose cost its radius does not change: the picture
// and the iris turned into spectra — of whole numbers, modulo a prime —,
// one multiplied by the other, and turned back. What comes back is the sum
// the gather makes row by row (gather.wgsl), exactly, and is divided and
// stored as it is there: the same picture to the byte.
//
// 📐The prime is 2^64 − 2^32 + 1. A sum here is under it (lens.rs): a
// pixel's channel is under 2^23, its weight 2^16 at most, and an iris of
// the app's covers under 2^20 of them. In it 2 is a root of one of the
// order 192, so a line of 64 is turned by shifts alone; a line of 512, 1024
// or 2048 is 64 by 8, 16 or 32, with one product of two words for each of its
// points between.
//
// Needs shared/wide.wgsl, shared/luma.wgsl, light.wgsl, held.wgsl, lit.wgsl
// and edge.wgsl.

// The points of a line turned, and how many of 64 of them: 32, 16 or 8.
override LINE: u32 = 2048u;
override RUNS: u32 = LINE / 64u;
// A line is turned by an invocation for every eight of its points.
override THREADS: u32 = LINE / 8u;
// The last step's points: 4, 2, or 1 where there is none left to it.
override LASTS: u32 = LINE / 512u;
// The order of `roots`'s.
const ROOTS: u32 = 2048u;

struct Spectrum {
  light: Light,
  // The pixel a block's first point is.
  block_x: i32,
  block_y: i32,
  // Which of its pixels are put, and the paper they are read from, each
  // [left, top, right, bottom).
  put_left: i32,
  put_top: i32,
  put_right: i32,
  put_bottom: i32,
  paper_left: i32,
  paper_top: i32,
  paper_right: i32,
  paper_bottom: i32,
  edge: u32,
  // The iris's table: its reach, rows and shapes; which of its circles, and
  // the share of its core pushed out.
  reach: u32,
  rows: u32,
  shapes: u32,
  circle: u32,
  fringe: u32,
  channel: u32,
  preserves: u32,
  // A block's points across and down, and the first line of it a pass turns.
  across: u32,
  down: u32,
  first: u32,
}

@group(0) @binding(3) var<uniform> spectrum: Spectrum;
@group(0) @binding(4) var<storage, read_write> points: array<vec2<u32>>;
@group(0) @binding(5) var<storage, read_write> iris: array<vec2<u32>>;
@group(0) @binding(6) var<storage, read> iris_table: array<u32>;
// The powers of a root of one of the order ROOTS, its 32nd power 8.
@group(0) @binding(7) var<storage, read> roots: array<vec2<u32>>;

var<workgroup> line: array<vec2<u32>, LINE>;

// Every number below is under the prime, before and after.

fn prime_add(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let low = a.x + b.x;
  let carry = select(0u, 1u, low < a.x);
  let high = a.y + b.y;
  let sum = high + carry;
  // Past two words, or at the prime or past it.
  let over = high < a.y || sum < high || (sum == 0xffffffffu && low != 0u);
  return select(vec2<u32>(low, sum), vec2<u32>(low - 1u, sum + select(0u, 1u, low != 0u)), over);
}

fn prime_sub(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let low = a.x - b.x;
  let borrow = select(0u, 1u, a.x < b.x);
  let high = a.y - b.y - borrow;
  let under = a.y < b.y || (a.y == b.y && borrow == 1u);
  return select(vec2<u32>(low, high), vec2<u32>(low + 1u, high - select(1u, 0u, low == 0xffffffffu)), under);
}

// low + h0 · 2^64 + h1 · 2^96: 2^64 is 2^32 − 1 there, and 2^96 −1.
fn prime_reduce(low: vec2<u32>, h0: u32, h1: u32) -> vec2<u32> {
  var t = vec2<u32>(low.x - h1, low.y - select(0u, 1u, low.x < h1));
  if (low.y == 0u && low.x < h1) {
    t = vec2<u32>(t.x + 1u, t.y - select(1u, 0u, t.x == 0xffffffffu));
  }
  let more = vec2<u32>(0u - h0, h0 - select(0u, 1u, h0 != 0u));
  let x = t.x + more.x;
  let carry = select(0u, 1u, x < t.x);
  let high = t.y + more.y;
  let y = high + carry;
  let over = high < t.y || y < high;
  let sum = select(vec2<u32>(x, y), vec2<u32>(x - 1u, y + select(0u, 1u, x != 0u)), over);
  return select(sum, vec2<u32>(sum.x - 1u, 0u), sum.y == 0xffffffffu && sum.x != 0u);
}

fn prime_mul(a: vec2<u32>, b: vec2<u32>) -> vec2<u32> {
  let ll = wide_mul_u32(a.x, b.x);
  let lh = wide_mul_u32(a.x, b.y);
  let hl = wide_mul_u32(a.y, b.x);
  let hh = wide_mul_u32(a.y, b.y);
  let one = wide_add(lh, Wide(ll.y, 0u));
  let two = wide_add(hl, Wide(one.x, 0u));
  let high = wide_add(hh, wide_add(Wide(one.y, 0u), Wide(two.y, 0u)));
  return prime_reduce(vec2<u32>(ll.x, two.x), high.x, high.y);
}

// a · 2^s, 0 <= s < 192.
fn prime_shift(a: vec2<u32>, s: u32) -> vec2<u32> {
  let back = s >= 96u;
  let k = select(s, s - 96u, back);
  let bits = k & 31u;
  let first = a.x << bits;
  let second = (a.y << bits) | ((a.x >> 1u) >> (31u - bits));
  let third = (a.y >> 1u) >> (31u - bits);
  var turned: vec2<u32>;
  if (k < 32u) {
    turned = prime_reduce(vec2<u32>(first, second), third, 0u);
  } else if (k < 64u) {
    turned = prime_reduce(vec2<u32>(0u, first), second, third);
  } else {
    // The third is 2^128 of them, −2^32.
    let low = select(vec2<u32>(0u), vec2<u32>(1u, 0xffffffffu - third), third != 0u);
    turned = prime_reduce(low, first, second);
  }
  return select(turned, prime_sub(vec2<u32>(0u), turned), back);
}

struct Eight {
  a: vec2<u32>,
  b: vec2<u32>,
  c: vec2<u32>,
  d: vec2<u32>,
  e: vec2<u32>,
  f: vec2<u32>,
  g: vec2<u32>,
  h: vec2<u32>,
}

struct Four {
  a: vec2<u32>,
  b: vec2<u32>,
  c: vec2<u32>,
  d: vec2<u32>,
}

// The spectrum of four points: of the root 2^48.
fn turn_four(x: Four) -> Four {
  let a = prime_add(x.a, x.c);
  let b = prime_add(x.b, x.d);
  let c = prime_sub(x.a, x.c);
  let d = prime_shift(prime_sub(x.b, x.d), 48u);
  return Four(prime_add(a, b), prime_add(c, d), prime_sub(a, b), prime_sub(c, d));
}

// And of eight: of the root 2^24.
fn turn_eight(x: Eight) -> Eight {
  let even = turn_four(Four(prime_add(x.a, x.e), prime_add(x.b, x.f), prime_add(x.c, x.g), prime_add(x.d, x.h)));
  let odd = turn_four(Four(
    prime_sub(x.a, x.e),
    prime_shift(prime_sub(x.b, x.f), 24u),
    prime_shift(prime_sub(x.c, x.g), 48u),
    prime_shift(prime_sub(x.d, x.h), 72u),
  ));
  return Eight(even.a, odd.a, even.b, odd.b, even.c, odd.c, even.d, odd.d);
}

// Points back out of a spectrum, eight times over: the spectrum of it, read
// the other way round.
fn turn_eight_back(x: Eight) -> Eight {
  let y = turn_eight(x);
  return Eight(y.a, y.h, y.g, y.f, y.e, y.d, y.c, y.b);
}

// Each by its own power of 2^s: s · 7 < 192 — or, `back`, over it.
fn shift_eight(x: Eight, s: u32, back: bool) -> Eight {
  let k = select(s, 192u - s, back);
  return Eight(
    x.a,
    prime_shift(x.b, k % 192u),
    prime_shift(x.c, (2u * k) % 192u),
    prime_shift(x.d, (3u * k) % 192u),
    prime_shift(x.e, (4u * k) % 192u),
    prime_shift(x.f, (5u * k) % 192u),
    prime_shift(x.g, (6u * k) % 192u),
    prime_shift(x.h, (7u * k) % 192u),
  );
}

fn line_eight(at: u32, step: u32) -> Eight {
  return Eight(
    line[at], line[at + step], line[at + 2u * step], line[at + 3u * step],
    line[at + 4u * step], line[at + 5u * step], line[at + 6u * step], line[at + 7u * step],
  );
}

fn line_put(at: u32, step: u32, x: Eight) {
  line[at] = x.a;
  line[at + step] = x.b;
  line[at + 2u * step] = x.c;
  line[at + 3u * step] = x.d;
  line[at + 4u * step] = x.e;
  line[at + 5u * step] = x.f;
  line[at + 6u * step] = x.g;
  line[at + 7u * step] = x.h;
}

// The root's power e — or, `back`, over it.
fn root(e: u32, back: bool) -> vec2<u32> {
  return roots[select(e, LINE - e, back) % LINE * (ROOTS / LINE)];
}

// Each by the root's power m · (first + 8 · its place).
fn root_eight(x: Eight, m: u32, first: u32, back: bool) -> Eight {
  return Eight(
    prime_mul(x.a, root(m * first, back)),
    prime_mul(x.b, root(m * (first + 8u), back)),
    prime_mul(x.c, root(m * (first + 16u), back)),
    prime_mul(x.d, root(m * (first + 24u), back)),
    prime_mul(x.e, root(m * (first + 32u), back)),
    prime_mul(x.f, root(m * (first + 40u), back)),
    prime_mul(x.g, root(m * (first + 48u), back)),
    prime_mul(x.h, root(m * (first + 56u), back)),
  );
}

// A line's spectrum, every invocation eight points of it: the first step
// here on the points handed in — those THREADS apart from the invocation's
// own on —, two more, and the last left to line_last, four points at a time.
// It lies as those steps leave it, out of order; the way back takes it so.
fn line_turned(i: u32, handed: Eight) {
  let m = i % RUNS;
  let first = i / RUNS;
  line_put(i, THREADS, shift_eight(turn_eight(handed), 3u * first, false));
  workgroupBarrier();
  let at = m + THREADS * first;
  line_put(at, RUNS, root_eight(turn_eight(line_eight(at, RUNS)), m, first, false));
  workgroupBarrier();
  let q = i % LASTS;
  let block = RUNS * (i / LASTS) + q;
  line_put(block, LASTS, shift_eight(turn_eight(line_eight(block, LASTS)), 192u / RUNS * q, false));
  workgroupBarrier();
}

// The last step on four points: of four, of two twice, or none.
fn turn_last(x: Four, back: bool) -> Four {
  if (LASTS == 4u) {
    let y = turn_four(x);
    return Four(y.a, select(y.b, y.d, back), y.c, select(y.d, y.b, back));
  }
  if (LASTS == 2u) {
    return Four(prime_add(x.a, x.b), prime_sub(x.a, x.b), prime_add(x.c, x.d), prime_sub(x.c, x.d));
  }
  return x;
}

fn line_last(at: u32) -> Four {
  return turn_last(Four(line[at], line[at + 1u], line[at + 2u], line[at + 3u]), false);
}

// The way back begun: line_last's, undone.
fn line_first_back(at: u32, x: Four) {
  let y = turn_last(x, true);
  line[at] = y.a;
  line[at + 1u] = y.b;
  line[at + 2u] = y.c;
  line[at + 3u] = y.d;
}

// And the rest of it: the invocation's eight points, those THREADS apart.
fn line_turned_back(i: u32) -> Eight {
  workgroupBarrier();
  let q = i % LASTS;
  let block = RUNS * (i / LASTS) + q;
  line_put(block, LASTS, turn_eight_back(shift_eight(line_eight(block, LASTS), 192u / RUNS * q, true)));
  workgroupBarrier();
  let m = i % RUNS;
  let first = i / RUNS;
  let at = m + THREADS * first;
  line_put(at, RUNS, turn_eight_back(root_eight(line_eight(at, RUNS), m, first, true)));
  workgroupBarrier();
  return turn_eight_back(shift_eight(line_eight(i, THREADS), 3u * first, true));
}

// How far from its pixel a point at `at` of `side` of the iris's block
// lies: the block goes round, and what it is multiplied with reads it
// backwards.
fn iris_from(at: u32, side: u32) -> i32 {
  return select(i32(side) - i32(at), -i32(at), at <= side / 2u);
}

// What the centre `x` across weighs in a row whose outline and core cover
// the columns `lies` and `core`: 2^16, less the share pushed out of the
// core — over how many points a block has, a power of two, as the way back
// gives that many times over.
fn iris_weighs(x: i32, lies: vec2<i32>, core: vec2<i32>, pushed: u32) -> vec2<u32> {
  if (x < lies.x || x > lies.y) {
    return vec2<u32>(0u);
  }
  let weighs = vec2<u32>(65536u - select(0u, pushed, x >= core.x && x <= core.y), 0u);
  return prime_shift(weighs, 192u - countTrailingZeros(spectrum.across) - countTrailingZeros(spectrum.down));
}

fn iris_columns(shape: u32, row: u32) -> vec2<i32> {
  let at = (shape * spectrum.rows + row) * 2u;
  return vec2<i32>(bitcast<i32>(iris_table[at]), bitcast<i32>(iris_table[at + 1u]));
}

// The centres the outline (0) and the core (1) cover, by the table's head.
fn iris_covers(k: u32) -> u32 {
  return iris_table[spectrum.shapes * spectrum.rows * 2u + 1u + 2u * spectrum.circle + k];
}

// The share pushed out of the core — where the edge holds a pixel it does
// not (gather.wgsl).
fn iris_pushed() -> u32 {
  return select(0u, spectrum.fringe, iris_covers(0u) > iris_covers(1u));
}

fn put_eight(first: u32, step: u32, x: Eight) {
  points[first] = x.a;
  points[first + step] = x.b;
  points[first + 2u * step] = x.c;
  points[first + 3u * step] = x.d;
  points[first + 4u * step] = x.e;
  points[first + 5u * step] = x.f;
  points[first + 6u * step] = x.g;
  points[first + 7u * step] = x.h;
}

fn points_eight(first: u32, step: u32) -> Eight {
  return Eight(
    points[first], points[first + step], points[first + 2u * step], points[first + 3u * step],
    points[first + 4u * step], points[first + 5u * step], points[first + 6u * step], points[first + 7u * step],
  );
}

@compute @workgroup_size(THREADS)
fn spectrum_iris_rows(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let y = iris_from(spectrum.first + group.x, spectrum.down);
  var lies = vec2<i32>(1, 0);
  var core = vec2<i32>(1, 0);
  if (abs(y) <= i32(spectrum.reach)) {
    let row = u32(y + i32(spectrum.reach));
    lies = iris_columns(2u * spectrum.circle, row);
    core = iris_columns(2u * spectrum.circle + 1u, row);
  }
  let pushed = iris_pushed();
  line_turned(i, Eight(
    iris_weighs(iris_from(i, LINE), lies, core, pushed),
    iris_weighs(iris_from(i + THREADS, LINE), lies, core, pushed),
    iris_weighs(iris_from(i + 2u * THREADS, LINE), lies, core, pushed),
    iris_weighs(iris_from(i + 3u * THREADS, LINE), lies, core, pushed),
    iris_weighs(iris_from(i + 4u * THREADS, LINE), lies, core, pushed),
    iris_weighs(iris_from(i + 5u * THREADS, LINE), lies, core, pushed),
    iris_weighs(iris_from(i + 6u * THREADS, LINE), lies, core, pushed),
    iris_weighs(iris_from(i + 7u * THREADS, LINE), lies, core, pushed),
  ));
  for (var at = 4u * i; at < LINE; at += 4u * THREADS) {
    let last = line_last(at);
    let to = (spectrum.first + group.x) * LINE + at;
    iris[to] = last.a;
    iris[to + 1u] = last.b;
    iris[to + 2u] = last.c;
    iris[to + 3u] = last.d;
  }
}

@compute @workgroup_size(THREADS)
fn spectrum_iris_columns(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let across = spectrum.across;
  let column = spectrum.first + group.x;
  let first_at = i * across + column;
  let step = THREADS * across;
  line_turned(i, Eight(
    iris[first_at], iris[first_at + step], iris[first_at + 2u * step], iris[first_at + 3u * step],
    iris[first_at + 4u * step], iris[first_at + 5u * step], iris[first_at + 6u * step], iris[first_at + 7u * step],
  ));
  for (var at = 4u * i; at < LINE; at += 4u * THREADS) {
    let last = line_last(at);
    let to = at * across + column;
    iris[to] = last.a;
    iris[to + across] = last.b;
    iris[to + 2u * across] = last.c;
    iris[to + 3u * across] = last.d;
  }
}

// The channel of the paper's pixel read at column `at` of the block, its
// row `row` found, as the light reads it — or nothing past it.
fn picture_at(at: u32, row: i32, there: bool) -> vec2<u32> {
  let x = edge_at(spectrum.block_x + i32(at), spectrum.paper_left, spectrum.paper_right, spectrum.edge);
  if (!there || x < spectrum.paper_left || x >= spectrum.paper_right) {
    return vec2<u32>(0u);
  }
  return vec2<u32>(lit_read(x, row, spectrum.light)[spectrum.channel], 0u);
}

@compute @workgroup_size(THREADS)
fn spectrum_rows(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let y = edge_at(spectrum.block_y + i32(spectrum.first + group.x), spectrum.paper_top, spectrum.paper_bottom, spectrum.edge);
  let there = y >= spectrum.paper_top && y < spectrum.paper_bottom;
  line_turned(i, Eight(
    picture_at(i, y, there),
    picture_at(i + THREADS, y, there),
    picture_at(i + 2u * THREADS, y, there),
    picture_at(i + 3u * THREADS, y, there),
    picture_at(i + 4u * THREADS, y, there),
    picture_at(i + 5u * THREADS, y, there),
    picture_at(i + 6u * THREADS, y, there),
    picture_at(i + 7u * THREADS, y, there),
  ));
  for (var at = 4u * i; at < LINE; at += 4u * THREADS) {
    let last = line_last(at);
    let to = (spectrum.first + group.x) * LINE + at;
    points[to] = last.a;
    points[to + 1u] = last.b;
    points[to + 2u] = last.c;
    points[to + 3u] = last.d;
  }
}

@compute @workgroup_size(THREADS)
fn spectrum_columns(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let across = spectrum.across;
  let column = spectrum.first + group.x;
  let first_at = i * across + column;
  line_turned(i, points_eight(first_at, THREADS * across));
  for (var at = 4u * i; at < LINE; at += 4u * THREADS) {
    let last = line_last(at);
    let by = at * across + column;
    line_first_back(at, Four(
      prime_mul(last.a, iris[by]),
      prime_mul(last.b, iris[by + across]),
      prime_mul(last.c, iris[by + 2u * across]),
      prime_mul(last.d, iris[by + 3u * across]),
    ));
  }
  put_eight(first_at, THREADS * across, line_turned_back(i));
}

// The mean of the pixels the iris covers about the block's point (at, row).
fn mean_put(at: u32, y: i32, sum: vec2<u32>, weight: Wide) {
  let x = spectrum.block_x + i32(at);
  if (x < spectrum.put_left || x >= spectrum.put_right) {
    return;
  }
  let to = held_plane_word(x, y, held.target_x0, held.target_y0, held.target_width, 4u);
  // With no gain no pixel is brighter than white, nor is a mean of them.
  if (spectrum.light.gain == 0u) {
    pixels_out[to + spectrum.channel] = wide128_divr(Wide128(sum, 0u, 0u), weight, 16u).x;
  } else {
    pixels_out[to + spectrum.channel] = wide128_divr(Wide128(sum, 0u, 0u), weight, 23u).x;
  }
}

@compute @workgroup_size(THREADS)
fn spectrum_means(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let row = spectrum.first + group.x;
  let y = spectrum.block_y + i32(row);
  if (y < spectrum.put_top || y >= spectrum.put_bottom) {
    return;
  }
  for (var at = 4u * i; at < LINE; at += 4u * THREADS) {
    let first_at = row * LINE + at;
    line_first_back(at, Four(points[first_at], points[first_at + 1u], points[first_at + 2u], points[first_at + 3u]));
  }
  let sums = line_turned_back(i);
  let weight = wide_sub(wide_mul_u32(iris_covers(0u), 65536u), wide_mul_u32(iris_covers(1u), iris_pushed()));
  mean_put(i, y, sums.a, weight);
  mean_put(i + THREADS, y, sums.b, weight);
  mean_put(i + 2u * THREADS, y, sums.c, weight);
  mean_put(i + 3u * THREADS, y, sums.d, weight);
  mean_put(i + 4u * THREADS, y, sums.e, weight);
  mean_put(i + 5u * THREADS, y, sums.f, weight);
  mean_put(i + 6u * THREADS, y, sums.g, weight);
  mean_put(i + 7u * THREADS, y, sums.h, weight);
}

// The means as a picture stores them, or as they are handed on unrounded.
@compute @workgroup_size(8, 8, 1)
fn spectrum_stored(@builtin(global_invocation_id) id: vec3<u32>) {
  let x = spectrum.put_left + i32(id.x);
  let y = spectrum.put_top + i32(id.y);
  if (x >= spectrum.put_right || y >= spectrum.put_bottom) {
    return;
  }
  let mean = lit_read(x, y, spectrum.light);
  if (held.target_tiles == 1u) {
    pixels_out[held_tile_word(x, y)] = light_stored(mean, spectrum.light, spectrum.preserves);
  } else {
    held_write(x, y, light_handed(mean, spectrum.light, spectrum.preserves));
  }
}
