// A colour changed where it is chosen, over one straight pixel: fx Change
// Color, Change to Color and Leave Color. How much of the pixel's colour is
// chosen, what it is made, and the two mixed by how much — in OKLab, but for
// a choice by red, green and blue, which is by those. Needs hexcone.wgsl,
// linear.wgsl and oklab.wgsl.
//
// ↩️Till 2026-12-26 the three were 「After Effects' own (card the-fx-list-
// grows-on-its-laid-floor)」, in HLS, and a choice by chroma by 「AE's I and Q
// of a colour in sixteenths of a byte, each a whole number of 255ths of its
// own span」 (card effects-made-our-own-way).
//
// ⛔NO CHANGE IS DEFINED HERE — the app makes its words from the effect
// (`core/color_change.dart`, which runs the same steps over the one pixel
// the eyedropper reads); this runs them. A change is eighteen words its host
// reads through
//   fn law_word(at: u32) -> u32
// , an i32's bits each but the first:
//   0      how: bits 0-1 what chooses — red, green and blue (0), hue (1),
//          hue and strength (2), hue, strength and lightness each by a
//          tolerance of its own (3); bit 2 the choice turned over; bit 3 the
//          choice shown in place of the picture
//   1-4    the colour named, as the choice has it: its red, green and blue;
//          its hue; its two of OKLab; its hue, its strength and its lightness
//          — these, and how far off them, 2^16 at one, and what it is made
//          OKLab's own 2^18
//   5, 6   how far from it a colour is chosen whole, and how much farther
//          the choice fades to none
//   7-9    by three, how far off the hue, the strength and the lightness
//          each lie at the edge
//   10, 11 a turn and a stretch of its two of OKLab, as the cosine and the
//          sine of the one by the other, 2^16 at one
//   12, 13 what is added to the two
//   14, 15 and to those how much for each of its strength: a hue set
//   16, 17 its lightness, by the first of 2^16, and the second added
//
// A hue here is where a colour lies round the greys on a circle 2^14 about
// them (`change_hue`), and how far two are apart the straight way across: a
// colour too weak to tell its hue lies in between, a grey at the middle.

const CHANGE_CHOICE: u32 = 3u;
const CHANGE_BY_HUE: u32 = 1u;
const CHANGE_BY_CHROMA: u32 = 2u;
const CHANGE_BY_THREE: u32 = 3u;
const CHANGE_INVERTED: u32 = 0x04u;
const CHANGE_SHOWS_THE_CHOICE: u32 = 0x08u;

// The least strength whose hue is told whole: 0.02, a difference just seen
// (CSS Color 4 §12.2's JND of a deltaE OK).
const CHANGE_JUST_SEEN: u32 = 1311u;

fn change_told(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

fn change_pair(at: u32) -> vec2<i32> {
  return vec2<i32>(change_told(at), change_told(at + 1u));
}


// `x`, below 2^17 either way, over `whole`, 2^14 at one, a half away from
// none.
fn change_over(x: i32, whole: u32) -> i32 {
  let over = i32(((u32(abs(x)) << 14u) + (whole >> 1u)) / whole);
  return select(over, -over, x < 0);
}

// Where round the greys the two of OKLab lie, `strong` far from them.
fn change_hue(by: vec2<i32>, strong: u32) -> vec2<i32> {
  let whole = max(strong, CHANGE_JUST_SEEN);
  return vec2<i32>(change_over(by.x, whole), change_over(by.y, whole));
}

// How far apart by three, 2^15 at the edge: each of the three a share of its
// own tolerance, one past it as far off as nothing reaches.
fn change_far_by_three(off: vec3<u32>) -> u32 {
  let reach = vec3<u32>(law_word(7u), law_word(8u), law_word(9u));
  if (any(off > reach)) {
    return 0xffffu;
  }
  let shares = vec3<u32>(
    hls_share(off.x, max(reach.x, 1u)),
    hls_share(off.y, max(reach.y, 1u)),
    hls_share(off.z, max(reach.z, 1u)),
  ) >> vec3<u32>(1u);
  return isqrt_round(dot(shares, shares));
}

// How far colour c, which lies at `fine`, is from the one named. No square
// is past 2^31, all of them together below 2^32.
fn change_far(c: vec3<u32>, fine: vec3<i32>) -> u32 {
  let lab = (fine + 2) >> vec3<u32>(2u);
  let choice = law_word(0u) & CHANGE_CHOICE;
  if (choice == CHANGE_BY_CHROMA) {
    return oklab_apart(lab.yz - change_pair(1u));
  }
  if (choice == 0u) {
    let off = abs(vec3<i32>(c) - vec3<i32>(change_pair(1u), change_told(3u))) >> vec3<u32>(1u);
    return isqrt_round(u32(off.x * off.x) + u32(off.y * off.y) + u32(off.z * off.z));
  }
  let strong = oklab_apart(lab.yz);
  let across = oklab_apart(change_hue(lab.yz, strong) - change_pair(1u));
  if (choice == CHANGE_BY_HUE) {
    return across;
  }
  return change_far_by_three(vec3<u32>(
    across,
    u32(abs(i32(strong) - change_told(3u))),
    u32(abs(lab.x - change_told(4u))),
  ));
}

// How much of a colour so `far` off is chosen: all of it within the reach,
// and past it less the farther, by a curve as level where it begins as where
// it ends (Hermite's 3t² - 2t³).
fn change_chosen(far: u32) -> u32 {
  let past = max(far, law_word(5u)) - law_word(5u);
  let fade = law_word(6u);
  if (past >= fade) {
    return select(0u, HLS_ONE, past == 0u);
  }
  let way = hls_share(past, fade);
  return HLS_ONE - hls_part(hls_part(way, way), 3u * HLS_ONE - 2u * way);
}

// Where a colour that lies at `lab` is taken. Its strength is taken of the
// halves, whose squares together are below 2^32 of any colour's.
fn change_made(lab: vec3<i32>) -> vec3<i32> {
  let turn = change_pair(10u);
  let more = change_pair(12u);
  let toward = change_pair(14u);
  let strong = i32(oklab_chroma(lab));
  return vec3<i32>(
    clamp(oklab_part(lab.x, change_told(16u)) + change_told(17u), 0, OKLAB_ONE),
    oklab_part(lab.y, turn.x) - oklab_part(lab.z, turn.y) + more.x + oklab_part(strong, toward.x),
    oklab_part(lab.y, turn.y) + oklab_part(lab.z, turn.x) + more.y + oklab_part(strong, toward.y),
  );
}

// The change over a straight pixel on the 16-bit scale: its alpha as it
// was, and all of it where none of its colour is chosen.
fn change_16(pixel: vec4<u32>) -> vec4<u32> {
  let c = pixel.xyz;
  let lab = oklab_of(c);
  let how = law_word(0u);
  var chosen = change_chosen(change_far(c, lab));
  if ((how & CHANGE_INVERTED) != 0u) {
    chosen = HLS_ONE - chosen;
  }
  if ((how & CHANGE_SHOWS_THE_CHOICE) != 0u) {
    return vec4<u32>(vec3<u32>(chosen - (chosen >> 16u)), pixel.w);
  }
  if (chosen == 0u) {
    return pixel;
  }
  return vec4<u32>(hls_toward(c, oklab_colour(change_made(lab)), chosen), pixel.w);
}
