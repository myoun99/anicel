// Ripple — rings that run out from a point and bend the picture, fading
// toward its edge. It shows drawing with floats: values as they are, a
// sine, reading between pixels, and the picture's size — and what is left
// in integers, the reach.
//
// `anicel-fx check` names the lines that hold floats: a device rounds them
// in a last place of its own, so two may draw a pixel here one step apart.
// Iris turns by an angle in integers, for a plugin that may not.
//
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 PARK GUNWOO — the Anicel fx plugin SDK's LICENSE.

@compute @workgroup_size(16, 16)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = vec2<f32>(anicel_here());
  // A point and a length are canvas pixels; the picture's are the output's.
  let scale = f32(anicel_scale()) / 65536.0;
  let center = vec2<f32>(anicel_float(0, 0), anicel_float(0, 1)) * scale;
  let height = anicel_float(1, 0) * scale;
  let wave = max(anicel_float(2, 0) * scale, 1.0);
  let turn = radians(anicel_float(3, 0));

  let out = here - center;
  let far = length(out);
  let size = vec2<f32>(anicel_size());
  let fade = max(1.0 - 2.0 * far / max(min(size.x, size.y), 1.0), 0.0);
  let moved = height * fade * sin(radians(360.0) * far / wave - turn);
  let source = here + moved * out / max(far, 1.0);
  let color = anicel_in_between(source.x, source.y);
  anicel_out(pack4xU8(vec4<u32>(color * 255.0 + 0.5)));
}

// As far as a ring is high, rounded up, and the pixel past that place which
// a read between pixels takes. In integers: the host asks it before it
// draws, and every device is to answer alike.
fn anicel_reach() -> u32 {
  let height = (abs(anicel_value(1, 0)) >> 8u) * (anicel_scale() >> 8u);
  return u32((height + 65535) >> 16u) + 1u;
}
