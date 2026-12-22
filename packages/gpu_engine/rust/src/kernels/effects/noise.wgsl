// Grain over one straight pixel by where it lies: each colour thrown up or
// down by a number of its own, any as likely as another — fx Noise, After
// Effects' own (🔬AE 2027, 20 of it over greys and 32,768 colours,
// 2026-12-23, card levels-shadow-and-choker-join-the-fx-list).
//
// ⛔NO GRAIN IS DEFINED HERE — the app makes its words from the effect
// (`ColorNoise`); this runs them. They are three, which its host reads
// through
//   fn noise_word(at: u32) -> u32
// :
//   0  the frame it is thrown for: another frame, other numbers
//   1  how far the highest throw lies from the lowest, of 65535: half of it
//      up, half down
//   2  each channel by a number of its own (1), or all three by red's; and
//      past black or white round to the other (2), or no farther
//
// A pixel keeps its alpha: what is clear stays clear.
//
// 🚨INTEGERS ALONE, AND STEP FOR STEP WITH THE APP'S `ColorNoise.through`,
// which reads the eyedropper's one pixel by the same words — so a pixel is
// thrown alike whoever draws it, whenever, on any device: what is redrawn
// under a stroke is what lay there, and a frame made ahead is the one the
// pen stands on.
//
// Needs blend/blend.wgsl.

const NOISE_EACH_ITS_OWN: u32 = 1u;
const NOISE_COMES_ROUND: u32 = 2u;

// Three numbers of 32 bits for three (pcg3d — Jarzynski and Olano, Hash
// Functions for GPU Rendering, 2020).
fn noise_drawn(from_place: vec3<u32>) -> vec3<u32> {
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

fn noise_thrown(value: u32, drawn: u32) -> u32 {
  let wide = noise_word(1u);
  let to = i32(value + blend_mul(drawn >> 16u, wide)) - i32(wide / 2u);
  if ((noise_word(2u) & NOISE_COMES_ROUND) != 0u) {
    return u32(to) & W_ONE;
  }
  return u32(clamp(to, 0, i32(W_ONE)));
}

fn noise_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let drawn = noise_drawn(vec3<u32>(vec2<u32>(at), noise_word(0u)));
  let each = (noise_word(2u) & NOISE_EACH_ITS_OWN) != 0u;
  return vec4<u32>(
    noise_thrown(pixel.x, drawn.x),
    noise_thrown(pixel.y, select(drawn.x, drawn.y, each)),
    noise_thrown(pixel.z, select(drawn.x, drawn.z, each)),
    pixel.w,
  );
}
