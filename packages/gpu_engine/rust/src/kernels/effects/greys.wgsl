// A colour made a grey by what colour it is, over one straight pixel: fx
// Black & White. Needs hexcone.wgsl, linear.wgsl and oklab.wgsl.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (card eleven-colour-effects-
// join-the-fx-list)」 (card effects-made-our-own-way).
//
// ⛔NO GREY IS DEFINED HERE — the app makes its words from the effect
// (`core/black_and_white.dart`, which runs the same steps over the one pixel
// the eyedropper reads, and has why); this runs them. It is fourteen words
// its host reads through
//   fn law_word(at: u32) -> u32
// beside OKLab's table:
//   0–11   how much lighter a colour is made for how red and for how yellow
//          it is, 2^14 at one, a pair for each sixth of the way round: from
//          red to yellow, to green, to cyan, to blue, to magenta, to red
//   12–13  how red and how yellow what the grey is laid in is, for how
//          light, 2^16 at one
// — an i32's bits each.

// Where the six lie, how red and how yellow, 2^14 at one.
const GREYS_RED: vec2<i32> = vec2<i32>(3684, 2062);
const GREYS_YELLOW: vec2<i32> = vec2<i32>(-1169, 3253);
const GREYS_GREEN: vec2<i32> = vec2<i32>(-3832, 2941);
const GREYS_CYAN: vec2<i32> = vec2<i32>(-2448, -645);
const GREYS_BLUE: vec2<i32> = vec2<i32>(-532, -5104);
const GREYS_MAGENTA: vec2<i32> = vec2<i32>(4498, -2771);

// Whether what lies at `at` is on round from the `corner`, no more than half
// the way.
fn greys_past(corner: vec2<i32>, at: vec2<i32>) -> bool {
  return corner.x * at.y - corner.y * at.x >= 0;
}

// Which of the six it lies past, the next not.
fn greys_sixth(at: vec2<i32>) -> u32 {
  let red = greys_past(GREYS_RED, at);
  let yellow = greys_past(GREYS_YELLOW, at);
  let green = greys_past(GREYS_GREEN, at);
  let cyan = greys_past(GREYS_CYAN, at);
  let blue = greys_past(GREYS_BLUE, at);
  let magenta = greys_past(GREYS_MAGENTA, at);
  var sixth = 5u;
  sixth = select(sixth, 4u, blue & !magenta);
  sixth = select(sixth, 3u, cyan & !blue);
  sixth = select(sixth, 2u, green & !cyan);
  sixth = select(sixth, 1u, yellow & !green);
  return select(sixth, 0u, red & !yellow);
}

fn greys_word(at: u32) -> i32 {
  return bitcast<i32>(law_word(at));
}

// The grey of a straight pixel on the 16-bit scale, its alpha as it was.
fn greys_16(pixel: vec4<u32>) -> vec4<u32> {
  let lab = oklab_of(pixel.xyz);
  let own = 2u * greys_sixth(lab.yz);
  let lighter = 4 * (oklab_part(lab.y, greys_word(own)) + oklab_part(lab.z, greys_word(own + 1u)));
  let light = clamp(lab.x + lighter, 0, OKLAB_ONE);
  let made = vec3<i32>(light, oklab_part(light, greys_word(12u)), oklab_part(light, greys_word(13u)));
  return vec4<u32>(oklab_colour(made), pixel.w);
}
