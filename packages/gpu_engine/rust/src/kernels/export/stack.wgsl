// A frame the export makes of its ground and the pictures over it
// (gpu-export-path ①⑵): a stage's apron, the cut's picture, a track's
// veils — each laid over what lies under it at its strength, by the law
// every picture is laid over a frame by (laid_over.wgsl), and the frame put
// once. The frame is premultiplied RGBA, `params.width` words a row with
// nothing between, and so is each picture, the frame's own size.
//
// 🚨THE PICTURES ARE READ AND THE FRAME PUT, each once. ↩️A frame was
// cleared, its ground laid over it, and each picture over that: a pass
// each, every one of them reading and putting the frame again — five for
// a film's (card a-movie-waits-for-each-frames-write-before-it-makes-the-
// next, 2026-12-30).
//
// Needs laid_over.wgsl and what it needs before it.

struct Params {
  width: u32,
  // The first of the rows a pass puts: it binds the band of rows it puts,
  // not the frame whole (board the-engine-binds-a-plane-past-the-device-
  // limit, 2026-11-17).
  first_row: u32,
  // Straight, red the low byte: what lies under them all.
  ground: u32,
  // How many of the three pictures there are, bottom up.
  laid: u32,
  // Each one's strength, 65535 whole (blend.wgsl's scale).
  strengths: vec3<u32>,
  // The word of the frame, and of each picture, its binding begins on.
  frame_base: u32,
  bases: vec3<u32>,
}

@group(0) @binding(0) var<uniform> params: Params;
@group(0) @binding(1) var<storage, read> lowest: array<u32>;
@group(0) @binding(2) var<storage, read> middle: array<u32>;
@group(0) @binding(3) var<storage, read> highest: array<u32>;
@group(0) @binding(4) var<storage, read_write> frame: array<u32>;

@compute @workgroup_size(64)
fn stack_pass(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= params.width) {
    return;
  }
  let at = (params.first_row + id.y) * params.width + id.x;
  var word = premultiply8(params.ground);
  if (params.laid > 0u) {
    word = laid_over(lowest[at - params.bases.x], word, params.strengths.x, 255u);
  }
  if (params.laid > 1u) {
    word = laid_over(middle[at - params.bases.y], word, params.strengths.y, 255u);
  }
  if (params.laid > 2u) {
    word = laid_over(highest[at - params.bases.z], word, params.strengths.z, 255u);
  }
  frame[at - params.frame_base] = word;
}
