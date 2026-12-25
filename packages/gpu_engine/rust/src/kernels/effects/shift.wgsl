// A straight pixel's channels taken from others: fx Shift Channels, After
// Effects' own (card eleven-colour-effects-join-the-fx-list). Needs
// hexcone.wgsl and shared/luma.wgsl.
//
// Where the alpha, the red, the green and the blue are each taken from are
// four words its host reads through
//   fn law_word(at: u32) -> u32
// , in the order of After Effects' menu: the alpha, the red, the green, the
// blue; how bright it is; its hue, all the way round at one; its lightness;
// its saturation, how far its channels lie apart by as much as they could at
// that lightness; all there is; nothing. The app runs the same over the one
// pixel the eyedropper reads (`core/channel_shift.dart`).

// A hue on the 16-bit scale, rounded: 65535 of its sixths, and the sixths
// over, apart — a product of the whole would not fit a word.
fn shift_round(hue: u32) -> u32 {
  return ((hue / 6u) * 65535u + (((hue % 6u) * 21845u) >> 1u) + 32768u) >> 16u;
}

fn shift_from(source: u32, pixel: vec4<u32>, at: Hls) -> u32 {
  switch (source) {
    case 0u: { return pixel.w; }
    case 1u: { return pixel.x; }
    case 2u: { return pixel.y; }
    case 3u: { return pixel.z; }
    case 4u: { return luma_601(pixel.xyz); }
    case 5u: { return shift_round(at.hue); }
    case 6u: { return (at.light + 1u) >> 1u; }
    case 7u: { return blend_mul(at.chroma, hls_most(at.light)); }
    case 8u: { return 65535u; }
    default: { return 0u; }
  }
}

// The channels of a pixel, straight, taken so. A clear one is black before
// it is made to show, whatever its bytes hold — or stays clear, where not
// `shows`.
fn shift_16(pixel: vec4<u32>, shows: bool) -> vec4<u32> {
  if (pixel.w == 0u && !shows) {
    return vec4<u32>(0u);
  }
  let taken = select(pixel, vec4<u32>(0u), pixel.w == 0u);
  let at = hls_of(taken.xyz);
  return vec4<u32>(
    shift_from(law_word(1u), taken, at),
    shift_from(law_word(2u), taken, at),
    shift_from(law_word(3u), taken, at),
    shift_from(law_word(0u), taken, at),
  );
}
