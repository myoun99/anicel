// Three numbers of 32 bits for three, each as likely as another and none
// telling the next: what a pixel is thrown by, from where it lies (pcg3d —
// Jarzynski and Olano, Hash Functions for GPU Rendering, 2020).
//
// 🚨STEP FOR STEP WITH THE APP'S `drawnNumbers` (core/drawn_numbers.dart),
// so a pixel is thrown alike whoever draws it, whenever, on any device.
fn drawn_numbers(from_place: vec3<u32>) -> vec3<u32> {
  var v = from_place * 1664525u + 1013904223u;
  v.x = v.x + v.y * v.z;
  v.y = v.y + v.z * v.x;
  v.z = v.z + v.x * v.y;
  v = v ^ (v >> vec3<u32>(16u));
  v.x = v.x + v.y * v.z;
  v.y = v.y + v.z * v.x;
  v.z = v.z + v.x * v.y;
  return v;
}

// A channel thrown up or down by what is `drawn` for it, the highest throw
// `wide` of 65535 over the lowest, and no farther than black or white.
// Needs blend/blend.wgsl.
fn drawn_thrown(value: u32, drawn: u32, wide: u32) -> u32 {
  let to = i32(value + blend_mul(drawn >> 16u, wide)) - i32(wide / 2u);
  return u32(clamp(to, 0, i32(W_ONE)));
}
