// The law one picture is laid over another by, as an export makes a frame
// (gpu-export-path ①⑵) — both premultiplied RGBA words, red the low byte,
// laid by the blend family's normal mode (blend.wgsl) by the law the
// composite lays a row by (blend_laid): on its 16-bit straight scale, and
// kept as bytes premultiplied between passes (premultiply.wgsl), which the
// conversions read. For the pass that lays over a frame (lay.wgsl) and the
// one that makes a frame of a shot (shot.wgsl).
//
// Needs shared/isqrt.wgsl, blend/blend.wgsl and premultiply.wgsl before it,
// and `cover_base` in the pass's params: the word of the cover its binding
// begins on.

// A premultiplied word on the blend family's scale: straight, 16 bits a
// channel. No alpha is no colour.
//
// 🚨THE COMPOSITE'S LAW, NOT A SECOND ONE (board
// the-engine-lays-a-picture-over-by-two-laws, measured 11-17 on the
// Surface): a frame's pictures are laid by blend_laid, as the plan's rows
// are. Laid over each other they still part from the rows by a step or two
// where both are see-through — 39,869 of 65,536 pixels, every alpha over
// every alpha — because what this reads is premultiplied bytes: a picture
// the app rasters, and the frame between pictures. A byte of colour times
// a small alpha keeps less than the byte, so this division finds the
// straight colour only to the nearest one that premultiplies to it, where
// the pool hands the composite c * 257 whole. In colours the bytes hold
// whole the two lay every pixel alike (lay_tests
// the_export_lays_a_picture_by_the_composite_s_law). ⛔Not to be evened
// out by a law of its own: the step is lost before the law runs.
fn widened(word: u32) -> vec4<u32> {
  let alpha = word >> 24u;
  if (alpha == 0u) {
    return vec4<u32>(0u);
  }
  return vec4<u32>(
    min(blend_div(word & 0xffu, alpha), W_ONE),
    min(blend_div((word >> 8u) & 0xffu, alpha), W_ONE),
    min(blend_div((word >> 16u) & 0xffu, alpha), W_ONE),
    alpha * 257u,
  );
}

// A straight 16-bit pixel back as the premultiplied word the frame keeps.
fn narrowed(pixel: vec4<u32>) -> u32 {
  return premultiply8(
    blend_to8(pixel.x) | (blend_to8(pixel.y) << 8u) | (blend_to8(pixel.z) << 16u)
      | (blend_to8(pixel.w) << 24u),
  );
}

// A byte a pixel of the frame laid onto, four a word, the low byte first:
// how much of what is laid each pixel takes (`Cover`, lay.rs).
@group(0) @binding(3) var<storage, read> cover: array<u32>;

// The cover's byte at the frame's pixel `index`.
fn covering(index: u32) -> u32 {
  return (cover[index / 4u - params.cover_base] >> (index % 4u * 8u)) & 0xffu;
}

// `word` laid over `under` at `opacity`, 65535 whole (blend.wgsl's scale):
// the pixel takes `cover` of it, 255 all.
fn laid_over(word: u32, under: u32, opacity: u32, cover: u32) -> u32 {
  return narrowed(blend_laid(BLEND_NORMAL, opacity, cover, widened(word), widened(under)));
}
