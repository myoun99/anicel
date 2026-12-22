// A colour changed where it is chosen, over one straight pixel: fx Change
// Color, Change to Color and Leave Color, After Effects' own (card
// the-fx-list-grows-on-its-laid-floor). How much of the pixel's colour is
// chosen, what it is made, and the two mixed by how much — in HLS, the
// double hexcone, a grey's hue red's. Needs shared/luma.wgsl.
//
// ⛔NO CHANGE IS DEFINED HERE — the app makes its words from the effect
// (`core/color_change.dart`, which runs the same steps over the one pixel
// the eyedropper reads); this runs them. A change is twelve words its host
// reads through
//   fn change_word(at: u32) -> u32
// :
//   0  how: bits 0-1 what chooses — red, green and blue (0), hue (1), hue
//      and strength (2), hue, lightness and saturation each by a tolerance
//      of its own (3); bit 2 the choice turned over; bit 3 the choice shown
//      in place of the picture; bits 4-6 whether its hue, its lightness,
//      its saturation is set to the word's below, or moved by it; bit 7
//      moved only as far as it is chosen; bit 8 made toward the grey as
//      bright as it is instead (`luma_601`)
//   1  the colour named, R|G<<8|B<<16, and 2-4 its hue, lightness and
//      saturation
//   5  the tolerance, a distance squared, and 6 how far past it, squared,
//      the choice fades — or, by three, how far off the hue, the lightness
//      and (7) the saturation may lie, and 8 the share of the way to the
//      edge the choice fades over
//   9-11  the hue, lightness and saturation set, or, as an i32, moved by —
//      a hue half a turn at most; or 9 the share of the way to its grey
//
// In integers, so every device gives the same number: a channel is 65535 at
// one, a hue 2^16 a sextant, a lightness the highest channel and the lowest
// together (131070 at white), a saturation and a share 2^16 at one. Every
// product and quotient fits a word, as each function's head has it.

const CHANGE_ONE: u32 = 0x10000u;
const CHANGE_TURN: u32 = 0x60000u;
const CHANGE_WHITE: u32 = 131070u;

const CHANGE_CHOICE: u32 = 3u;
const CHANGE_BY_HUE: u32 = 1u;
const CHANGE_BY_CHROMA: u32 = 2u;
const CHANGE_BY_THREE: u32 = 3u;
const CHANGE_INVERTED: u32 = 0x04u;
const CHANGE_SHOWS_THE_CHOICE: u32 = 0x08u;
const CHANGE_SETS_HUE: u32 = 0x10u;
const CHANGE_SETS_LIGHT: u32 = 0x20u;
const CHANGE_SETS_SATURATION: u32 = 0x40u;
const CHANGE_MOVES_AS_CHOSEN: u32 = 0x80u;
const CHANGE_TO_ITS_GREY: u32 = 0x100u;

struct ChangeHls {
  hue: u32,
  light: u32,
  saturation: u32,
}

// x of whole, x at most it and whole not 0, in 2^16ths, a half up: both
// taken down till whole is below 2^16, so x·2^16 and half of whole more is
// below 2^32.
fn change_share(x: u32, whole: u32) -> u32 {
  let down = max(firstLeadingBit(whole), 15u) - 15u;
  let all = whole >> down;
  return (((x >> down) << 16u) + (all >> 1u)) / all;
}

// As much of x as `share` of 2^16 is, a half up — x below 2^19, its high
// bits and its low byte apart.
fn change_part(x: u32, share: u32) -> u32 {
  return ((x >> 8u) * share + (((x & 0xffu) * share) >> 8u) + 0x80u) >> 8u;
}

// value moved `share` of the way `by` says, to either side alike.
fn change_moved(value: u32, by: i32, share: u32) -> i32 {
  let way = i32(change_part(u32(abs(by)), share));
  return i32(value) + select(way, -way, by < 0);
}

// Colour c moved `share` of the way to `made`, a channel at a time.
fn change_toward(c: vec3<u32>, made: vec3<u32>, share: u32) -> vec3<u32> {
  let by = vec3<i32>(made) - vec3<i32>(c);
  return vec3<u32>(
    u32(change_moved(c.x, by.x, share)),
    u32(change_moved(c.y, by.y, share)),
    u32(change_moved(c.z, by.z, share)),
  );
}

// The hue `sextant` on, toward the next where its channel is over the one
// before it, back where under.
fn change_past(sextant: u32, next: u32, before: u32, chroma: u32) -> u32 {
  let at = sextant << 16u;
  if (next >= before) {
    return at + change_share(next - before, chroma);
  }
  return (at + CHANGE_TURN - change_share(before - next, chroma)) % CHANGE_TURN;
}

fn change_hls(c: vec3<u32>) -> ChangeHls {
  let high = max(c.x, max(c.y, c.z));
  let low = min(c.x, min(c.y, c.z));
  let light = high + low;
  let chroma = high - low;
  if (chroma == 0u) {
    return ChangeHls(0u, light, 0u);
  }
  var hue = 0u;
  if (high == c.x) {
    hue = change_past(0u, c.y, c.z, chroma);
  } else if (high == c.y) {
    hue = change_past(2u, c.z, c.x, chroma);
  } else {
    hue = change_past(4u, c.x, c.y, chroma);
  }
  return ChangeHls(hue, light, change_share(chroma, min(light, CHANGE_WHITE - light)));
}

