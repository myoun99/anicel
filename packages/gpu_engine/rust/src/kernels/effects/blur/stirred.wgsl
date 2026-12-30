// The law that reads each pixel from where a noise pushes it (colour.rs): fx
// Turbulent Displace. It is what lies between the four pixels it falls
// between, premultiplied, and nothing where nothing lies.
//
// ⛔NO MOVE IS DEFINED HERE — the app makes the words from the effect
// (`core/stirred_about.dart`, which has where each kind is from), and
// `stirred::stirred_words` holds them to what the sums here do. They are
// fifteen, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0, 1   the noise's (perlin.wgsl)
//   2      what one says at a pixel: how far across and down, each a noise of
//          its own (0); how steep one is across and down (1); or that a
//          quarter turned clockwise (2)
//   3      how many there are, one to ten
//   4, 5   how far one of them moves a pixel, across and down, 1024 to it, as
//          i32s
//   6…12   what of the paper holds the picture still, and where that lies
//          (kept.wgsl)
//   13, 14 how far from itself a pixel is read, across and down, at the most
//          (`stirred::Stirred::round`)
// and its table through
//   fn table_word(at: u32) -> u32
// , fourteen words for each noise, as clouds.wgsl's.
//
// Needs shared/wide.wgsl, effects/drawn.wgsl, effects/perlin.wgsl, round.wgsl
// and kept.wgsl before it.

const STIRRED_NOISE: u32 = 14u;
const STIRRED_EACH: u32 = 0u;
const STIRRED_TURNED: u32 = 2u;

fn perlin_word(at: u32) -> u32 {
  return law_word(at);
}

fn stirred_shared(told: vec2<i32>, share: u32) -> vec2<i32> {
  return vec2<i32>(perlin_shared(told.x, share), perlin_shared(told.y, share));
}

// What all the noises say at the pixel `at`, 65536 to one.
fn stirred_told(at: vec2<i32>) -> vec2<i32> {
  let what = law_word(2u);
  let count = law_word(3u);
  var told = vec2<i32>(0);
  if (what == STIRRED_EACH) {
    for (var noise = 0u; noise < count; noise = noise + 1u) {
      let first = noise * STIRRED_NOISE;
      told = told + stirred_shared(perlin_at(first, at), table_word(first + 13u));
    }
    return told;
  }
  for (var noise = 0u; noise < count; noise = noise + 1u) {
    let first = noise * STIRRED_NOISE;
    told = told + stirred_shared(perlin_slopes_at(first, at), table_word(first + 13u));
  }
  return select(told, vec2<i32>(-told.y, told.x), what == STIRRED_TURNED);
}

// The pixel at `at`, premultiplied on the 16-bit scale.
fn stirred_at(at: vec2<i32>) -> vec4<u32> {
  let told = stirred_told(at);
  let by = vec2<i32>(
    bitcast<i32>(wide_round(wide_mul_i32(told.x, kept_word(4u)), 16u).x),
    bitcast<i32>(wide_round(wide_mul_i32(told.y, kept_word(5u)), 16u).x),
  );
  return round_between(at * ROUND_PARTS + kept_of(by, at, law_word(6u), 7u), ROUND_ALL);
}
