// fx Fast Box Blur, a box a pass (boxed.rs): the blur brush's box law
// (box.wgsl), a thread sliding its sum along a run of a line (pass.wgsl),
// over a way of a blur's picture (way.wgsl), whose own word is the 64ths of
// a pixel its boxes run on past their radius.
//
// Needs way.wgsl, box.wgsl and pass.wgsl before it.

const BLUR_PARTS: u32 = 64u;

fn blur_part() -> u32 {
  return way_.own;
}

fn blur_tap(line: i32, p: i32) -> vec4<u32> {
  return way_tap(line, p);
}

fn blur_put(line: i32, p: i32, mean: vec4<u32>) {
  way_put(line, p, mean);
}

@compute @workgroup_size(8, 8, 1)
fn box_blur(@builtin(global_invocation_id) here: vec3<u32>) {
  // The pixel a box runs a part into is one it reads, past its radius.
  let radius = way_.each_side - min(way_.own, 1u);
  let pass_ = BoxPass(way_.down, radius, way_.first, way_.end, way_.line_first, way_.line_end);
  blur_run(pass_, held_id(here));
}
