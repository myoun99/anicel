// The picture an export converts, as the screen shows it (gpu-export-path
// ①⑴): its pixels row after row, `params.stride` words from one row to the
// next (`Shown`, mod.rs) — premultiplied, as every surface the app shows is
// (premultiply.wgsl), red the low byte. Each pass reads its picture through
// the three reads below alone.
//
// A pass binds the rows it reads, not the frame whole (board
// conversions-bind-a-frame-past-the-device-limit, 2026-11-17): its binding
// begins on the frame's word `params.frame_base` (`convert`, mod.rs), taken
// off every word here.

@group(0) @binding(1) var<storage, read> frame: array<u32>;

// Pixel (x, y)'s word in the rows bound.
fn shown_word(x: u32, y: u32) -> u32 {
  return y * params.stride + x - params.frame_base;
}

fn frame_premultiplied(x: u32, y: u32) -> u32 {
  return frame[shown_word(x, y)];
}

fn frame_alpha(x: u32, y: u32) -> u32 {
  return frame[shown_word(x, y)] >> 24u;
}

// The premultiplied pixel made straight: each colour byte times 255 over
// its alpha, rounded half up and at most 255 — what a writer that keeps
// the alpha takes. ⚠️The engine's own law (저장 2026-11-11): the app had
// none to keep — it asked Flutter for straight bytes (`rawStraightRgba`,
// still_image_encoders.dart), whose division is the device's — and the
// user asked the files to agree with each other, not with the old ones
// (11-08 「바뀌고 나서만 동일하면되」). Every device gives one byte
// ([`divided`]). Alpha 255 gives the word back; alpha 0, nothing.
fn frame_straight(x: u32, y: u32) -> u32 {
  let word = frame_premultiplied(x, y);
  let alpha = word >> 24u;
  if (alpha == 255u) {
    return word;
  }
  if (alpha == 0u) {
    return 0u;
  }
  let colours = (vec3<u32>(word) >> vec3<u32>(0u, 8u, 16u)) & vec3<u32>(0xffu);
  let straight = divided(colours * 255u + alpha / 2u, alpha);
  let bytes = min(straight, vec3<u32>(255u)) << vec3<u32>(0u, 8u, 16u);
  return alpha << 24u | bytes.x | bytes.y | bytes.z;
}

// Each of `over` divided by `by` and rounded down — `by` 1 to 255, each of
// `over` under 2^16. One division for the three, and a float's, which each
// device rounds as it will: integers set right what that leaves, so every
// device gives one answer (fill.wgsl). WGSL holds the two steps to 3 units
// in the last place, so they are off by under 65536 · 3 / 2^23 / `by` — a
// fortieth of what a quotient is short of the next whole number at least:
// `near` is the answer or, where that is whole, the one under it.
//
// ↩️Three divisions of integers, till 2026-12-30, which a GPU has no
// instruction for: a see-through frame's PNG pass took a fifth longer by
// them (png.wgsl's 🔬).
fn divided(over: vec3<u32>, by: u32) -> vec3<u32> {
  let near = vec3<u32>(vec3<f32>(over) * (1.0 / f32(by)));
  return near + vec3<u32>(over - near * by >= vec3<u32>(by));
}
