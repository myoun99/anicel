// A colour seen through a coloured glass, over one straight pixel: fx Photo
// Filter, After Effects' own (card eleven-colour-effects-join-the-fx-list).
// Needs linear.wgsl and blend.wgsl.
//
// ⛔NO GLASS IS DEFINED HERE — the app makes its words from the effect
// (`core/photo_filter.dart`, which runs the same steps over the one pixel
// the eyedropper reads); this runs them. It is ten words its host reads
// through
//   fn law_word(at: u32) -> u32
// beside its light (linear.wgsl):
//   0–8  how much of the red, green and blue light goes into the red's, then
//        into the green's and the blue's, 2^16 at one, an i32's bits
//   9    1 where the colour stays as bright as it was

fn glass_part(light: u32, at: u32) -> i32 {
  let share = bitcast<i32>(law_word(at));
  let part = i32(light_part(light, u32(abs(share))));
  return select(part, -part, share < 0);
}

// The channel the three words from `at` on make of `light`.
fn glass_channel(light: vec3<u32>, at: u32) -> u32 {
  let made = glass_part(light.x, at) + glass_part(light.y, at + 1u) + glass_part(light.z, at + 2u);
  return light_value(u32(max(made, 0)));
}

// A straight pixel on the 16-bit scale through it, its alpha as it was.
fn glass_16(pixel: vec4<u32>) -> vec4<u32> {
  let c = pixel.xyz;
  let light = vec3<u32>(light_of(c.x), light_of(c.y), light_of(c.z));
  let made = vec3<u32>(glass_channel(light, 0u), glass_channel(light, 3u), glass_channel(light, 6u));
  if (law_word(9u) == 1u) {
    return vec4<u32>(blend_set_lum(made, blend_lum(c)), pixel.w);
  }
  return vec4<u32>(made, pixel.w);
}
