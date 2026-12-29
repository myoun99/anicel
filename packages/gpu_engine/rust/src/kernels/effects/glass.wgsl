// A colour seen through a coloured glass, over one straight pixel: fx Photo
// Filter. Needs linear.wgsl and blend.wgsl.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (card eleven-colour-effects-
// join-the-fx-list)」 (card effects-made-our-own-way).
//
// ⛔NO GLASS IS DEFINED HERE — the app makes its words from the effect
// (`core/photo_filter.dart`, which runs the same steps over the one pixel
// the eyedropper reads, and has where a glass comes of); this runs them. It
// is four words its host reads through
//   fn law_word(at: u32) -> u32
// beside its light (linear.wgsl):
//   0–2  how much of the red, green and blue light goes through, 2^16 at one
//   3    1 where the colour stays as bright as it was

// The channel of `value` through it, whose word is at `at`.
fn glass_channel(value: u32, at: u32) -> u32 {
  return light_value(light_part(light_of(value), law_word(at)));
}

// A straight pixel on the 16-bit scale through it, its alpha as it was.
fn glass_16(pixel: vec4<u32>) -> vec4<u32> {
  let c = pixel.xyz;
  let made = vec3<u32>(glass_channel(c.x, 0u), glass_channel(c.y, 1u), glass_channel(c.z, 2u));
  if (law_word(3u) == 1u) {
    return vec4<u32>(blend_set_lum(made, blend_lum(c)), pixel.w);
  }
  return vec4<u32>(made, pixel.w);
}
