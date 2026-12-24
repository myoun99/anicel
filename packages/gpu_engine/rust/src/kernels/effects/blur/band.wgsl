// What of a picture stays by how bright it is (colour.rs): fx Luma Key's,
// After Effects' own (🔬AE 2027, 2026-12-24, card
// what-moves-the-pixels-joins-the-fx-list) — a pixel all there or gone, by
// whether its light lies from one level up to another.
//
// ⛔NO LEVEL IS DEFINED HERE — the app makes the words from the effect
// (`core/light_band.dart`, which asks the same of the one pixel the
// eyedropper reads), and `effects::band_words` holds them to a flag's two:
//   0…3  the paper's left, top, right and bottom
//   4    whether it puts what stays alone, black — for its edge to be
//        thinned and softened, and `matte.wgsl` to lay the picture under —
//        or the picture there
//   5, 6 the least light that lies in the band and the least past it, a
//        hundredth of the 16-bit scale's one
//   7    whether what lies out of the band stays (1), or in it (0)
//
// 🔬The light is 0.3, 0.59 and 0.11 of a colour's red, green and blue —
// Rec. 601's, a figure shorter than a track matte's (`luma_601`): of 32,768
// colours the darkest kept lay at 100.01 of 255 and the brightest gone at
// 100.00, the level at 100. What is clear is black.
//
// 🚨PAST THE PAPER WHAT IS CLEAR GOES AS THE PAPER'S NEAREST DOES, alone:
// After Effects' layer ends there, and what thins and softens the edge
// takes nothing from past it; here it reads on, and a picture that ends
// with its paper would fade along it.
//
// Needs round.wgsl before it.

// The light of the pixel at `at`, at most 100 · 65535.
fn band_light(at: vec2<i32>) -> u32 {
  if (round_read(at).w == 0u) {
    return 0u;
  }
  let colour = held_straight(at.x, at.y);
  return 30u * colour.x + 59u * colour.y + 11u * colour.z;
}

fn band_stays(at: vec2<i32>) -> bool {
  let light = band_light(at);
  return (light >= law_word(5u) && light < law_word(6u)) != (law_word(7u) == 1u);
}

// What it puts at `at`, premultiplied.
fn band_at(at: vec2<i32>) -> vec4<u32> {
  let own = round_read(at);
  if (law_word(4u) == 0u) {
    return select(vec4<u32>(0u), own, band_stays(at));
  }
  let paper = vec4<i32>(colour_words[0]);
  let place = select(at, clamp(at, paper.xy, paper.zw - 1), own.w == 0u);
  return vec4<u32>(0u, 0u, 0u, select(0u, 65535u, band_stays(place)));
}
