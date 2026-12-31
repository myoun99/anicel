// How much of what a pass lays each pixel of a frame takes: a byte a pixel
// of the frame laid onto, four a word, the low byte first (`Cover`,
// lay.rs). For the passes that cut a picture at the canvas's edge as a view
// does: lay.wgsl, shot.wgsl.
//
// Needs `cover_base` in the pass's params: the word of the cover its
// binding begins on.

@group(0) @binding(3) var<storage, read> cover: array<u32>;

// The cover's byte at the frame's pixel `index`.
fn covering(index: u32) -> u32 {
  return (cover[index / 4u - params.cover_base] >> (index % 4u * 8u)) & 0xffu;
}
