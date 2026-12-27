// A straight pixel's channels taken from others: fx Shift Channels, After
// Effects' own (card eleven-colour-effects-join-the-fx-list). Needs
// channel.wgsl and what that needs.
//
// Where the alpha, the red, the green and the blue are each taken from are
// four words its host reads through
//   fn law_word(at: u32) -> u32
// , in the order of After Effects' menu (channel_from's). The app runs the
// same over the one pixel the eyedropper reads (`core/channel_shift.dart`).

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
    channel_from(law_word(1u), taken, at),
    channel_from(law_word(2u), taken, at),
    channel_from(law_word(3u), taken, at),
    channel_from(law_word(0u), taken, at),
  );
}
