// A colour made a grey by what colour it is, over one straight pixel: fx
// Black & White, After Effects' own (card
// eleven-colour-effects-join-the-fx-list). Needs hexcone.wgsl and
// blend.wgsl.
//
// ⛔NO GREY IS DEFINED HERE — the app makes its words from the effect
// (`core/black_and_white.dart`, which runs the same steps over the one pixel
// the eyedropper reads); this runs them. It is seven words its host reads
// through
//   fn law_word(at: u32) -> u32
// :
//   0–5  how much of itself a red, a yellow, a green, a cyan, a blue and a
//        magenta adds, 2^16 at one, an i32's bits
//   6    0, or 2^24 and the colour whose hue the grey is laid in,
//        R|G<<8|B<<16

// As much of `part` as the six's `at`th word says.
fn greys_of(part: u32, at: u32) -> i32 {
  let share = bitcast<i32>(law_word(at));
  let laid = i32(hls_part(part, u32(abs(share))));
  return select(laid, -laid, share < 0);
}

// The grey of a straight pixel on the 16-bit scale, its alpha as it was:
// its lowest channel, and of what lies over that the part two channels share
// by the colour the two make, and what the highest has alone by its own.
fn greys_16(pixel: vec4<u32>) -> vec4<u32> {
  let c = pixel.xyz;
  let most = max(c.x, max(c.y, c.z));
  let least = min(c.x, min(c.y, c.z));
  let middle = c.x + c.y + c.z - most - least;
  let highest = select(select(4u, 2u, c.y == most), 0u, c.x == most);
  let opposite = select(select(1u, 5u, c.y == least), 3u, c.x == least);
  let over = greys_of(middle - least, opposite) + greys_of(most - middle, highest);
  let grey = u32(clamp(i32(least) + over, 0, 65535));
  let tint = law_word(6u);
  if (tint == 0u) {
    return vec4<u32>(vec3<u32>(grey), pixel.w);
  }
  let hue = vec3<u32>(tint & 0xffu, (tint >> 8u) & 0xffu, (tint >> 16u) & 0xffu) * 257u;
  return vec4<u32>(blend_set_lum(hue, grey), pixel.w);
}
