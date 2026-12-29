// A colour made stronger where it is weak, and one made stronger everywhere
// with it, over one straight pixel: fx Vibrance and the Saturation beside
// it. Needs hexcone.wgsl, linear.wgsl and oklab.wgsl.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (card eleven-colour-effects-
// join-the-fx-list)」 (card effects-made-our-own-way).
//
// ⛔NO AMOUNT IS DEFINED HERE — the app makes its words from the effect
// (`core/vibrance.dart`, which runs the same steps over the one pixel the
// eyedropper reads, and has why); this runs them. It is two words its host
// reads through
//   fn law_word(at: u32) -> u32
// beside OKLab's table:
//   0  its vibrance, 1  its saturation, 2^16 at one, an i32's bits each

// How red and how yellow a skin is, for how strong.
const VIBRANCE_SKIN: vec2<i32> = vec2<i32>(37590, 53684);

// How much of its way a colour `strong` that lies at `lab` goes: half, of a
// skin's hue, and the more the farther it is from one, by the fourth power
// of the cosine.
fn vibrance_held(lab: vec3<i32>, strong: u32) -> u32 {
  let along = oklab_part(lab.y, VIBRANCE_SKIN.x) + oklab_part(lab.z, VIBRANCE_SKIN.y);
  let near = hls_share(min(u32(max(along, 0)), strong), max(strong, 1u));
  let square = hls_part(near, near);
  return HLS_ONE - (hls_part(square, square) >> 1u);
}

// The two over a straight pixel on the 16-bit scale, its alpha as it was.
fn vibrance_16(pixel: vec4<u32>) -> vec4<u32> {
  let lab = oklab_of(pixel.xyz);
  let strong = oklab_chroma(lab);
  // 0.4 of 2^18 is 2^16 of eight fifths.
  let weak = HLS_ONE - min((strong * 5u) >> 3u, HLS_ONE);
  let more = bitcast<i32>(law_word(0u));
  let way = i32(hls_part(hls_part(weak, vibrance_held(lab, strong)), u32(abs(more))));
  let own = u32(i32(HLS_ONE) + select(way, -way, more < 0));
  let by = i32(hls_part(own, u32(i32(HLS_ONE) + bitcast<i32>(law_word(1u)))));
  let made = vec3<i32>(lab.x, oklab_part(lab.y, by), oklab_part(lab.z, by));
  return vec4<u32>(oklab_colour(made), pixel.w);
}
