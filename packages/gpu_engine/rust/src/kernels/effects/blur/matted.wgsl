// A picture as opaque as a number of the row's pixel there lies between two
// levels: fx Set Matte, whose levels are none and all there is — Porter and
// Duff's "in" (1984), by any number of the row's for its alpha —, and fx
// Gradient Wipe, whose move up as it goes, as far apart as it is soft.
//
// ↩️A draft of the two, never landed, said 「After Effects' own (🔬AE 2027,
// twenty-one of them, 2026-12-25, card what-another-row-tells-joins-the-fx-
// list)」. How bright a colour is and the thinnest edge are the app's own since
// 2026-12-26 (유저: our own, on published formulas — card effects-made-our-
// own-way); the rest came to the same. ⚠️Of how a wipe's levels move no source
// is told: all shows at none of the way and nothing at all of it.
//
// Its words:
//   0…3  the paper's left, top, right and bottom, i32s
//   4    which number (channel.wgsl)
//   5    whether the row's colours are read premultiplied (1): a half-clear
//        white as a grey
//   6    whether the number is taken from all there is (1)
//   7    the lower level, an i32 on the 16-bit scale
//   8    how far over it the higher lies
//   9    whether that much of the picture's own alpha is left (1), or it
//        stands for it (0): what is clear on the paper is black there
//
// Needs told.wgsl.

fn matted_at(at: vec2<i32>) -> vec4<u32> {
  let own = held_straight(at.x, at.y);
  let row = told_pixel(at);
  let told = told_of(law_word(4u), select(row, blend_premultiplied(row), law_word(5u) == 1u));
  let value = select(told, 65535u - told, law_word(6u) == 1u);
  let way = law_word(8u);
  let past = u32(clamp(i32(value) - bitcast<i32>(law_word(7u)), 0, i32(way)));
  // At most 65535 · 65535 + 32767: a u32.
  let shown = (past * 65535u + way / 2u) / way;
  let stands = (law_word(9u) == 0u) & ((own.w > 0u) | on_the_paper(0u, at));
  let alpha = select(blend_mul(own.w, shown), shown, stands);
  return blend_premultiplied(vec4<u32>(select(vec3<u32>(0u), own.xyz, own.w > 0u), alpha));
}
