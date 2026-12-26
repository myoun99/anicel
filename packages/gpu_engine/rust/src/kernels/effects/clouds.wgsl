// Clouds over one straight pixel by where it lies: fx Fractal Noise. One
// noise after another (perlin.wgsl), each finer than the one before and
// fainter, put together the way their kind does.
//
// ⛔NO CLOUD IS DEFINED HERE — the app makes the words from the effect
// (`core/cloud_noise.dart`, which has where each kind is from and runs the
// same steps over the one pixel the eyedropper reads), and
// `effects::clouds_words` holds them to what the sums here do. They are nine,
// its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0…1  the noise's (perlin.wgsl)
//   2    their kind: their sum about the middle (0); that of how far each is
//        from its middle (1); or how near each is to it, squared, as much of
//        it as the one before was bright (2)
//   3    how many there are, one to twenty
//   4    how far they go from the middle, 65536 as they come, as an i32
//   5    how much brighter, 65535 to white, as an i32
//   6    past black and white: cut off there (0), pressed into them (1) or
//        turned back (2) — and white for black, black for white (4)
//   7    the blend they are laid by (blend.wgsl's), or by themselves, the
//        picture's colour gone (CLOUDS_ALONE)
//   8    how much of them is laid, of 65535
// and its table through
//   fn table_word(at: u32) -> u32
// , fourteen words for each noise, the largest first: its lattice's thirteen,
// and how much of it goes in, 65536 to all of it.
//
// They are as clear as the picture is, by a blend (blend_within) as by
// themselves: what is clear stays clear.
//
// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE APP'S.
//
// Needs shared/wide.wgsl, effects/drawn.wgsl, effects/perlin.wgsl and
// blend/blend.wgsl.

const CLOUDS_SUMMED: u32 = 0u;
const CLOUDS_RIDGED: u32 = 2u;
const CLOUDS_PRESSED: u32 = 1u;
const CLOUDS_TURNED_BACK: u32 = 2u;
const CLOUDS_TURNED: u32 = 4u;
const CLOUDS_ALONE: u32 = 32u;
const CLOUDS_NOISE: u32 = 14u;

fn perlin_word(at: u32) -> u32 {
  return law_word(at);
}

// How far the clouds at `at` lie from the middle, 65536 to all there is.
fn clouds_far(at: vec2<i32>) -> i32 {
  let kind = law_word(2u);
  var sum = 0;
  var bright = 65536u;
  for (var noise = 0u; noise < law_word(3u); noise = noise + 1u) {
    let first = noise * CLOUDS_NOISE;
    let far = perlin_at(first, at).x;
    let off = min(2u * bitcast<u32>(abs(far)), W_ONE);
    let near = W_ONE - off;
    let ridge = (blend_mul(near, near) * (bright >> 1u)) >> 15u;
    bright = min(2u * ridge, 65536u);
    let folded = bitcast<i32>(select(off, ridge, kind == CLOUDS_RIDGED));
    let part = select(folded, far, kind == CLOUDS_SUMMED);
    sum = sum + perlin_shared(vec2<i32>(part), table_word(first + 13u)).x;
  }
  return select(sum - 32768, sum, kind == CLOUDS_SUMMED);
}

// The grey of the clouds at `at`, of 65535.
fn clouds_grey(at: vec2<i32>) -> u32 {
  let strong = wide_mul_i32(clouds_far(at), bitcast<i32>(law_word(4u)));
  let far = bitcast<i32>(wide_round(strong, 16u).x) + bitcast<i32>(law_word(5u));
  let how = law_word(6u);
  let past = how & 3u;
  // What is left of a half by how far it is pressed: 1 / (1 + it).
  let pressed = 32768 - bitcast<i32>(word_divr(1u << 30u, 32768u + bitcast<u32>(abs(far))));
  let way = select(far, select(pressed, -pressed, far < 0), past == CLOUDS_PRESSED);
  let there_and_back = bitcast<u32>(abs(32768 + far)) % (2u * W_ONE);
  let back = select(there_and_back, 2u * W_ONE - there_and_back, there_and_back > W_ONE);
  let grey = select(bitcast<u32>(clamp(32768 + way, 0, i32(W_ONE))), back, past == CLOUDS_TURNED_BACK);
  return select(grey, W_ONE - grey, (how & CLOUDS_TURNED) != 0u);
}

// One straight pixel at `at` with the clouds over it.
fn clouds_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let grey = vec3<u32>(clouds_grey(at));
  let blend = law_word(7u);
  let share = law_word(8u);
  if (blend == CLOUDS_ALONE) {
    return vec4<u32>(grey, blend_mul(pixel.w, share));
  }
  return blend_within(blend, vec4<u32>(grey, share), pixel);
}
