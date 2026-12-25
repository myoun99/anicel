// Every colour moved in HLS, over one straight pixel: fx Color Balance
// (HLS), and fx Invert's hue, lightness and saturation, After Effects' own
// (card eleven-colour-effects-join-the-fx-list). Needs hexcone.wgsl.
//
// ⛔NO CHANGE IS DEFINED HERE — the app makes its words from the effect
// (`core/hls_change.dart`, which runs the same steps over the one pixel the
// eyedropper reads); this runs them. A change is five words its host reads
// through
//   fn law_word(at: u32) -> u32
// :
//   0  what of a colour is turned over: bit 0 its hue, as far the other way
//      round from red; bit 1 its lightness; bit 2 how far its channels lie
//      apart, no farther than its lightness lets them
//   1  what its hue is turned by, an i32's bits
//   2  how much of its way to white it goes, of 2^16 — below nothing, to
//      black —, before anything else, and
//   3  of its channels' way as far apart as they go — below nothing,
//      together —, an i32's bits each. A grey's stay together
//   4  how much of it is laid over what was, of 2^16

const HLS_HUE_OVER: u32 = 1u;
const HLS_LIGHT_OVER: u32 = 2u;
const HLS_CHROMA_OVER: u32 = 4u;

// `chroma` of a colour that lies where `most` is the most there is, turned
// over or moved.
fn hls_apart(chroma: u32, most: u32, over: bool) -> u32 {
  if (over) {
    return min(65535u - chroma, most);
  }
  if (chroma == 0u) {
    return 0u;
  }
  let by = bitcast<i32>(law_word(3u));
  let way = select(i32(most) - i32(chroma), -i32(chroma), by < 0);
  return u32(hls_moved(chroma, way, u32(abs(by))));
}

// The change over a straight pixel on the 16-bit scale, its alpha as it was.
fn hls_16(pixel: vec4<u32>) -> vec4<u32> {
  let c = pixel.xyz;
  let does = law_word(0u);
  let lit = bitcast<i32>(law_word(2u));
  let end = vec3<u32>(select(65535u, 0u, lit < 0));
  let at = hls_of(hls_toward(c, end, u32(abs(lit))));
  let hue = select(i32(at.hue), i32(HLS_TURN / 2u) - i32(at.hue), (does & HLS_HUE_OVER) != 0u);
  let turned = hue + bitcast<i32>(law_word(1u)) + i32(HLS_TURN);
  let light = select(at.light, HLS_WHITE - at.light, (does & HLS_LIGHT_OVER) != 0u);
  let made = hls_colour(Hls(
    u32(turned) % HLS_TURN,
    light,
    hls_apart(at.chroma, hls_most(light), (does & HLS_CHROMA_OVER) != 0u),
  ));
  return vec4<u32>(hls_toward(c, made, law_word(4u)), pixel.w);
}
