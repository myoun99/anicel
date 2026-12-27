// A pixel lifted off the black or the white it is laid on, fx Unmult: as
// opaque as it is far from that background, its colour what lay over it —
// the least there could be of it, for laid back over the background (Porter
// and Duff's "over") it is the pixel again (Smith and Blinn, "Blue screen
// matting", 1996, solved for a background of one grey). Needs blend.wgsl.
//
// ↩️Till 2026-12-26 it was 「After Effects' Unmult (card the-fx-list-grows-on-
// its-laid-floor)」, and the sums are the same still: `core/unmult.dart` has
// what changed, and what its source leaves unsaid.
//
// ⛔NO BACKGROUND IS DEFINED HERE — the app makes the words from the effect
// (`core/unmult.dart`, which runs the same steps over the one pixel the
// eyedropper reads). They are four, its host reading them through
//   fn law_word(at: u32) -> u32
// :
//   0  off white (1), not black (0)
//   1  up to where black is black, or from where white is white
//   2  how far past that a pixel is all there: 1 at the least, and at the
//      most four times the scale
//   3  whether what lay over it is put (1), or the colour it shows in (0)

// The pixel, straight on the 16-bit scale, as it is put: premultiplied.
fn unmult_16(pixel: vec4<u32>) -> vec4<u32> {
  let level = law_word(1u);
  let softness = law_word(2u);
  var near = max(pixel.x, max(pixel.y, pixel.z));
  var ground = level;
  if (law_word(0u) == 1u) {
    near = level;
    ground = min(pixel.x, min(pixel.y, pixel.z));
  }
  let past = max(near, ground) - ground;
  var kept = 65535u;
  if (past < softness) {
    kept = (past * 65535u + softness / 2u) / softness;
  }
  let alpha = blend_mul(kept, pixel.w);
  if (law_word(3u) == 0u) {
    return blend_premultiplied(vec4<u32>(pixel.xyz, alpha));
  }
  let laid = vec3<u32>(blend_mul(level, 65535u - kept));
  let over = min(max(pixel.xyz, laid) - laid, vec3<u32>(kept));
  return vec4<u32>(blend_premultiplied(vec4<u32>(over, pixel.w)).xyz, alpha);
}
