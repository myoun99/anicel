// fx Gaussian Blur, a way a pass or two (gaussian.rs, 🗣️유저 gpu-canonical-
// store-Q2): each pixel it puts the sum of its weights over itself and the
// `taps` pixels either side of it, each `stride` pixels on from the last,
// on held.wgsl's premultiplied 16-bit scale, rounded half up once. The
// weights sum to 65536, so a sum of 65535s is 65535·65536 at most and, with
// the half, stays inside a u32 — and every sum on the way to it is less.
//
// Needs way.wgsl before it: each pass's own word is where its weights begin.

// Each pass's weights, its middle's first, in the passes' order.
@group(0) @binding(4) var<storage, read> gaussian_weights: array<u32>;

// 🚨★★WHAT A WORKGROUP READS IT READS ONCE, INTO A WINDOW IT SHARES
// (gaussian-shared-rows, 2026-11-08): a thread a pixel reading its own
// 2·taps + 1 from the tiles read each pixel that many times, and the
// pass grew with the reach — Blurriness 50 was 17.32 ms on the Surface's
// Arc 140V (2048 × 1152 both ways), past a frame for one picture alone.
// Now a workgroup's lines of pixels, and the taps past them either side,
// are read into the window once, a stretch of it at a time, and each
// thread sums its taps from there. The sum is of integers, so the order it
// is taken in changes no byte (the ledger's `effects/blur` holds that).
// Where the taps lie a stride apart a workgroup's pixels do too: those
// between are no tap of theirs, and another's.
//
// ⛔THE WINDOW IS 16 KiB, THE LEAST A DEVICE GIVES (WebGPU's default for
// `max_compute_workgroup_storage_size`, what the engine asks for): 2048
// pixels of two words. A reach past what one stretch holds takes more
// stretches through the same lines, not a device asked for more (관제
// 11-08 10:22).
//
// ⚠️IT IS NOT ZEROED FIRST (gaussian.rs builds it unzeroed — zeroing 16 KiB
// a workgroup cost more than the window saved at a small reach): a thread
// reads only words of the stretch its workgroup put before the barrier.
const GAUSSIAN_THREADS: u32 = 256u;
const GAUSSIAN_WINDOW: u32 = 2048u;
var<workgroup> gaussian_window: array<vec2<u32>, GAUSSIAN_WINDOW>;

// How many pixels side by side along a row a workgroup takes — the rest of
// its threads go a stride on from each other along the way: the columns'
// eight lines, 32 pixels down them; the rows' one line, 256 pixels along
// it, or where they go strides up to eight pixels of it, side by side.
// Gaussian.rs's `groups` counts the workgroups by these.
fn gaussian_beside(down: bool) -> u32 {
  return select(min(way_.stride, 8u), 8u, down);
}

// The pixel a workgroup puts or reads at `beside` of those side by side and
// `step` strides along from `first` of `line`: its line, and how far along.
fn gaussian_place(line: i32, first: i32, beside: u32, step: i32) -> vec2<i32> {
  let along = first + step * i32(way_.stride);
  if (way_.down == 1u) {
    return vec2<i32>(line + i32(beside), along);
  }
  return vec2<i32>(line, along + i32(beside));
}

// A thread a pixel: the threads beside each other take the pixels beside
// each other along a row, then the next along the way — so the reads into
// the window go along a row of the tiles either way. Every thread goes
// round every stretch, put or not: a barrier waits for all of them.
@compute @workgroup_size(256, 1, 1)
fn gaussian_blur(
  @builtin(workgroup_id) here: vec3<u32>,
  @builtin(local_invocation_index) thread: u32,
) {
  let group = held_group(here);
  let down = way_.down == 1u;
  let beside = gaussian_beside(down);
  let steps = GAUSSIAN_THREADS / beside;
  let stretch = i32(GAUSSIAN_WINDOW / beside);
  let taps = i32(way_.each_side);
  // The groups a stride apart of each other take the pixels between.
  let between = way_.stride / select(beside, 1u, down);
  let along = select(group.x, group.y, down);
  let first = way_.first
    + i32((along % between) * select(beside, 1u, down)
      + (along / between) * steps * way_.stride);
  let line_first = way_.line_first + i32(select(group.y, group.x * beside, down));
  let mine = i32(thread / beside);
  let put = gaussian_place(line_first, first, thread % beside, mine);
  let line = put.x;
  let p = put.y;

  // What the workgroup's taps cover, in strides from its first pixel:
  // [−taps, steps + taps).
  let end = i32(steps) + taps;
  let middle = way_.own;
  var sum = vec4<u32>(0u);
  for (var at = -taps; at < end; at += stretch) {
    let held = min(stretch, end - at);
    for (var k = thread; k < u32(held) * beside; k += GAUSSIAN_THREADS) {
      let tapped = gaussian_place(line_first, first, k % beside, at + i32(k / beside));
      // ⚖️Past its picture nothing is read, by a branch, where `way_tap` reads
      // and sets aside: on the Galaxy Tab's Adreno that cost a tenth at every
      // reach (100 pixels 42.6 → 45.6 ms, 500 pixels 99.9 → 108.2; board
      // a-gaussian-blur-costs-a-tenth-more-on-the-galaxy, 검증/메인PC
      // 2026-12-25). This branch loses no pixel there, as one in a box's sum
      // did (way.wgsl's `way_reads`): 156 blurs, of every edge and thirteen
      // reaches, came out the same byte for byte.
      var pixel = vec2<u32>(0u);
      if (way_reads(tapped.x, tapped.y)) {
        let place = way_place(tapped.x, tapped.y);
        pixel = blend_pack16(held_read(place.x, place.y));
      }
      gaussian_window[k] = pixel;
    }
    workgroupBarrier();
    // By the tap's distance, not its place: the threads of a stretch held
    // whole all read the same weight at once.
    let low = max(-taps, at - mine);
    let high = min(taps, at + held - 1 - mine);
    for (var d = low; d <= high; d++) {
      let weight = gaussian_weights[middle + u32(abs(d))];
      let tap = gaussian_window[u32(mine + d - at) * beside + thread % beside];
      sum += weight * blend_unpack16(tap);
    }
    workgroupBarrier();
  }

  if (p >= way_.end || line >= way_.line_end) {
    return;
  }
  way_put(line, p, (sum + vec4<u32>(32768u)) >> vec4<u32>(16u));
}
