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

fn line_word(at: u32) -> i32 {
  return bitcast<i32>(taps[at]);
}

// A tap along one axis, Q.16: the centre, the map's row over the pixel's
// way from it (rounded from Q.36 once), and the shift.
fn line_axis(centre: i32, m: i32, n: i32, dx: Wide, dy: Wide, shift: i32) -> Wide {
  let turned = wide_round(wide_add(wide_mul(wide(m), dx), wide_mul(wide(n), dy)), 20u);
  return wide_add(wide_add(wide(centre), turned), wide(shift));
}

// Whether a tap at `p` (Q.16) lies within a pixel of the plate from `low`
// to `high` (pixels): past that no pixel it falls between is on it, and
// further on `p` is none an i32 holds.
fn line_by_plate(p: Wide, low: i32, high: i32) -> bool {
  return !wide_less(p, wide((low - 1) << 16u)) && !wide_less(wide((high + 1) << 16u), p);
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

// A tap at (px, py), Q.16, never past what an i32 holds (`line_by_plate`,
// line.rs): the four pixels it falls between, each weighed by how near —
// 2^16 in all, so a channel's sum stays a u32.
fn line_tap(px: i32, py: i32) -> vec4<u32> {
  let u = px - 32768;
  let v = py - 32768;
  let x = u >> 16u;
  let y = v >> 16u;
  let fx = u32(((u & 0xffff) + 128) >> 8u);
  let fy = u32(((v & 0xffff) + 128) >> 8u);
  return line_texel(x, y) * ((256u - fx) * (256u - fy))
    + line_texel(x + 1, y) * (fx * (256u - fy))
    + line_texel(x, y + 1) * ((256u - fx) * fy)
    + line_texel(x + 1, y + 1) * (fx * fy);
}

// The mean of the pass's taps, whose sum is high · 2^16 + low, each of the
// two within a word with half the taps added: the sum over taps · 2^16,
// rounded half up — divided by 2^16 first, then by the taps, which is the
// same floor. ↩️Divided whole, a digit at a time on four words each channel
// (`wide_divr`).
fn line_mean(high: vec4<u32>, low: vec4<u32>) -> vec4<u32> {
  return (high + ((low + (line_.taps << 15u)) >> vec4<u32>(16u))) / line_.taps;
}

// Pixel (x, y) of a pass whose taps turn or scale.
fn line_turned(x: i32, y: i32) -> vec4<u32> {
  let dx = wide_sub(wide(x * 65536 + 32768), wide(line_.centre_x));
  let dy = wide_sub(wide(y * 65536 + 32768), wide(line_.centre_y));
  var high = vec4<u32>(0u);
  var low = vec4<u32>(0u);
  for (var i = 0u; i < line_.taps; i++) {
    let at = line_.taps_at + i * 6u;
    let px = line_axis(
      line_.centre_x, line_word(at), line_word(at + 1u), dx, dy, line_word(at + 4u),
    );
    let py = line_axis(
      line_.centre_y, line_word(at + 2u), line_word(at + 3u), dx, dy, line_word(at + 5u),
    );
    if (line_.edge != EDGE_NOTHING || (line_by_plate(px, line_.left, line_.right)
        && line_by_plate(py, line_.top, line_.bottom))) {
      let tap = line_tap(bitcast<i32>(px.x), bitcast<i32>(py.x));
      high += tap >> vec4<u32>(16u);
      low += tap & vec4<u32>(0xffffu);
    }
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
fn line_blur(@builtin(global_invocation_id) id: vec3<u32>) {
  let x = line_.left + i32(id.x);
  let y = line_.put_top + i32(id.y);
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
    held_write(x, y, line_turned(x, y));
  }
}
