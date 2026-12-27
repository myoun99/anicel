// Four colours of four places, over one straight pixel by where it lies: fx
// 4-Color Gradient. Each colour goes in by one over how far off its place
// lies, squared (Shepard, "A two-dimensional interpolation function for
// irregularly-spaced data", 1968), and the blend's square more; they mix in
// OKLab, as CSS Color 4 §12 has colours mixed: as light between two as those
// are, and no muddier.
//
// ⛔NO GRADIENT IS DEFINED HERE — the app makes the words from the effect
// (`core/four_colors.dart`, which runs the same steps over the one pixel the
// eyedropper reads), and `effects::four_words` holds them to what the sums
// here do. They are twelve, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0…7    the four places, each across and down, 16 to the pixel, as i32s
//   8      the blend, 16 to the pixel
//   9      how far the highest throw of a channel lies from the lowest, of
//          65535: half of it up, half down
//   10     how much of them is laid, of 65535
//   11     the blend they are laid by (blend.wgsl's), or by themselves, the
//          picture's colour gone (FOUR_ALONE)
// The table is OKLab's (oklab.wgsl), then where each of the four colours
// lies there: how light, how red and how yellow, as i32s.
//
// A pixel lies at its middle. They are as clear as it is, by a blend
// (blend_within) as by themselves: what is clear stays clear, and a line's
// soft edge grows no thicker.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (🔬AE 2027, 2026-12-23, card
// what-moves-the-pixels-joins-the-fx-list — to a value a byte cannot tell)」:
// a pixel by its top left corner, and 「a half-clear pixel they are laid over
// is less so after (🔬2026-12-26, card a-pattern-laid-by-a-blend-stays-within-
// the-drawing)」. `core/four_colors.dart` has what is the same still.
//
// Needs shared/wide.wgsl, effects/drawn.wgsl, linear.wgsl, oklab.wgsl and
// blend/blend.wgsl.

const FOUR_PARTS: i32 = 16;
const FOUR_ALONE: u32 = 32u;
// What the throws are drawn for beside a pixel's place, where a grain's are
// for its frame: no frame's grain goes with them.
const FOUR_DRAW: u32 = 0x34434f4cu;
// Where the colours begin in the table.
const FOUR_COLOURS: u32 = 514u;

// How far the pixel at `at` lies from the `one`th place, squared, and the
// blend's square: 2^45 at the most, and never none.
fn four_far(at: vec2<i32>, one: u32) -> Wide {
  let place = vec2<i32>(i32(law_word(2u * one)), i32(law_word(2u * one + 1u)));
  let way = at * FOUR_PARTS + FOUR_PARTS / 2 - place;
  let blend = law_word(8u);
  let off = wide_add(wide_mul_i32(way.x, way.x), wide_mul_i32(way.y, way.y));
  return wide_add(off, wide_mul_u32(blend, blend));
}

// As much of the `one`th colour as `share` of 4096.
fn four_part(one: u32, share: i32) -> vec3<i32> {
  let at = FOUR_COLOURS + 3u * one;
  return share * bitcast<vec3<i32>>(vec3<u32>(table_word(at), table_word(at + 1u), table_word(at + 2u)));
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
  let shares = vec4<i32>((goes * 4096u + all / 2u) / all);
  // All of them together, whatever each was rounded by.
  let mixed = four_part(0u, 4096 - shares.y - shares.z - shares.w) + four_part(1u, shares.y)
    + four_part(2u, shares.z) + four_part(3u, shares.w);
  let shown = oklab_colour((mixed + 2048) >> vec3<u32>(12u));
  let wide = law_word(9u);
  let drawn = drawn_numbers(vec3<u32>(vec2<u32>(at), FOUR_DRAW));
  return vec3<u32>(
    drawn_thrown(shown.x, drawn.x, wide),
    drawn_thrown(shown.y, drawn.y, wide),
    drawn_thrown(shown.z, drawn.z, wide),
  );
}

fn four_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  let share = law_word(10u);
  let blend = law_word(11u);
  if (blend == FOUR_ALONE) {
    return vec4<u32>(four_shown(at), blend_mul(pixel.w, share));
  }
  return blend_within(blend, vec4<u32>(four_shown(at), share), pixel);
}