fn change_rgb(at: ChangeHls) -> vec3<u32> {
  let chroma = change_part(min(at.light, CHANGE_WHITE - at.light), at.saturation);
  let hues = (vec3<u32>(at.hue) + vec3<u32>(0u, 0x40000u, 0x20000u)) % vec3<u32>(CHANGE_TURN);
  let ramps = vec3<u32>(clamp(
    abs(vec3<i32>(hues) - vec3<i32>(0x30000)) - vec3<i32>(0x10000),
    vec3<i32>(0), vec3<i32>(0x10000),
  ));
  let up = vec3<u32>(
    change_part(chroma, ramps.x), change_part(chroma, ramps.y), change_part(chroma, ramps.z),
  );
  return (vec3<u32>(at.light - chroma + 1u) + 2u * up) >> vec3<u32>(1u);
}

// A channel in sixteenths of a byte: a byte widened is just sixteen of it.
fn change_sixteenths(c: vec3<u32>) -> vec3<i32> {
  return vec3<i32>((c * 16u + 128u) / 257u);
}

// AE's I and Q of a colour in sixteenths of a byte, each a whole number of
// 255ths of its own span: weights of 2^16 at one, their sums below 2^28 in
// magnitude.
fn change_strength(c: vec3<i32>) -> vec2<i32> {
  return vec2<i32>(
    dot(c, vec3<i32>(32693, -15038, -17655)) + (13840 << 4u),
    dot(c, vec3<i32>(13231, -32727, 19491)) + (22672 << 4u),
  ) >> vec2<u32>(20u);
}

// All of a colour whose distance squared is under the tolerance's, and
// less of one past it, by the squares.
fn change_falloff(squares: u32) -> u32 {
  let reach = change_word(5u);
  if (squares < reach) {
    return CHANGE_ONE;
  }
  let past = squares - reach;
  let fade = change_word(6u);
  if (past >= fade) {
    return 0u;
  }
  return CHANGE_ONE - change_share(past, fade);
}

// The choice by three: each distance a share of its own tolerance, all of
// them together 1 at the edge. A tolerance of nothing chooses nothing.
fn change_chosen_by_three(off: vec3<u32>) -> u32 {
  let reach = vec3<u32>(change_word(5u), change_word(6u), change_word(7u));
  if (any(reach == vec3<u32>(0u)) || any(off > reach)) {
    return 0u;
  }
  let way = change_share(off.x, reach.x) + change_share(off.y, reach.y)
    + change_share(off.z, reach.z);
  if (way > CHANGE_ONE) {
    return 0u;
  }
  let left = CHANGE_ONE - way;
  let fade = change_word(8u);
  if (left >= fade) {
    return CHANGE_ONE;
  }
  return change_share(left, fade);
}

// How much of colour c, at `at`, is chosen. The most a square comes to is
// 3·4080² by three channels and 49152² by hue, both below 2^32.
fn change_chosen(c: vec3<u32>, at: ChangeHls) -> u32 {
  let choice = change_word(0u) & CHANGE_CHOICE;
  let turned = u32(abs(i32(at.hue) - i32(change_word(2u))));
  let way = min(turned, CHANGE_TURN - turned);
  if (choice == CHANGE_BY_HUE) {
    return change_falloff((way >> 2u) * (way >> 2u));
  }
  if (choice == CHANGE_BY_THREE) {
    return change_chosen_by_three(vec3<u32>(
      way,
      u32(abs(i32(at.light) - i32(change_word(3u)))),
      u32(abs(i32(at.saturation) - i32(change_word(4u)))),
    ));
  }
  let named = change_word(1u);
  let bytes = vec3<u32>(named & 0xffu, (named >> 8u) & 0xffu, (named >> 16u) & 0xffu);
  let here = change_sixteenths(c);
  if (choice == CHANGE_BY_CHROMA) {
    let far = change_strength(here) - change_strength(vec3<i32>(bytes * 16u));
    return change_falloff(u32(dot(far, far)));
  }
  let off = here - vec3<i32>(bytes * 16u);
  return change_falloff(u32(dot(off, off)));
}

fn change_made(at: ChangeHls, chosen: u32) -> ChangeHls {
  let how = change_word(0u);
  let to_ = vec3<u32>(change_word(9u), change_word(10u), change_word(11u));
  let by = bitcast<vec3<i32>>(to_);
  let share = select(CHANGE_ONE, chosen, (how & CHANGE_MOVES_AS_CHOSEN) != 0u);
  let hue = u32(change_moved(at.hue, by.x, share) + i32(CHANGE_TURN)) % CHANGE_TURN;
  let light = clamp(change_moved(at.light, by.y, share), 0, i32(CHANGE_WHITE));
  let saturation = clamp(change_moved(at.saturation, by.z, share), 0, i32(CHANGE_ONE));
  return ChangeHls(
    select(hue, to_.x, (how & CHANGE_SETS_HUE) != 0u),
    select(u32(light), to_.y, (how & CHANGE_SETS_LIGHT) != 0u),
    select(u32(saturation), to_.z, (how & CHANGE_SETS_SATURATION) != 0u),
  );
}

// The change over a straight pixel on the 16-bit scale: its alpha as it
// was, and all of it where none of its colour is chosen.
fn change_16(pixel: vec4<u32>) -> vec4<u32> {
  let c = pixel.xyz;
  let at = change_hls(c);
  let how = change_word(0u);
  var chosen = change_chosen(c, at);
  if ((how & CHANGE_INVERTED) != 0u) {
    chosen = CHANGE_ONE - chosen;
  }
  if ((how & CHANGE_SHOWS_THE_CHOICE) != 0u) {
    return vec4<u32>(vec3<u32>(chosen - (chosen >> 16u)), pixel.w);
  }
  if (chosen == 0u) {
    return pixel;
  }
  var made = change_rgb(change_made(at, chosen));
  if ((how & CHANGE_TO_ITS_GREY) != 0u) {
    made = change_toward(c, vec3<u32>(luma_601(c)), change_word(9u));
  }
  return vec4<u32>(change_toward(c, made, chosen), pixel.w);
}
