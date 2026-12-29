// What of a picture stays by how bright it is (colour.rs): fx Luma Key's —
// a pixel all there or gone, by whether its light lies from one level up to
// another.
//
// ⛔NO LEVEL IS DEFINED HERE — the app makes the words from the effect
// (`core/light_band.dart`, which asks the same of the one pixel the
// eyedropper reads), and `effects::band_words` holds them to a flag's two:
//   0…3  the paper's left, top, right and bottom
//   4    whether it puts what stays alone, black — for its edge to be
//        thinned and softened, and `matte.wgsl` to lay the picture under —
//        or the picture there
//   5, 6 the least light that lies in the band and the least past it, a
//        ten-thousandth of the 16-bit scale's one
//   7    whether what lies out of the band stays (1), or in it (0)
//
// What is clear is black.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (🔬AE 2027, 2026-12-24, card
// what-moves-the-pixels-joins-the-fx-list)」: 「🔬The light is 0.3, 0.59 and
// 0.11 of a colour's red, green and blue — Rec. 601's, a figure shorter than
// a track matte's (`luma_601`)」 (card effects-made-our-own-way).
//
// 🚨PAST THE PAPER WHAT IS CLEAR GOES AS THE PAPER'S NEAREST DOES, alone:
// nothing is there to be told bright or dark, and a picture that ends with
// its paper would fade along it where its edge is thinned and softened.
//
// Needs round.wgsl and shared/luma.wgsl before it.

// The light of the pixel at `at`, at most 10000 · 65535.
fn band_light(at: vec2<i32>) -> u32 {
  if (held_seen(at).w == 0u) {
    return 0u;
  }
  return luma_sum(held_straight(at.x, at.y).xyz);
}

fn band_stays(at: vec2<i32>) -> bool {
  let light = band_light(at);
  return (light >= law_word(5u) && light < law_word(6u)) != (law_word(7u) == 1u);
}

// What it puts at `at`, premultiplied.
fn band_at(at: vec2<i32>) -> vec4<u32> {
  let own = held_seen(at);
  if (law_word(4u) == 0u) {
    return select(vec4<u32>(0u), own, band_stays(at));
  }
  let paper = vec4<i32>(colour_words[0]);
  let place = select(at, clamp(at, paper.xy, paper.zw - 1), own.w == 0u);
  return vec4<u32>(0u, 0u, 0u, select(0u, 65535u, band_stays(place)));
}
