// A PNG's rows under their filters (gpu-export-path ①e): each row led by
// the byte of the filter that leaves it smallest, then the row under it —
// the bytes a writer deflates as they are, so the CPU's filter pass goes.
//
// The law, and its one place: every PNG this app writes under filters is
// filtered here (↩️the app kept a twin in Dart, `PngImageData`, till its
// last writer — an animated PNG's frames — came here, 2026-11-16). Byte x
// of a row, with a the byte a pixel to its left, b the byte above it and c
// the byte above a — each 0 off the picture —, is under filter 0 to 4 x
// minus 0, a, b, (a + b) >> 1 or Paeth(a, b, c), mod 256 (the reader
// unfilters by the same Paeth, `pngPaeth`). A row's cost under a filter is
// the sum of its bytes read as signed — f under 128, 256 − f from it —,
// and the least wins, a tie to the lower filter.
//
// A row is a workgroup's: its filters read only it and the row above as it
// was, so rows go apart. The costs add in workgroup atomics — integer sums,
// the same in any order. Each row's out starts on a word of its own, filled
// out with zeros: no two groups write one word, and a row costs at most
// three bytes more.
//
// THE LANES WALK THE ROW IN SHORT RUNS LYING SIDE BY SIDE ([`RUN`]), and
// the next side by side past those. A run goes pixel after pixel, so what a
// pixel's filters read to its left is what the pixel before it was: two
// pixels read for each ([`next`]), its own and the one above, and the two
// before the run's first, their bytes filtered beside each other. And the
// runs are side by side so that what the lanes read at once lies together,
// a few lines of the GPU's cache for the 64 of them.
//
// 🔬A frame of 3840×2160 on the Surface's GPU, by its own clock (png_cost.rs,
// 2026-12-30; card an-exports-png-pass-reads-a-pixel-thirty-times), one
// opaque — a picture on paper — and one see-through: 1.6 ms and 3.0.
// ↩️Each lane walked one run, a sixty-fourth of the row, for a day before:
// 8.6 and 6.5, a line of the cache for each lane at each pixel. ↩️Before
// that it took every 64th BYTE and read four pixels for each, made straight
// anew each time, 32 reads a pixel over the two walks: 4.1 and 19.
//
// ⛔NO ARRAY OF A LANE'S OWN READ BY AN INDEX THE LANE WORKS OUT: on the
// Galaxy Tab's GPU a kernel that holds one runs tens of times slower (🔬the
// fold, 2026-12-11), where neither the Surface nor the main PC shows it. So
// a lane's five sums are a word and a vector ([`Costs`]).
//
// Needs, before it, its source's `PIXEL_BYTES` and `pixel_word`
// (png_rgba.wgsl or png_packed.wgsl).

struct Params {
  // The frame's step from one row to the next (frame_shown.wgsl).
  stride: u32,
  // The picture.
  width: u32,
  height: u32,
  // Words a row of the out takes: its filter's byte and its own.
  row_words: u32,
  // The word of the source its binding begins on (frame_shown.wgsl
  // or png_packed.wgsl take it off), the first row this
  // band puts, and the word of the out its binding begins on: a pass binds
  // the rows it reads — a row's own and the one above — and puts
  // (`convert`, mod.rs).
  frame_base: u32,
  first_row: u32,
  out_base: u32,
  pad0: u32,
}

@group(0) @binding(0) var<uniform> params: Params;
@group(0) @binding(2) var<storage, read_write> rows: array<u32>;

const FILTERS: u32 = 5u;
const GROUP: u32 = 64u;
// The pixels, and the words of the out, a lane takes before the next lane's.
const RUN: u32 = 4u;

var<workgroup> costs: array<atomic<u32>, 5>;

// What a lane's run costs under each filter: under none, and under 1 to 4.
struct Costs {
  none: u32,
  others: vec4<u32>,
}

// A pixel's bytes and the three pixels' its filters predict them from, a
// byte a component — 0 where the pixel has none.
struct Around {
  x: vec4<i32>,
  a: vec4<i32>,
  b: vec4<i32>,
  c: vec4<i32>,
}

// The bytes of pixel (x, y).
fn pixel(x: u32, y: u32) -> vec4<i32> {
  let word = pixel_word(x, y);
  return vec4<i32>((vec4<u32>(word) >> vec4<u32>(0u, 8u, 16u, 24u)) & vec4<u32>(0xffu));
}

// The bytes of the pixel over (x, y).
//
// The top row has nothing above it: row y − 1 would wrap past the source,
// and a load out of bounds may give any word of it (WGSL, invalid memory
// references). This device gives 0, so no test here sees it go.
fn above(x: u32, y: u32) -> vec4<i32> {
  if (y == 0u) {
    return vec4<i32>();
  }
  return pixel(x, y - 1u);
}

