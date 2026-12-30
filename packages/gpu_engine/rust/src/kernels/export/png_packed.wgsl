// A PNG whose bytes lie packed — `PIXEL_BYTES` a pixel, row after row with
// nothing between: three, the over-the-ground pass's (over_ground.wgsl);
// four, a picture's straight RGBA as the app hands it (an animated PNG's
// frame, `gpu_engine_export_png_straight`). One read for both, the count
// set where the pass is compiled.

override PIXEL_BYTES: u32 = 3u;

@group(0) @binding(1) var<storage, read> source: array<u32>;

// Pixel (x, y)'s bytes, the first the low one, and nothing over them.
fn pixel_word(x: u32, y: u32) -> u32 {
  let at = (y * params.width + x) * PIXEL_BYTES;
  // A pass binds the rows it reads, from the word `params.frame_base`
  // (png.wgsl).
  let word = at / 4u - params.frame_base;
  let shift = at % 4u * 8u;
  var bytes = source[word] >> shift;
  // Its last bytes lie in the next word, where it does not end in this one
  // — asked for only then: the picture's last pixel has none after it.
  if (at % 4u + PIXEL_BYTES > 4u) {
    bytes |= source[word + 1u] << (32u - shift);
  }
  return bytes & (0xffffffffu >> (32u - PIXEL_BYTES * 8u));
}
