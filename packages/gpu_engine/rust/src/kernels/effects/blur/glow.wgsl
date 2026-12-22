// fx Glow's light laid with the picture it comes of, After Effects' own
// (🔬AE 2027, 2026-12-23, card a-glow-joins-the-fx-list: a hundred and ten
// glows, half-clear pictures among them). The light is what the op before
// put (put.wgsl) — the picture's bright part, blurred — and the picture the
// source (held_read): what the effect was handed.
//
// First the light at its intensity, no further than its own alpha — or, in
// two colours, the colour that stands for how strong it is there along the
// cycle from one to the other, that strength at the intensity its alpha.
// Then the picture blended onto the light by the operation, and the picture
// once more over that or under it, where it is kept so. Add alone sums the
// two premultiplied, and is held to the alpha once, at the end.
//
// The light may be a shadow: fx Drop Shadow's picture is laid over what it
// casts (colour.wgsl's cast_run) as one over a light by itself is.
//
// In integers, premultiplied on the 16-bit scale between the steps, and
// each step rounded to it once.
//
// Needs shared/tile.wgsl, blend/blend.wgsl, held.wgsl and put.wgsl.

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
  // its own colours (0); there, over and over (1); or the second at both
  // ends and the first between (2) — After Effects' Triangle A>B>A.
  cycle: u32,
  // The two colours, R|G<<8|B<<16.
  first: u32,
  second: u32,
  // How often it goes round, 2^8 once; how much stronger than it is the
  // light is taken for, whole and round to none again at 2^16; and how far
  // along the way the two are even, of 2^16.
  loops: u32,
  phase: u32,
  middle: u32,
}

const GLOW_ALONE: u32 = 32u;
const GLOW_OVER: u32 = 0u;
const GLOW_UNDER: u32 = 1u;
const GLOW_ROUND: u32 = 1u;
const GLOW_TURN: u32 = 0x10000u;

@group(0) @binding(3) var<uniform> glow: Glow;

// A channel at the intensity: at most 255 · 65535 and one channel more.
fn glow_times(channel: u32) -> u32 {
  return min(channel * glow.times + blend_mul(channel, glow.part), W_ONE);
}

// How far along from the first colour to the second a strength stands, of
// 2^16: all the way where there is no light, and back to it a time round.
// After Effects reads a table of 256 colours, the strongest light its last
// — a 256th short of the first colour. At most 32512 · 65535: a u32.
fn glow_along(strength: u32) -> u32 {
  let taken = (strength - (strength >> 8u) + glow.phase) & (GLOW_TURN - 1u);
  let left = GLOW_TURN - (glow.loops * taken >> 8u & (GLOW_TURN - 1u));
  if (glow.cycle == GLOW_ROUND) {
    return left;
  }
  // There and back: nearest half way round.
  let twice = 2u * left;
  return max(twice, GLOW_TURN) - min(twice, GLOW_TURN);
}

// The colour a strength stands for, on the 16-bit scale: the two even at
// the middle, and straight from it to either.
fn glow_colour(strength: u32) -> vec3<u32> {
  let along = glow_along(strength);
  const HALF: u32 = 0x8000u;
  var second = 0u;
  if (along <= glow.middle) {
    second = along * HALF / glow.middle;
  } else {
    second = HALF + (along - glow.middle) * HALF / (GLOW_TURN - glow.middle);
  }
  let one = blend_unpack8(glow.first).xyz;
  let other = blend_unpack8(glow.second).xyz;
  return (one * (GLOW_TURN - second) + other * second + HALF) >> vec3<u32>(16u);
}

fn glow_mul(colour: vec3<u32>, share: u32) -> vec3<u32> {
  return vec3<u32>(blend_mul(colour.x, share), blend_mul(colour.y, share), blend_mul(colour.z, share));
}

// The light as it shows by itself: laid, premultiplied, and the colour it
// is of — in two, there where none of it is laid.
struct GlowLight {
  laid: vec4<u32>,
  colour: vec3<u32>,
}

fn glow_light(put: vec4<u32>) -> GlowLight {
  if (glow.cycle == 0u) {
    let colour = vec3<u32>(glow_times(put.x), glow_times(put.y), glow_times(put.z));
    let laid = vec4<u32>(min(colour, vec3<u32>(put.w)), put.w);
    return GlowLight(laid, glow_straight(laid).xyz);
  }
  let colour = glow_colour(put.w);
  let strength = glow_times(put.w);
  return GlowLight(vec4<u32>(glow_mul(colour, strength), strength), colour);
}

// A premultiplied pixel straight, as a blend reads it.
fn glow_straight(pixel: vec4<u32>) -> vec4<u32> {
  if (pixel.w == 0u) {
    return vec4<u32>(0u);
  }
  return vec4<u32>(
    blend_over_alpha(pixel.x * W_ONE, pixel.w),
    blend_over_alpha(pixel.y * W_ONE, pixel.w),
    blend_over_alpha(pixel.z * W_ONE, pixel.w),
    pixel.w,
  );
}

// The picture blended onto the light. The four operations that mix the
// channels find the light whole wherever the picture lies, however faint —
// in two colours, none of it even — and past the picture it is as faint as
// it is: After Effects' own.
fn glow_blended(light: GlowLight, picture: vec4<u32>) -> vec4<u32> {
  let finds_it_whole = blend_is_triple(glow.operation);
  let onto = vec4<u32>(light.colour, select(light.laid.w, W_ONE, finds_it_whole));
  let blended = blend_composite(glow.operation, glow_straight(picture), onto);
  let made = glow_mul(blended.xyz, blended.w);
  if (!finds_it_whole) {
    return vec4<u32>(made, blended.w);
  }
  let past = glow_mul(glow_mul(light.colour, W_ONE - picture.w), W_ONE - light.laid.w);
  return vec4<u32>(max(made, past) - past, blend_alpha_over(picture.w, light.laid.w));
}

fn glow_laid(light: GlowLight, picture: vec4<u32>) -> vec4<u32> {
  // What the operation made: a colour, and beside it what Add has not
  // summed yet — the two together may be past the scale.
  var made = light.laid;
  var more = vec3<u32>(0u);
  if (glow.operation == BLEND_ADD) {
    more = picture.xyz;
    made.w = blend_alpha_over(picture.w, light.laid.w);
  } else if (glow.operation != GLOW_ALONE) {
    made = glow_blended(light, picture);
  }
  var colour = made.xyz + more;
  var alpha = made.w;
  if (glow.picture == GLOW_OVER) {
    let left = W_ONE - picture.w;
    colour = picture.xyz + glow_mul(made.xyz, left) + glow_mul(more, left);
    alpha = blend_alpha_over(picture.w, made.w);
  } else if (glow.picture == GLOW_UNDER) {
    colour += glow_mul(picture.xyz, W_ONE - made.w);
    alpha = blend_alpha_over(made.w, picture.w);
  }
  return vec4<u32>(min(colour, vec3<u32>(alpha)), alpha);
}

@compute @workgroup_size(8, 8)
fn glow_run(@builtin(global_invocation_id) id: vec3<u32>) {
  let place = vec2<u32>(glow.from_x, glow.from_y) + id.xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  held_write(x, y, glow_laid(glow_light(put_read(x, y, glow.put_tiles)), held_read(x, y)));
}
