// The grey of what is made of no picture — clouds (clouds.wgsl), cells
// (cells.wgsl) —, by how far from the middle it lies: 65536 to all there is,
// so many times as strong and so much brighter, and past black and white cut
// off there, pressed into them or turned back. And that grey over a pixel.
//
// 🚨STEP FOR STEP WITH THE APP'S `core/grey_tone.dart`, which has where each
// is from; `effects::tone_holds` holds its words to what the sums here do.
//
// Needs shared/wide.wgsl and blend/blend.wgsl.

const TONE_PRESSED: u32 = 1u;
const TONE_TURNED_BACK: u32 = 2u;
const TONE_TURNED: u32 = 4u;
const TONE_ALONE: u32 = 32u;

struct Tone {
  // 65536 as it comes, as an i32.
  strong: u32,
  // How much brighter, 65535 to white, as an i32.
  bright: u32,
  // Past black and white: cut off there (0), pressed into them (1) or turned
  // back (2) — and white for black, black for white (4).
  past: u32,
}

// The grey of what lies `far` from the middle, of 65535.
fn toned_grey(far: i32, tone: Tone) -> u32 {
  let strong = wide_mul_i32(far, bitcast<i32>(tone.strong));
  let off = bitcast<i32>(wide_round(strong, 16u).x) + bitcast<i32>(tone.bright);
  let past = tone.past & 3u;
  // What is left of a half by how far it is pressed: 1 / (1 + it).
  let pressed = 32768 - bitcast<i32>(word_divr(1u << 30u, 32768u + bitcast<u32>(abs(off))));
  let way = select(off, select(pressed, -pressed, off < 0), past == TONE_PRESSED);
  let there_and_back = bitcast<u32>(abs(32768 + off)) % (2u * W_ONE);
  let back = select(there_and_back, 2u * W_ONE - there_and_back, there_and_back > W_ONE);
  let grey = select(bitcast<u32>(clamp(32768 + way, 0, i32(W_ONE))), back, past == TONE_TURNED_BACK);
  return select(grey, W_ONE - grey, (tone.past & TONE_TURNED) != 0u);
}

// One straight pixel with `grey` over it, `share` of 65535 of it, by a blend
// (blend.wgsl's) or by itself, the picture's colour gone (TONE_ALONE): as
// clear as the picture is, by a blend (blend_within) as by itself — what is
// clear stays clear.
fn toned_over(pixel: vec4<u32>, grey: u32, blend: u32, share: u32) -> vec4<u32> {
  if (blend == TONE_ALONE) {
    return vec4<u32>(vec3<u32>(grey), blend_mul(pixel.w, share));
  }
  return blend_within(blend, vec4<u32>(vec3<u32>(grey), share), pixel);
}
