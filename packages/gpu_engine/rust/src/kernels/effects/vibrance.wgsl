// A colour made stronger where it is weak, and one made stronger everywhere
// after it, over one straight pixel: fx Vibrance and the Saturation beside
// it, After Effects' own (card eleven-colour-effects-join-the-fx-list).
// Needs hexcone.wgsl and linear.wgsl.
//
// ⛔NO AMOUNT IS DEFINED HERE — the app makes its words from the effect
// (`core/vibrance.dart`, which runs the same steps over the one pixel the
// eyedropper reads); this runs them. It is two words its host reads through
//   fn law_word(at: u32) -> u32
// beside its light (linear.wgsl):
//   0  its vibrance, 1  its saturation, 2^16 at one, an i32's bits each
//
// What a colour is worked out by is in light, its shares 2^16 at one.

// 5/6, .485, and .288 and .712, the two a saturation's grey is of.
const VIBRANCE_ROOM: u32 = 54613u;
const VIBRANCE_SKIN_HOLDS: u32 = 31785u;
const VIBRANCE_GREY_RED: u32 = 18874u;
const VIBRANCE_GREY_GREEN: u32 = 46662u;

// How much of a skin's `hue` is: whole from red to 30 degrees, none from 45
// on, and from 300 on more again.
fn vibrance_skin(hue: u32) -> u32 {
  if (hue <= 0x8000u) {
    return HLS_ONE;
  }
  if (hue < 0xc000u) {
    return (0xc000u - hue) << 2u;
  }
  return max(hue, 0x50000u) - 0x50000u;
}

// What a colour's channels lie apart by, of its highest, and how much
// brighter that comes to be, once its vibrance is moved.
struct Vibrant {
  saturation: u32,
  brighter: i32,
}

// Weaker by `by` of the way, the less the weaker it is.
fn vibrance_down(strong: u32, deep: u32, bends: u32, by: u32) -> Vibrant {
  let held = hls_part(deep, hls_part(strong, HLS_ONE + strong) >> 1u);
  return Vibrant(
    hls_part(hls_part(strong, HLS_ONE - (by >> 2u)), HLS_ONE - hls_part(by, HLS_ONE - held)),
    -i32(hls_part(bends, by)),
  );
}

// Stronger by `by` of the way, `skin` of it held back.
fn vibrance_up(strong: u32, deep: u32, bends: u32, by: u32, skin: u32, least: u32) -> Vibrant {
  let way = hls_part(by, HLS_ONE - hls_part(skin, HLS_ONE - by));
  let weak = hls_part(HLS_ONE - strong, HLS_ONE - (least >> 8u));
  let room = hls_part(
    hls_part(hls_part(way, VIBRANCE_ROOM), weak),
    hls_part(deep, HLS_ONE - hls_part(skin, VIBRANCE_SKIN_HOLDS)),
  );
  let whole = HLS_ONE - room;
  return Vibrant(hls_share(min(strong, whole), whole), i32(hls_part(bends, way) >> 2u));
}

fn vibrance_laid(light: vec3<u32>, by: i32) -> vec3<u32> {
  let most = max(light.x, max(light.y, light.z));
  let least = min(light.x, min(light.y, light.z));
  if (by == 0 || most == least) {
    return light;
  }
  let strong = hls_share(most - least, most);
  let weak = HLS_ONE - strong;
  // What there is to do by how light it is: none at black, all from a
  // sixteenth of the light on.
  let lit = min(most >> 4u, HLS_ONE);
  let deep = hls_part(lit, 2u * HLS_ONE - lit);
  let spread = HLS_ONE - hls_part(strong, weak);
  let bends = hls_part(hls_part(HLS_ONE - (most >> 8u), HLS_ONE - hls_part(spread, spread)), deep);
  var made: Vibrant;
  if (by < 0) {
    made = vibrance_down(strong, deep, bends, u32(-by));
  } else {
    let skin = hls_part(vibrance_skin(hls_of(light).hue), HLS_ONE - hls_part(strong, strong));
    made = vibrance_up(strong, deep, bends, u32(by), skin, least);
  }
  let top = light_part(most, u32(i32(HLS_ONE) + made.brighter));
  return vec3<u32>(
    vibrance_channel(light.x, most, least, top, made.saturation),
    vibrance_channel(light.y, most, least, top, made.saturation),
    vibrance_channel(light.z, most, least, top, made.saturation),
  );
}

// A channel as far under `top` as it was under `most`, of what there is.
fn vibrance_channel(light: u32, most: u32, least: u32, top: u32, saturation: u32) -> u32 {
  return light_part(top, HLS_ONE - hls_part(hls_share(most - light, most - least), saturation));
}

// A channel's light `share` as far from `grey` as it is, none under black.
fn vibrance_from_grey(light: u32, grey: u32, share: u32) -> u32 {
  if (light < grey) {
    return grey - min(light_part(grey - light, share), grey);
  }
  return grey + light_part(light - grey, share);
}

// The two over a straight pixel on the 16-bit scale, its alpha as it was.
fn vibrance_16(pixel: vec4<u32>) -> vec4<u32> {
  let light = vibrance_laid(
    vec3<u32>(light_of(pixel.x), light_of(pixel.y), light_of(pixel.z)),
    bitcast<i32>(law_word(0u)),
  );
  let grey = light_part(light.x, VIBRANCE_GREY_RED) + light_part(light.y, VIBRANCE_GREY_GREEN);
  let share = u32(i32(HLS_ONE) + bitcast<i32>(law_word(1u)));
  return vec4<u32>(
    light_value(vibrance_from_grey(light.x, grey, share)),
    light_value(vibrance_from_grey(light.y, grey, share)),
    light_value(vibrance_from_grey(light.z, grey, share)),
    pixel.w,
  );
}
