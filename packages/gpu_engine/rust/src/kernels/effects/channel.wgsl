// What one number of a straight pixel is, by the place it has in the menus:
// what fx Shift Channels takes a channel from (shift.wgsl), and what of a
// row's picture tells the effects that read one (blur/told.wgsl). Needs
// hexcone.wgsl and shared/luma.wgsl.

// A hue on the 16-bit scale, rounded: 65535 of its sixths, and the sixths
// over, apart — a product of the whole would not fit a word.
fn channel_round(hue: u32) -> u32 {
  let over = hue % 6u;
  return ((hue / 6u) * 65535u + over * 10922u + (over >> 1u) + 32768u) >> 16u;
}

// Its channels as far apart as they are of what they could be at that
// lightness: HSL's saturation (CSS Color 4 §7), none of black and of white.
fn channel_saturation(at: Hls) -> u32 {
  let share = hls_share(at.chroma, max(hls_most(at.light), 1u));
  return share - select(0u, 1u, share > 32768u);
}

// The alpha, the red, the green, the blue; how bright it is; its hue, all the
// way round at one; its lightness; its saturation; all there is; nothing.
// `at` is where its colour lies.
fn channel_from(source: u32, pixel: vec4<u32>, at: Hls) -> u32 {
  switch (source) {
    case 0u: { return pixel.w; }
    case 1u: { return pixel.x; }
    case 2u: { return pixel.y; }
    case 3u: { return pixel.z; }
    case 4u: { return luma(pixel.xyz); }
    case 5u: { return channel_round(at.hue); }
    case 6u: { return (at.light + 1u) >> 1u; }
    case 7u: { return channel_saturation(at); }
    case 8u: { return 65535u; }
    default: { return 0u; }
  }
}
