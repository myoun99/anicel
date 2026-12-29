// A pixel lifted off the black or the white it is laid on, fx Unmult: as
// opaque as it must be to have come of that background, its colour what lay
// over it — the least there could be of it, for laid back over the background
// (Porter and Duff's "over") it is the pixel again (Smith and Blinn, "Blue
// screen matting", 1996, solved for a background of one grey).
//
// How gently it comes in off the background is Schlick's bias ("Fast
// alternatives to Perlin's bias and gain functions", Graphics Gems IV,
// 1994) of how opaque that is: a pixel off by p of the r there are to go is
// there by
//   p / (p + softness · (r - p))
// — all of it that must be, at a softness of one; more, the nearer that is to
// none, where whatever is off the background is all there; less past it. What
// is as far off as it can be is all there at any.
//
// ↩️Till 2026-12-28 it was there by its share of the softness, all there past
// that, whatever the level left it to go: a level raised thinned all of the
// picture. It was what After Effects 2027's had been seen to do, and no
// source said it (🗣️유저 12-28: every such effect set up anew — card
// effects-made-our-own-way-Q1).
//
// Needs blend.wgsl.
//
// ⛔NO BACKGROUND IS DEFINED HERE — the app makes the words from the effect
// (`core/unmult.dart`, which runs the same steps over the one pixel the
// eyedropper reads). They are four, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0  off white (1), not black (0)
//   1  how bright the background is: nothing darker lies over a black one,
//      nor anything brighter over a white one
//   2  the softness, 4096 at one: four of them at the most
//   3  whether what lay over it is put (1), or the colour it shows in (0)

// The pixel, straight on the 16-bit scale, as it is put: premultiplied.
fn unmult_16(pixel: vec4<u32>) -> vec4<u32> {
  let ground = law_word(1u);
  let off_white = law_word(0u) == 1u;
  let lightest = max(pixel.x, max(pixel.y, pixel.z));
  let darkest = min(pixel.x, min(pixel.y, pixel.z));
  let to_go = select(65535u - ground, ground, off_white);
  let off = select(max(lightest, ground) - ground, ground - min(darkest, ground), off_white);
  // At most 65535 and four of them; one at the least, which off by nothing
  // — alone where there is nothing to go — is none of it.
  let whole = max(off + (((to_go - off) * law_word(2u) + 2048u) >> 12u), 1u);
  // At most 65535 · 65535 + 32767: a u32.
  let kept = (off * 65535u + whole / 2u) / whole;
  let alpha = blend_mul(kept, pixel.w);
  if (law_word(3u) == 0u) {
    return blend_premultiplied(vec4<u32>(pixel.xyz, alpha));
  }
  let laid = vec3<u32>(blend_mul(ground, 65535u - kept));
  let over = min(max(pixel.xyz, laid) - laid, vec3<u32>(kept));
  return vec4<u32>(blend_premultiplied(vec4<u32>(over, pixel.w)).xyz, alpha);
}
