// A straight pixel's inks moved by which groups of colours it belongs to,
// and by how much it does to each: fx Selective Color.
//
// How much of a colour is of the two of the six it lies between
// (sixths.wgsl) and how much is grey, and that how light: black up to none
// at the middle, neutral there, and from there to white. It is of them all
// together the whole, so what is asked of every group alike is done to every
// colour alike.
//
// Its inks are what it lacks of white, cyan of red's, magenta of green's and
// yellow of blue's; black is as much of all three. One is moved by as much
// of the whole as is asked, or of what there is of it.
//
// ⛔NO MOVE IS DEFINED HERE — the app makes the words from the effect
// (`core/selective_color.dart`, which runs the same steps over the one pixel
// the eyedropper reads). One, its host reading it through
//   fn law_word(at: u32) -> u32
//   0  an ink is moved by as much of what there is of it (1), or of the
//      whole (0)
// and through
//   fn table_word(at: u32) -> u32
// OKLab's table, then, an i32's bits each:
//   a pair for each of four in turn, for each sixth of the way round — from
//   red to yellow, to green, to cyan, to blue, to magenta, to red —: how much
//   more of the three inks a colour has for how red and for how yellow it is,
//   2^14 at one, and how much of it is of the two;
//   then how much more of the three a white has, a neutral grey and a black,
//   2^13 to the whole.
//
// Needs linear.wgsl, oklab.wgsl and sixths.wgsl.

// Where they begin, and the greys'.
const SELECTIVE_ROUND: u32 = 514u;
const SELECTIVE_GREYS: u32 = SELECTIVE_ROUND + 48u;

// The whole of a colour, and of an ink moved.
const SELECTIVE_ONE: i32 = 65536;

// What the pair at `at` makes of how red and how yellow a colour is.
fn selective_pair(lab: vec3<i32>, at: u32) -> i32 {
  return oklab_part(lab.y, bitcast<i32>(table_word(at))) + oklab_part(lab.z, bitcast<i32>(table_word(at + 1u)));
}

// The three moves of the greys at `at`, a white's, a neutral one's or a
// black's.
fn selective_greys(at: u32) -> vec3<i32> {
  let first = SELECTIVE_GREYS + 3u * at;
  return vec3<i32>(
    bitcast<i32>(table_word(first)),
    bitcast<i32>(table_word(first + 1u)),
    bitcast<i32>(table_word(first + 2u)),
  );
}

fn selective_16(pixel: vec4<u32>) -> vec4<u32> {
  let lab = oklab_of(pixel.xyz);
  let own = SELECTIVE_ROUND + 8u * sixth_of(lab.yz);
  let hues = vec3<i32>(selective_pair(lab, own), selective_pair(lab, own + 2u), selective_pair(lab, own + 4u));
  // Past the line between the two a colour is all of them and no more.
  let strong = selective_pair(lab, own + 6u);
  let of_hues = (hues * ((1 << 28u) / max(strong, SELECTIVE_ONE))) >> vec3<u32>(12u);
  let grey = SELECTIVE_ONE - min(strong, SELECTIVE_ONE);
  // How far over the middle it is light, or under it.
  let over = (lab.x >> 1u) - SELECTIVE_ONE;
  let end = selective_greys(select(2u, 0u, over > 0)) * abs(over);
  let of_grey = (end + selective_greys(1u) * (SELECTIVE_ONE - abs(over))) >> vec3<u32>(13u);
  let moved = of_hues + (((grey >> 3u) * of_grey) >> vec3<u32>(13u));
  let ink = vec3<i32>(65535) - vec3<i32>(pixel.xyz);
  let by = select(vec3<i32>(65535), ink, law_word(0u) == 1u);
  let more = vec3<i32>(oklab_part(moved.x, by.x), oklab_part(moved.y, by.y), oklab_part(moved.z, by.z));
  return vec4<u32>(vec3<u32>(clamp(vec3<i32>(pixel.xyz) - more, vec3<i32>(0), vec3<i32>(65535))), pixel.w);
}