// What [`next`] reads of the pixel before (x, y), a run's first: its bytes
// and those over it.
fn before(x: u32, y: u32) -> Around {
  var near = Around();
  if (x > 0u) {
    near.x = pixel(x - 1u, y);
    near.b = above(x - 1u, y);
  }
  return near;
}

// Pixel (x, y) and around it, `last` the pixel before it.
fn next(last: Around, x: u32, y: u32) -> Around {
  return Around(pixel(x, y), last.x, above(x, y), last.b);
}

// The Paeth predictor: of a, b and c, the one nearest a + b − c, a tie to
// the earlier (`pngPaeth`). Spelled as the law is: pa = pb with pa <= pc
// only when a = b, so `pa < pb` would answer the same — `<=` stays, read
// beside the law.
fn paeth(a: vec4<i32>, b: vec4<i32>, c: vec4<i32>) -> vec4<i32> {
  let p = a + b - c;
  let pa = abs(p - a);
  let pb = abs(p - b);
  let pc = abs(p - c);
  return select(select(c, b, pb <= pc), a, (pa <= pb) & (pa <= pc));
}

// The bytes `near` is about, under filter `kind`.
fn under(kind: u32, near: Around) -> vec4<i32> {
  var predicted = vec4<i32>();
  switch kind {
    case 1u: { predicted = near.a; }
    case 2u: { predicted = near.b; }
    case 3u: { predicted = (near.a + near.b) >> vec4<u32>(1u); }
    case 4u: { predicted = paeth(near.a, near.b, near.c); }
    default: {}
  }
  return (near.x - predicted) & vec4<i32>(0xff);
}

// What `bytes` cost: each read as signed, how far it is from 0.
fn cost_of(bytes: vec4<i32>) -> u32 {
  let far = min(bytes, vec4<i32>(256) - bytes);
  return u32(far.x + far.y + far.z + far.w);
}

// `sums` and what the bytes `near` is about cost.
fn adding(sums: Costs, near: Around) -> Costs {
  return Costs(
    sums.none + cost_of(under(0u, near)),
    sums.others + vec4<u32>(
      cost_of(under(1u, near)),
      cost_of(under(2u, near)),
      cost_of(under(3u, near)),
      cost_of(under(4u, near)),
    ),
  );
}

// The filter whose cost is least, a tie to the lower.
fn cheapest() -> u32 {
  var best = 0u;
  var best_cost = atomicLoad(&costs[0]);
  for (var kind = 1u; kind < FILTERS; kind += 1u) {
    let cost = atomicLoad(&costs[kind]);
    if (cost < best_cost) {
      best = kind;
      best_cost = cost;
    }
  }
  return best;
}

@compute @workgroup_size(64)
fn png_filter_pass(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_index) lane: u32,
) {
  let y = params.first_row + group.y;
  let stride = params.width * PIXEL_BYTES;
  var sums = Costs();
  for (var start = lane * RUN; start < params.width; start += GROUP * RUN) {
    var near = before(start, y);
    for (var x = start; x < min(start + RUN, params.width); x += 1u) {
      near = next(near, x, y);
      sums = adding(sums, near);
    }
  }
  atomicAdd(&costs[0], sums.none);
  atomicAdd(&costs[1], sums.others.x);
  atomicAdd(&costs[2], sums.others.y);
  atomicAdd(&costs[3], sums.others.z);
  atomicAdd(&costs[4], sums.others.w);
  workgroupBarrier();
  let best = cheapest();
  // Byte 0 of a row's out is its filter, byte k its byte k − 1 under it.
  for (var start = lane * RUN; start < params.row_words; start += GROUP * RUN) {
    // The pixel after the last one filtered, and that one's bytes, packed.
    var coming = (max(start * 4u, 1u) - 1u) / PIXEL_BYTES;
    var near = before(coming, y);
    var filtered = 0u;
    for (var w = start; w < min(start + RUN, params.row_words); w += 1u) {
      var word = 0u;
      for (var k = 0u; k < 4u; k += 1u) {
        let at = w * 4u + k;
        if (at == 0u) {
          word = best;
        } else if (at <= stride) {
          let i = at - 1u;
          if (i / PIXEL_BYTES == coming) {
            near = next(near, coming, y);
            let bytes = vec4<u32>(under(best, near)) << vec4<u32>(0u, 8u, 16u, 24u);
            filtered = bytes.x | bytes.y | bytes.z | bytes.w;
            coming += 1u;
          }
          word |= ((filtered >> (i % PIXEL_BYTES * 8u)) & 0xffu) << (k * 8u);
        }
      }
      rows[y * params.row_words + w - params.out_base] = word;
    }
  }
}
