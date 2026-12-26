// How brightly a pixel shines past a threshold, over one straight pixel:
// what fx Glow blurs. The bright part of a picture, blurred and added to it,
// is a glow (James and O'Rorke, "Real-time glow", GPU Gems 21, 2004).
//
// ⛔NO THRESHOLD IS DEFINED HERE — the app makes its words from the effect
// (`services/glow.dart`); this runs them. They are three, which its host
// reads through
//   fn law_word(at: u32) -> u32
// beside its light (linear.wgsl):
//   0  whether it is asked how opaque a pixel is (1) or how bright (0): its
//      strongest channel, HSV's value (Smith 1978), so that a glow is as
//      much of a blue as of a white
//   1  what does not shine at all, on the 16-bit scale, and 2 how far past
//      it the scale ends, where all of it does: eased between them, that
//      nothing begins with an edge (Hermite's 3x² − 2x³)
//
// What comes out is light, not the colour that shows it — a blur sums what
// it is handed, and light is what adds —, as opaque as the pixel shines.
// ↩️It was after a hundred and ten glows of After Effects' till 2026-12-26:
// each channel past the threshold for itself, as opaque as the pixel, which
// left a dark rim round what shone (card effects-made-our-own-way).
//
// Needs linear.wgsl and blend/blend.wgsl.

fn bright_16(pixel: vec4<u32>) -> vec4<u32> {
  let c = pixel.xyz;
  let by_alpha = law_word(0u) == 1u;
  let none = law_word(1u);
  let way = law_word(2u);
  let told = max(select(max(c.x, max(c.y, c.z)), pixel.w, by_alpha), none);
  let on = blend_div(min(told - none, way), way);
  let square = blend_mul(on, on);
  let shines = square + 2u * blend_mul(square, W_ONE - on);
  let light = vec3<u32>(light_of(c.x), light_of(c.y), light_of(c.z));
  return vec4<u32>(
    min((light + 128u) >> vec3<u32>(8u), vec3<u32>(W_ONE)),
    select(blend_mul(shines, pixel.w), shines, by_alpha),
  );
}
