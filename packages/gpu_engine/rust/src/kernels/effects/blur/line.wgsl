// A blur along a way — a directional blur's line, a radial blur's circle
// or ray (the app's directional_blur.frag, `LineBoxPass`) — by the integer
// spec gpu-int-spec-canvas 1b (4/4): every pixel of the plate the mean of
// `taps` taps, the i-th at C + M_i·(at − C) + o_i — `at` the pixel's
// centre, M_i the tap's turn and scale (Q.20) and o_i its shift along the
// way (Q.16), both worked out by the CPU. A tap is the four pixels it falls
// between, weighed by Q.8 fractions that sum to 2^16 (the bilinear filter
// the app asks for); a pixel past the plate is read as the pass's edge has
// it (edge.wgsl) — nothing where it is Black, however near the plate the
// tap falls, so what a pixel is blurred to does not say where its plate
// ends. The taps are summed exactly and divided once.
//
// Where one turns or scales, where it falls is worked out exactly once a
// group of 8 × 8 pixels, for its first; for one further on it is further by
// whole words of the tap's map, which an i32 adds up to the same bit.
//
// Where no tap turns or scales, a tap falls as far from every pixel alike:
// the pass's taps are one list of pixels round each, each weighed by all
// of the taps that fall on it, which the CPU worked out (line.rs's
// `texels`) — the same sum, each pixel read once.
//
// Needs shared/wide.wgsl, held.wgsl and edge.wgsl before it.

// One pass: where its taps begin in `taps` and how many, the centre C
// (Q.16), the plate's pixels, [left, right) × [top, bottom), what it reads
// past them (edge.wgsl's word), and the rows of it this pass puts,
// [put_top, put_bottom) — a band's (line.rs's `puts`). `texels` is how many
// pixels its taps fall on, listed from `taps_at` instead of the taps where
// none of them turns or scales — nought where one does.
struct LinePass {
  taps_at: u32,
  taps: u32,
  texels: u32,
  centre_x: i32,
  centre_y: i32,
  left: i32,
  top: i32,
  right: i32,
  bottom: i32,
  edge: u32,
  put_top: i32,
  put_bottom: i32,
}

@group(0) @binding(3) var<uniform> line_: LinePass;
// Six words a tap: M_i's a, b, c, d (Q.20) — x' = a·dx + b·dy,
// y' = c·dx + d·dy — then o_i's x and y (Q.16). Or three a pixel the taps
// fall on: how far across and down it lies, and its weight.
@group(0) @binding(4) var<storage, read> taps: array<u32>;

const LINE_GROUP: i32 = 8;

// Where each tap of the group's first pixel falls, across and down: the
// pixel whose centre it is past, and how far, Q.20.
struct LineFall {
  pixel: vec2<i32>,
  past: vec2<i32>,
}

var<workgroup> falls: array<LineFall, 32>;

fn line_word(at: u32) -> i32 {
  return bitcast<i32>(taps[at]);
}

// A tap of the pixel `way` from the centre (Q.16) along one axis: the
// centre, the map's row over that way, and the shift. The row is Q.36, and
// its place in Q.16 the nearest: half of one is added here and its last four
// bits left on, so that `line_turned` may add whole words of Q.20 before
// they go — what is under those cannot change what comes of it.
fn line_axis(centre: i32, row: vec2<i32>, way: array<Wide, 2>, shift: i32) -> vec2<i32> {
  let turned = wide_add(wide_mul(wide(row.x), way[0]), wide_mul(wide(row.y), way[1]));
  let from_centre = wide_shr(wide_add(turned, Wide(1u << 19u, 0u)), 16u);
  let shifted = wide_sub(wide_add(wide(centre), wide(shift)), wide(32768));
  let at = wide_add(from_centre, wide_shl(shifted, 4u));
  return vec2<i32>(bitcast<i32>(wide_shr(at, 20u).x), bitcast<i32>(at.x & 0xfffffu));
}

// Where tap `i` of the pixel `first` falls.
fn line_fall(i: u32, first: vec2<i32>) -> LineFall {
  let at = line_.taps_at + i * 6u;
  let way = array<Wide, 2>(
    wide_sub(wide(first.x * 65536 + 32768), wide(line_.centre_x)),
    wide_sub(wide(first.y * 65536 + 32768), wide(line_.centre_y)),
  );
  let across = line_axis(
    line_.centre_x, vec2<i32>(line_word(at), line_word(at + 1u)), way, line_word(at + 4u),
  );
  let down = line_axis(
    line_.centre_y, vec2<i32>(line_word(at + 2u), line_word(at + 3u)), way, line_word(at + 5u),
  );
  return LineFall(vec2<i32>(across.x, down.x), vec2<i32>(across.y, down.y));
}

