// A picture's colours as OKLab has them, in the place of its red, green and
// blue: how light each pixel is, how red and how yellow — the two a half up,
// so that none lies under nothing. What fx Find Edges tells an edge by
// (blur/edges.wgsl), worked out once for a pixel and not again for each that
// lies beside it. The alpha is kept, and what is put is premultiplied by it,
// as any picture is.
//
// It has no word but OKLab's table. Needs oklab.wgsl.

fn in_lab_16(pixel: vec4<u32>) -> vec4<u32> {
  let up = vec3<i32>(0, OKLAB_ONE / 2, OKLAB_ONE / 2);
  // No screen's colour lies past these: a red's is 0.23 up, a blue's 0.32
  // down.
  let lab = vec3<u32>(clamp(oklab_of(pixel.xyz) + up, vec3<i32>(0), vec3<i32>(OKLAB_ONE)));
  // 2^18 as 65535, to the nearest.
  return vec4<u32>((lab - (lab >> vec3<u32>(16u)) + 2u) >> vec3<u32>(2u), pixel.w);
}
