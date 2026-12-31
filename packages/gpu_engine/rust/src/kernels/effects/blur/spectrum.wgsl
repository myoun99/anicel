// A camera lens blur whose cost its radius does not change: the picture
// and the iris turned into spectra — of whole numbers, modulo a prime —,
// one multiplied by the other, and turned back. What comes back is the sum
// the gather makes row by row (gather.wgsl), exactly, and is divided and
// stored as it is there: the same picture to the byte.
//
// 📐The prime is 2^64 − 2^32 + 1. A sum here is under it (lens.rs): a
// pixel's channel is under 2^23, its weight 2^16 at most, and an iris of
// the app's covers under 2^20 of them. In it 2 is a root of one of the
// order 192, so a line of 64 is turned by shifts alone; a line of 2048 is
// 64 by 32, with one product of two words for each of its points between.
//
// Needs shared/wide.wgsl, shared/luma.wgsl, light.wgsl, held.wgsl, lit.wgsl
// and edge.wgsl.

const LINE: u32 = 2048u;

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
}

@group(0) @binding(3) var<uniform> spectrum: Spectrum;
@group(0) @binding(4) var<storage, read_write> points: array<vec2<u32>>;
@group(0) @binding(5) var<storage, read_write> iris: array<vec2<u32>>;
@group(0) @binding(6) var<storage, read> iris_table: array<u32>;
// The powers of a root of one of the order LINE, its 32nd power 8.
@group(0) @binding(7) var<storage, read> roots: array<vec2<u32>>;

var<workgroup> line: array<vec2<u32>, 2048>;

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