// The pixel at (x, y) — past the plate as the pass's edge has it: nothing
// where it is Black.
fn line_texel(x: i32, y: i32) -> vec4<u32> {
  let past = x < line_.left || x >= line_.right || y < line_.top || y >= line_.bottom;
  if (past && line_.edge == EDGE_NOTHING) {
    return vec4<u32>(0u);
  }
  return held_read(
    edge_at(x, line_.left, line_.right, line_.edge),
    edge_at(y, line_.top, line_.bottom, line_.edge),
  );
}

// A tap `past` (Q.8) the centre of `pixel`, right and down: the four pixels
// it falls between, each weighed by how near — 2^16 in all, so a channel's
// sum stays a u32.
fn line_tap(pixel: vec2<i32>, past: vec2<u32>) -> vec4<u32> {
  let short = 256u - past;
  return line_texel(pixel.x, pixel.y) * (short.x * short.y)
    + line_texel(pixel.x + 1, pixel.y) * (past.x * short.y)
    + line_texel(pixel.x, pixel.y + 1) * (short.x * past.y)
    + line_texel(pixel.x + 1, pixel.y + 1) * (past.x * past.y);
}

// The mean of the pass's taps, whose sum is high · 2^16 + low, each of the
// two within a word with half the taps added: the sum over taps · 2^16,
// rounded half up — divided by 2^16 first, then by the taps, which is the
// same floor. ↩️Divided whole, a digit at a time on four words each channel
// (`wide_divr`).
fn line_mean(high: vec4<u32>, low: vec4<u32>) -> vec4<u32> {
  return (high + ((low + (line_.taps << 15u)) >> vec4<u32>(16u))) / line_.taps;
}

// The pixel `within` its group of a pass whose taps turn or scale. A map's
// entries are under 2^24 (line.rs), so seven of two of them stay an i32.
fn line_turned(within: vec2<i32>) -> vec4<u32> {
  var high = vec4<u32>(0u);
  var low = vec4<u32>(0u);
  for (var i = 0u; i < line_.taps; i++) {
    let at = line_.taps_at + i * 6u;
    let past = falls[i].past + vec2<i32>(
      line_word(at) * within.x + line_word(at + 1u) * within.y,
      line_word(at + 2u) * within.x + line_word(at + 3u) * within.y,
    );
    let share = ((past >> vec2<u32>(4u)) & vec2<i32>(0xffff)) + 128;
    let tap = line_tap(
      falls[i].pixel + (past >> vec2<u32>(20u)), vec2<u32>(share >> vec2<u32>(8u)),
    );
    high += tap >> vec4<u32>(16u);
    low += tap & vec4<u32>(0xffffu);
  }
  return line_mean(high, low);
}

// Pixel (x, y) of a pass whose taps all fall as far from every pixel: at
// most 128 pixels, whose weights are 2^21 in all at most — so the sum of
// their high bytes' shares is under 2^29, and of their low bytes' under
// 2^31.
fn line_straight(x: i32, y: i32) -> vec4<u32> {
  var high = vec4<u32>(0u);
  var low = vec4<u32>(0u);
  for (var i = 0u; i < line_.texels; i++) {
    let at = line_.taps_at + i * 3u;
    let texel = line_texel(x + line_word(at), y + line_word(at + 1u));
    let weight = taps[at + 2u];
    high += texel * (weight >> 8u);
    low += texel * (weight & 0xffu);
  }
  return line_mean(high >> vec4<u32>(8u), ((high & vec4<u32>(0xffu)) << vec4<u32>(8u)) + low);
}

@compute @workgroup_size(8, 8, 1)
fn line_blur(
  @builtin(workgroup_id) group: vec3<u32>,
  @builtin(local_invocation_id) local: vec3<u32>,
  @builtin(local_invocation_index) index: u32,
) {
  let first = vec2<i32>(line_.left, line_.put_top) + vec2<i32>(held_group(group).xy) * LINE_GROUP;
  // The group's 64 share the pass's taps out, 32 at the most: one each.
  if (line_.texels == 0u && index < line_.taps) {
    falls[index] = line_fall(index, first);
  }
  workgroupBarrier();
  let within = vec2<i32>(local.xy);
  let x = first.x + within.x;
  let y = first.y + within.y;
  // Only the band's rows. Past them the band after puts its own, so no test
  // of this machine tells `put_bottom` from the plate's bottom (mutant b19,
  // 11-07) — but a pass between two others puts a plane only as tall as its
  // rows, and a write past a buffer lands where the device likes: dropped
  // on DX12, on its last word where Metal clamps the index.
  if (x >= line_.right || y >= line_.put_bottom) {
    return;
  }
  if (line_.texels > 0u) {
    held_write(x, y, line_straight(x, y));
  } else {
    held_write(x, y, line_turned(within));
  }
}
