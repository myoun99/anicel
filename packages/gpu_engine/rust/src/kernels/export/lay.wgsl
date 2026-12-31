// Lays a picture over the frame an export makes (gpu-export-path ①⑵), at a
// strength, under a cover where one is given: what a shot shows over its
// picture, a cel's ink cut to its box, and what a frame holds past the
// pictures it is made with (stack.wgsl) — so what a writer takes is read
// back once.
//
// The picture is a frame's rows (frame_shown.wgsl: premultiplied RGBA,
// `params.stride` words a row). The frame laid onto is premultiplied RGBA,
// `params.onto_stride` words a row. laid_over.wgsl has the law.
//
// Needs laid_over.wgsl and what it needs before it, and covering.wgsl.

struct Params {
  // The source's words a row, as frame_shown.wgsl reads it.
  stride: u32,
  // The frame laid onto: its words a row, and a cover's bytes a row.
  onto_stride: u32,
  // The box laid: its top-left on the frame laid onto, its size, and the
  // source's pixel at that top-left.
  x0: u32,
  y0: u32,
  width: u32,
  height: u32,
  sx: u32,
  sy: u32,
  // The source's strength, 65535 whole (blend.wgsl's scale): W_ONE lays
  // it as it is.
  opacity: u32,
  // 1: each pixel takes of the source what the cover says (covering.wgsl).
  covered: u32,
  // The word of the frame laid onto, of the cover, and of the source, its
  // binding begins on: a pass binds the band of rows it lays, not the
  // frame whole (board the-engine-binds-a-plane-past-the-device-limit,
  // 2026-11-17). frame_shown.wgsl takes the source's off its reads, as
  // every pass's.
  onto_base: u32,
  cover_base: u32,
  frame_base: u32,
  pad0: u32,
  pad1: u32,
  pad2: u32,
}

@group(0) @binding(0) var<uniform> params: Params;
@group(0) @binding(2) var<storage, read_write> onto: array<u32>;

@compute @workgroup_size(64)
fn lay_pass(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= params.width || id.y >= params.height) {
    return;
  }
  let x = params.x0 + id.x;
  let y = params.y0 + id.y;
  let at = y * params.onto_stride + x;
  let word = frame_premultiplied(params.sx + id.x, params.sy + id.y);
  var cover = 255u;
  if (params.covered == 1u) {
    cover = covering(at);
  }
  let under = onto[at - params.onto_base];
  onto[at - params.onto_base] = laid_over(word, under, params.opacity, cover);
}
