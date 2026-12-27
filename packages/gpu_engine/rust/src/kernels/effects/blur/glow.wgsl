// fx Glow's light laid with the picture it comes of. The light is what the
// op before put (put.wgsl) — the bright part of the picture, blurred: light,
// not the colour that shows it (bright.wgsl) — and the picture the source
// (held_read): what the effect was handed.
//
// ↩️Till 2026-12-26 it was 「After Effects' own (🔬AE 2027, 2026-12-23, card
// a-glow-joins-the-fx-list: a hundred and ten glows, half-clear pictures
// among them)」, its cycle 「After Effects' Triangle A>B>A」, its two colours
// read there off 「a table of 256 colours, the strongest light its last」 (card
// effects-made-our-own-way; `glow.dart` has what changed).
//
// First the light at its intensity: as much more of it covers, its colour
// the same — or, in two colours, the colour that stands for how strong it is
// there, along the cycle from one to the other. Then the picture blended
// onto the light by the operation, as a row over another is (blend.wgsl) —
// but Add, which adds the two as light: what reaches the eye of a lamp in
// front of a wall is the two lights' sum (Gritz and d'Eon, "The importance
// of being linear", GPU Gems 3 24, 2007). Then the picture once more over
// that or under it, where it is kept so.
//
// In integers, on the 16-bit scale between the steps, and each step rounded
// to it once.
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl, put.wgsl, linear.wgsl
// and oklab.wgsl, whose table is what is laid by.

struct Glow {
  // blend.wgsl's mode, or GLOW_ALONE.
  operation: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  // Where the picture lies once more: over what the two made (0), under it
  // (1), or not (2).
  picture: u32,
  // The intensity, its whole part and its 65535ths.
  times: u32,
  part: u32,
  // The way from the first colour to the second as the light fades: none,
  // its own colours (0); there, over and over (1); or there and back (2).
  cycle: u32,
  // How often it goes so from the strongest light to none, 2^8 once; how far
  // along one it begins, a turn at 2^16; and how far along the way the two
  // are even, of 2^16.
  loops: u32,
  phase: u32,
  middle: u32,
  // The two colours where OKLab has them.
  first_light: i32,
  first_red: i32,
  first_yellow: i32,
  second_light: i32,
  second_red: i32,
  second_yellow: i32,
}

const GLOW_ALONE: u32 = 32u;
const GLOW_OVER: u32 = 0u;
const GLOW_UNDER: u32 = 1u;
const GLOW_ROUND: u32 = 1u;
const GLOW_TURN: u32 = 0x10000u;

@group(0) @binding(3) var<uniform> glow: Glow;
@group(0) @binding(5) var<storage, read> glow_table: array<u32>;

fn table_word(at: u32) -> u32 {
  return glow_table[at];
}

// A strength at the intensity: at most 255 · 65535 and one more.
fn glow_times(strength: u32) -> u32 {
  return min(strength * glow.times + blend_mul(strength, glow.part), W_ONE);
}

// How far along from the first colour to the second a strength stands, of
// 2^16: at the first where the light is strongest. A cycle's end is its
// second colour, and only what is past it the next one's first.
fn glow_along(strength: u32) -> u32 {
  let faded = GLOW_TURN - strength - (strength >> 15u);
  let gone = (glow.loops * faded >> 8u) - glow.phase;
  let along = select(((gone - 1u) & (GLOW_TURN - 1u)) + 1u, 0u, gone == 0u);
  if (glow.cycle == GLOW_ROUND) {
    return along;
  }
  // There by half of it, and back by the other.
  return 2u * min(along, GLOW_TURN - along);
}

// The colour a strength stands for, on the 16-bit scale: the two even at
// the middle, and as evenly from it to either as the eye tells them apart.
fn glow_colour(strength: u32) -> vec3<u32> {
  let along = glow_along(strength);
  const HALF: u32 = 0x8000u;
  var second = 0u;
  if (along <= glow.middle) {
    second = along * HALF / glow.middle;
  } else {
    second = HALF + (along - glow.middle) * HALF / (GLOW_TURN - glow.middle);
  }
  let share = i32((second + 8u) >> 4u);
  let one = vec3<i32>(glow.first_light, glow.first_red, glow.first_yellow);
  let other = vec3<i32>(glow.second_light, glow.second_red, glow.second_yellow);
  return oklab_colour((one * (4096 - share) + other * share + 2048) >> vec3<u32>(12u));
}

// The light a colour is.
fn glow_light_of(colour: vec3<u32>) -> vec3<u32> {
  return vec3<u32>(light_of(colour.x), light_of(colour.y), light_of(colour.z));
}

fn glow_shown(light: vec3<u32>) -> vec3<u32> {
  return vec3<u32>(light_value(light.x), light_value(light.y), light_value(light.z));
}

// `light`, `strength` of it, added to the straight `picture` as light is.
fn glow_added(light: vec3<u32>, strength: u32, picture: vec4<u32>) -> vec4<u32> {
  let alpha = blend_alpha_over(picture.w, strength);
  if (alpha == 0u) {
    return vec4<u32>(0u);
  }
  // Neither covers more than the two do.
  let there = picture.w * GLOW_TURN / alpha;
  let more = strength * GLOW_TURN / alpha;
  let own = glow_light_of(picture.xyz);
  return vec4<u32>(glow_shown(vec3<u32>(
    light_part(own.x, there) + light_part(light.x, more),
    light_part(own.y, there) + light_part(light.y, more),
    light_part(own.z, there) + light_part(light.z, more),
  )), alpha);
}

// What the operation makes of the light and the picture, straight.
fn glow_made(put: vec4<u32>, picture: vec4<u32>) -> vec4<u32> {
  let strength = glow_times(put.w);
  var colour: vec3<u32>;
  var light: vec3<u32>;
  if (glow.cycle == 0u) {
    let own = held_apart(put).xyz;
    light = (own + (own >> vec3<u32>(15u))) << vec3<u32>(8u);
    colour = glow_shown(light);
  } else {
    colour = glow_colour(put.w);
    light = glow_light_of(colour);
  }
  if (glow.operation == BLEND_ADD) {
    return glow_added(light, strength, picture);
  }
  if (glow.operation == GLOW_ALONE) {
    return vec4<u32>(colour, strength);
  }
  return blend_composite(glow.operation, picture, vec4<u32>(colour, strength));
}

@compute @workgroup_size(8, 8)
fn glow_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(glow.from_x, glow.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let picture = held_read(x, y);
  let made = blend_premultiplied(glow_made(put_read(x, y, glow.put_tiles), held_apart(picture)));
  if (glow.picture == GLOW_OVER) {
    held_write(x, y, put_under(picture, made));
  } else if (glow.picture == GLOW_UNDER) {
    held_write(x, y, put_under(made, picture));
  } else {
    held_write(x, y, made);
  }
}
