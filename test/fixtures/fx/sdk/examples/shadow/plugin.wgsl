// Shadow — draws the picture over a shadow of itself: the picture's alpha,
// moved by an offset and painted in a color. It shows the parts most
// plugins need: values of a few kinds, a reach (the shadow lands outside
// the picture), the canvas's scale, and mixing straight pixels.
//
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 PARK GUNWOO — the Anicel fx plugin SDK's LICENSE.

// Value `i`, an offset (a number: Q.16 canvas pixels), in output pixels:
// times the canvas's scale (Q.16), rounded half up. Each is cut to 8
// fraction bits first, so the product fits an i32 at any offset and scale.
fn offset(i: i32) -> i32 {
  return ((anicel_value(i, 0) >> 8u) * (anicel_scale() >> 8u) + 32768) >> 16u;
}

// Channel `k` of value `i`, a color (16 bits a channel), as a byte.
fn byte_of(i: i32, k: i32) -> u32 {
  return (u32(anicel_value(i, k)) * 255u + 32767u) / 65535u;
}

@compute @workgroup_size(16, 16)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  let picture = unpack4xU8(anicel_in(here.x, here.y));
  // The shadow here is the picture's alpha where the offset came from.
  let moved = unpack4xU8(anicel_in(here.x - offset(0), here.y - offset(1))).w;
  let shade = vec3<u32>(byte_of(2, 0), byte_of(2, 1), byte_of(2, 2));
  let shadow = (moved * byte_of(2, 3) + 127u) / 255u;
  // The picture over its shadow. Pixels are straight, so each color is
  // weighed by how much of it shows, out of 255 × 255.
  let behind = shadow * (255u - picture.w);
  let weight = picture.w * 255u + behind;
  if (weight == 0u) {
    anicel_out(0u);
    return;
  }
  let color = (picture.xyz * picture.w * 255u + shade * behind + vec3<u32>(weight / 2u)) / weight;
  anicel_out(pack4xU8(vec4<u32>(color, (weight + 127u) / 255u)));
}

// The shadow lands as far outside the picture as it is moved.
fn anicel_reach() -> u32 {
  return u32(max(abs(offset(0)), abs(offset(1))));
}
