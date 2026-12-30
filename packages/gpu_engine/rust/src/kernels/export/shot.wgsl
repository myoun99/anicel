// A frame the export makes of a shot (gpu-export-path ①⑵): the picture a
// surface shows, laid over the frame's ground in the one pass — each pixel
// taking of it what a cover says where one is given, and only within the
// pixels named — by the law every picture is laid over a frame by
// (laid_over.wgsl). The frame is premultiplied RGBA, `params.width` words a
// row with nothing between, as every frame the export makes.
//
// 🚨THE SURFACE IS READ AS IT LIES, once. ↩️Its texels were copied into
// rows, the frame's own cleared, the ground laid over all of them and the
// rows over that — four passes over a frame's bytes (card
// an-exports-frames-take-the-gpus-memory-anew-each, 2026-12-30: 🔬an export
// of 144 frames of 2340×1654 as PNGs, the Surface, release, by the GPU's
// own clock: 5.8 ms of a frame's 18, the copy alone 3.5).
//
// Needs laid_over.wgsl and what it needs before it.

struct Params {
  width: u32,
  // The first of the rows a pass puts, and how many: a pass binds the band
  // of rows it puts, not the frame whole (board
  // the-engine-binds-a-plane-past-the-device-limit, 2026-11-17).
  first_row: u32,
  rows: u32,
  // Straight, red the low byte: what lies under the picture.
  ground: u32,
  // The pixels the picture is laid within: [left, top, right, bottom).
  left: u32,
  top: u32,
  right: u32,
  bottom: u32,
  // 1: `cover` holds a byte a pixel of the frame, four a word, the low byte
  // first — how much of the picture each pixel takes.
  covered: u32,
  // The word of the frame, and of the cover, its binding begins on.
  frame_base: u32,
  cover_base: u32,
  pad0: u32,
}

@group(0) @binding(0) var<uniform> params: Params;
@group(0) @binding(1) var shown: texture_2d<f32>;
@group(0) @binding(2) var<storage, read_write> frame: array<u32>;
@group(0) @binding(3) var<storage, read> cover: array<u32>;

// How much of the picture the frame's pixel (x, y) takes, its `at`th.
fn taken(x: u32, y: u32, at: u32) -> u32 {
  if (x < params.left || x >= params.right || y < params.top || y >= params.bottom) {
    return 0u;
  }
  if (params.covered == 0u) {
    return 255u;
  }
  return (cover[at / 4u - params.cover_base] >> (at % 4u * 8u)) & 0xffu;
}

@compute @workgroup_size(64)
fn shot_pass(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= params.width || id.y >= params.rows) {
    return;
  }
  let y = params.first_row + id.y;
  let at = y * params.width + id.x;
  // A texel's bytes come back whole: a byte over 255 is a float that packs
  // to it.
  let word = pack4x8unorm(textureLoad(shown, vec2<u32>(id.x, y), 0));
  let ground = laid_over(premultiply8(params.ground), 0u, W_ONE, 255u);
  frame[at - params.frame_base] = laid_over(word, ground, W_ONE, taken(id.x, y, at));
}