fn turn_four_back(x: Four) -> Four {
  let y = turn_four(x);
  return Four(y.a, y.d, y.c, y.b);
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
  return roots[select(e, (LINE - e) % LINE, back)];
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

// A line's spectrum, 256 invocations of eight points: the first step here
// on the points handed in — those 256 apart from the invocation's own on —,
// two more, and the last left to line_last, four points at a time. It lies
// as those steps leave it, out of order; the way back takes it so.
fn line_turned(i: u32, handed: Eight) {
  line_put(i, 256u, shift_eight(turn_eight(handed), 3u * (i >> 5u), false));
  workgroupBarrier();
  let m = i & 31u;
  let first = i >> 5u;
  let at = m + 256u * first;
  line_put(at, 32u, root_eight(turn_eight(line_eight(at, 32u)), m, first, false));
  workgroupBarrier();
  let q = i & 3u;
  let block = 32u * (i >> 2u) + q;
  line_put(block, 4u, shift_eight(turn_eight(line_eight(block, 4u)), 6u * q, false));
  workgroupBarrier();
}

fn line_last(at: u32) -> Four {
  return turn_four(Four(line[at], line[at + 1u], line[at + 2u], line[at + 3u]));
}

// The way back begun: line_last's, undone.
fn line_first_back(at: u32, x: Four) {
  let y = turn_four_back(x);
  line[at] = y.a;
  line[at + 1u] = y.b;
  line[at + 2u] = y.c;
  line[at + 3u] = y.d;
}

// And the rest of it: the invocation's eight points, those 256 apart.
fn line_turned_back(i: u32) -> Eight {
  workgroupBarrier();
  let q = i & 3u;
  let block = 32u * (i >> 2u) + q;
  line_put(block, 4u, turn_eight_back(shift_eight(line_eight(block, 4u), 6u * q, true)));
  workgroupBarrier();
  let m = i & 31u;
  let first = i >> 5u;
  let at = m + 256u * first;
  line_put(at, 32u, turn_eight_back(root_eight(line_eight(at, 32u), m, first, true)));
  workgroupBarrier();
  return turn_eight_back(shift_eight(line_eight(i, 256u), 3u * (i >> 5u), true));
}

// How far from its pixel a point at `at` of the iris's block lies: the
// block goes round, and what it is multiplied with reads it backwards.
fn iris_from(at: u32) -> i32 {
  return select(i32(LINE) - i32(at), -i32(at), at <= LINE / 2u);
}

// What the centre `x` across weighs in a row whose outline and core cover
// the columns `lies` and `core`: 2^16, less the share pushed out of the
// core — over how many points a block has, 2^22, as the way back gives that
// many times over.
fn iris_weighs(x: i32, lies: vec2<i32>, core: vec2<i32>, pushed: u32) -> vec2<u32> {
  if (x < lies.x || x > lies.y) {
    return vec2<u32>(0u);
  }
  return prime_shift(vec2<u32>(65536u - select(0u, pushed, x >= core.x && x <= core.y), 0u), 170u);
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

@compute @workgroup_size(256)
fn spectrum_iris_rows(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let y = iris_from(group.x);
  var lies = vec2<i32>(1, 0);
  var core = vec2<i32>(1, 0);
  if (abs(y) <= i32(spectrum.reach)) {
    let row = u32(y + i32(spectrum.reach));
    lies = iris_columns(2u * spectrum.circle, row);
    core = iris_columns(2u * spectrum.circle + 1u, row);
  }
  let pushed = iris_pushed();
  line_turned(i, Eight(
    iris_weighs(iris_from(i), lies, core, pushed),
    iris_weighs(iris_from(i + 256u), lies, core, pushed),
    iris_weighs(iris_from(i + 512u), lies, core, pushed),
    iris_weighs(iris_from(i + 768u), lies, core, pushed),
    iris_weighs(iris_from(i + 1024u), lies, core, pushed),
    iris_weighs(iris_from(i + 1280u), lies, core, pushed),
    iris_weighs(iris_from(i + 1536u), lies, core, pushed),
    iris_weighs(iris_from(i + 1792u), lies, core, pushed),
  ));
  for (var at = 4u * i; at < LINE; at += 1024u) {
    let last = line_last(at);
    let to = group.x * LINE + at;
    iris[to] = last.a;
    iris[to + 1u] = last.b;
    iris[to + 2u] = last.c;
    iris[to + 3u] = last.d;
  }
}

@compute @workgroup_size(256)
fn spectrum_iris_columns(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let first_at = i * LINE + group.x;
  let step = 256u * LINE;
  line_turned(i, Eight(
    iris[first_at], iris[first_at + step], iris[first_at + 2u * step], iris[first_at + 3u * step],
    iris[first_at + 4u * step], iris[first_at + 5u * step], iris[first_at + 6u * step], iris[first_at + 7u * step],
  ));
  for (var at = 4u * i; at < LINE; at += 1024u) {
    let last = line_last(at);
    iris[at * LINE + group.x] = last.a;
    iris[(at + 1u) * LINE + group.x] = last.b;
    iris[(at + 2u) * LINE + group.x] = last.c;
    iris[(at + 3u) * LINE + group.x] = last.d;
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

@compute @workgroup_size(256)
fn spectrum_rows(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let y = edge_at(spectrum.block_y + i32(group.x), spectrum.paper_top, spectrum.paper_bottom, spectrum.edge);
  let there = y >= spectrum.paper_top && y < spectrum.paper_bottom;
  line_turned(i, Eight(
    picture_at(i, y, there),
    picture_at(i + 256u, y, there),
    picture_at(i + 512u, y, there),
    picture_at(i + 768u, y, there),
    picture_at(i + 1024u, y, there),
    picture_at(i + 1280u, y, there),
    picture_at(i + 1536u, y, there),
    picture_at(i + 1792u, y, there),
  ));
  for (var at = 4u * i; at < LINE; at += 1024u) {
    let last = line_last(at);
    let to = group.x * LINE + at;
    points[to] = last.a;
    points[to + 1u] = last.b;
    points[to + 2u] = last.c;
    points[to + 3u] = last.d;
  }
}

@compute @workgroup_size(256)
fn spectrum_columns(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let first_at = i * LINE + group.x;
  line_turned(i, points_eight(first_at, 256u * LINE));
  for (var at = 4u * i; at < LINE; at += 1024u) {
    let last = line_last(at);
    let by = at * LINE + group.x;
    line_first_back(at, Four(
      prime_mul(last.a, iris[by]),
      prime_mul(last.b, iris[by + LINE]),
      prime_mul(last.c, iris[by + 2u * LINE]),
      prime_mul(last.d, iris[by + 3u * LINE]),
    ));
  }
  put_eight(first_at, 256u * LINE, line_turned_back(i));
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

@compute @workgroup_size(256)
fn spectrum_means(@builtin(workgroup_id) group: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let y = spectrum.block_y + i32(group.x);
  if (y < spectrum.put_top || y >= spectrum.put_bottom) {
    return;
  }
  for (var at = 4u * i; at < LINE; at += 1024u) {
    let first_at = group.x * LINE + at;
    line_first_back(at, Four(points[first_at], points[first_at + 1u], points[first_at + 2u], points[first_at + 3u]));
  }
  let sums = line_turned_back(i);
  let weight = wide_sub(wide_mul_u32(iris_covers(0u), 65536u), wide_mul_u32(iris_covers(1u), iris_pushed()));
  mean_put(i, y, sums.a, weight);
  mean_put(i + 256u, y, sums.b, weight);
  mean_put(i + 512u, y, sums.c, weight);
  mean_put(i + 768u, y, sums.d, weight);
  mean_put(i + 1024u, y, sums.e, weight);
  mean_put(i + 1280u, y, sums.f, weight);
  mean_put(i + 1536u, y, sums.g, weight);
  mean_put(i + 1792u, y, sums.h, weight);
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
