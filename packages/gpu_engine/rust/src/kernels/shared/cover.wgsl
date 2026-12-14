// One triangle over the whole target, (−1, −1) (3, −1) (−1, 3): the
// scissor says which of its pixels a draw makes — the grid screen's lay
// (timeline/grid/lay.wgsl) and the screen's draws (composite/drawn.wgsl).
@vertex
fn cover(@builtin(vertex_index) corner: u32) -> @builtin(position) vec4<f32> {
  let at = vec2<f32>(f32((corner << 1u) & 2u), f32(corner & 2u));
  return vec4<f32>(at * 2.0 - 1.0, 0.0, 1.0);
}
