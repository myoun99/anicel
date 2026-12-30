// A PNG of four channels takes the frame straight (`frame_straight`):
// RGBA, red the low byte of a pixel's word — a row's bytes in the PNG's own
// order.
// Needs tile.wgsl and its picture's reads (frame_shown.wgsl) before it.

const PIXEL_BYTES: u32 = 4u;

fn pixel_word(x: u32, y: u32) -> u32 {
  return frame_straight(x, y);
}
