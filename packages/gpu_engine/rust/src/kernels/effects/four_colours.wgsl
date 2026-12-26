// Four colours of four places, over one straight pixel by where it lies: fx
// 4-Color Gradient, After Effects' own (🔬AE 2027, 2026-12-23, card
// what-moves-the-pixels-joins-the-fx-list — to a value a byte cannot tell).
// Each colour goes in by one over how far off its place lies, squared, and
// the blend's square more.
//
// ⛔NO GRADIENT IS DEFINED HERE — the app makes the words from the effect
// (`core/four_colors.dart`, which runs the same steps over the one pixel the
// eyedropper reads), and `effects::four_words` holds them to what the sums
// here do. They are sixteen, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0…7    the four places, each across and down, 16 to the pixel, as i32s
//   8…11   their colours, R|G<<8|B<<16
//   12     the blend, 16 to the pixel
//   13     how far the highest throw of a channel lies from the lowest, of
//          65535: half of it up, half down
//   14     how much of them is laid, of 65535
//   15     the blend they are laid by (blend.wgsl's), or by themselves, the
//          picture's colour gone (FOUR_ALONE)
//
// A pixel lies at its top left corner. They are as clear as it is, and as
// much more as less of them is laid: what is clear stays clear, and a
// half-clear pixel they are laid over is less so after (🔬2026-12-26, card
// a-pattern-laid-by-a-blend-stays-within-the-drawing).
//
// Needs shared/wide.wgsl, effects/drawn.wgsl and blend/blend.wgsl.

const FOUR_PARTS: i32 = 16;
const FOUR_ALONE: u32 = 32u;
// What the throws are drawn for beside a pixel's place, where a grain's are
// for its frame: no frame's grain goes with them.
const FOUR_DRAW: u32 = 0x34434f4cu;

// How far the pixel at `at` lies from the `one`th place, squared, and the
// blend's square: 2^45 at the most, and never none.
fn four_far(at: vec2<i32>, one: u32) -> Wide {
  let way = at * FOUR_PARTS - vec2<i32>(i32(law_word(2u * one)), i32(law_word(2u * one + 1u)));
  let blend = law_word(12u);
  let off = wide_add(wide_mul_i32(way.x, way.x), wide_mul_i32(way.y, way.y));
  return wide_add(off, wide_mul_u32(blend, blend));
}

// The colour of the pixel at `at`, on the 16-bit scale.
fn four_shown(at: vec2<i32>) -> vec3<u32> {
  let far = array<Wide, 4>(four_far(at, 0u), four_far(at, 1u), four_far(at, 2u), four_far(at, 3u));
  let first = select(far[1], far[0], wide_below(far[0], far[1]));
  let other = select(far[3], far[2], wide_below(far[2], far[3]));
  // The nearest goes in 2^15 times, and each other as much less as it is
  // farther.
  let whole = Wide128(wide_shl(select(other, first, wide_below(first, other)), 15u), 0u, 0u);
  let goes = vec4<u32>(
    wide128_div(whole, far[0], 16u).x,
    wide128_div(whole, far[1], 16u).x,
    wide128_div(whole, far[2], 16u).x,
    wide128_div(whole, far[3], 16u).x,
  );
  let all = goes.x + goes.y + goes.z + goes.w;
  let colours = vec4<u32>(law_word(8u), law_word(9u), law_word(10u), law_word(11u));
  var shown: vec3<u32>;
  for (var channel = 0u; channel < 3u; channel = channel + 1u) {
    let sum = dot(goes, (colours >> vec4<u32>(8u * channel)) & vec4<u32>(255u));
    shown[channel] = sum / all * 257u + (sum % all * 257u + all / 2u) / all;
  }
  let wide = law_word(13u);
  if (wide == 0u) {
    return shown;
  }
  let drawn = drawn_numbers(vec3<u32>(vec2<u32>(at), FOUR_DRAW));
  return vec3<u32>(
    drawn_thrown(shown.x, drawn.x, wide),
    drawn_thrown(shown.y, drawn.y, wide),
    drawn_thrown(shown.z, drawn.z, wide),
  );
}

fn four_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let shown = vec4<u32>(four_shown(at), blend_mul(pixel.w, law_word(14u)));
  let blend = law_word(15u);
  if (blend == FOUR_ALONE) {
    return shown;
  }
  return blend_by_an_effect(blend, shown, pixel);
}
