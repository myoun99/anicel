// fx Displacement Map: each pixel read from another place, as far across and
// down as a number of the row's pixel there is over or under the middle, and
// what lies between the four pixels that place falls between, premultiplied.
// It is SVG's feDisplacementMap (W3C, Filter Effects Module Level 1): a
// number of 0…1 less a half, times a scale that is here twice the most a
// pixel moves — of the row laid over the half that moves nothing (Porter and
// Duff's over, 1984). SVG's own map is a whole picture, made to be one; a row
// is drawn on a clear cel, and one laid over nothing would be black where it
// is clear, and push all that nobody drew under. Over the half a colour
// moves a pixel by as much as it is opaque: c·a + ½·(1 − a), less a half.
//
// ↩️A draft of it, never landed, said 「The row is read as it lies over the
// middle grey. After Effects' own (🔬AE 2027, eighteen of them, 2026-12-25,
// card what-another-row-tells-joins-the-fx-list), to 0.01 of a pixel」. The
// numbers are SVG's since 2026-12-26 (유저: our own, on published formulas —
// card effects-made-our-own-way), and what the row lies over is told anew
// since the 28th, for the reason above: it came to the same, and no picture
// changed with it (🗣️유저 12-28, -Q1 of that card).
//
// Its words, i32s all:
//   0…3  the paper's left, top, right and bottom
//   4, 5 which number says how far across (channel.wgsl), and how far one
//        step of it goes: 2^32 of a 65535th of the most it moves a pixel,
//        that many steps up from the middle and as many down
//   6, 7 and down
//   8    what lies past the paper (round.wgsl's ROUND_ALL, or ROUND_WRAPS,
//        which lays nothing off it)
//   9, 10 how far from itself a pixel is read, across and down, at the most
//        (`Told::reads`)
//
// Needs shared/wide.wgsl, round.wgsl and told.wgsl.

// How far the words from the `first`th on say, 1024 to the pixel, by the
// row's pixel `told`.
fn displaced_by(first: u32, told: vec4<u32>) -> i32 {
  let source = law_word(first);
  let past = 2 * i32(told_of(source, told)) - 65535;
  // Its alpha, all there is and nothing are what they are where it is clear.
  let share = select(told.w, 65535u, (source == 0u) | (source >= 8u));
  let steps = sign(past) * i32(blend_mul(u32(abs(past)), share));
  return bitcast<i32>(wide_round(wide_mul_i32(bitcast<i32>(law_word(first + 1u)), steps), 22u).x);
}

fn displaced_at(at: vec2<i32>) -> vec4<u32> {
  let told = told_pixel(at);
  let by = vec2<i32>(displaced_by(4u, told), displaced_by(6u, told));
  let past = law_word(8u);
  let made = round_between(at * ROUND_PARTS + by, past);
  return select(made, vec4<u32>(0u), (past == ROUND_WRAPS) & !on_the_paper(0u, at));
}
