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
//   4…6  the tone's (toned.wgsl)
//   7    the blend they are laid by, or by themselves (toned_over)
//   8    how much of them is laid, of 65535
// and its table through
//   fn table_word(at: u32) -> u32
// , fourteen words for each noise, the largest first: its lattice's thirteen,
// and how much of it goes in, 65536 to all of it.
//
// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE APP'S.
//
// Needs shared/wide.wgsl, effects/drawn.wgsl, effects/perlin.wgsl and
// effects/toned.wgsl.

const CLOUDS_SUMMED: u32 = 0u;
const CLOUDS_RIDGED: u32 = 2u;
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
    sum = sum + perlin_shared(part, table_word(first + 13u));
  }
  return select(sum - 32768, sum, kind == CLOUDS_SUMMED);
}

// The grey of the clouds at `at`, of 65535.
fn clouds_grey(at: vec2<i32>) -> u32 {
  return toned_grey(clouds_far(at), Tone(law_word(4u), law_word(5u), law_word(6u)));
}

// One straight pixel at `at` with the clouds over it.
fn clouds_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  return toned_over(pixel, clouds_grey(at), law_word(7u), law_word(8u));
}
