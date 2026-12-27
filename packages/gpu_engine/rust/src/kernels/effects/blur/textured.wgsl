// fx Texturize: the picture lit as though it lay on another row's, which is
// the higher the brighter it is and the more opaque: a matt surface
// (Lambert's), turned by its slope as Blinn has it ("Simulation of wrinkled
// surfaces", 1978), and its slope taken of the eight round a pixel as Horn
// takes it ("Hill shading and the reflectance map", 1981). The light comes
// from as high as it comes from far, 45 degrees, as a map's does.
//
// What is flat is lit as it was. Of a slope, up the paper by `slope` a pixel,
// it is as much of that light (linear.wgsl) as
//   (1 - slope · towards) / sqrt(1 + slope · slope)
// where that is more than none, and white where it is more than white:
// `towards` is the way the light comes from.
//
// ↩️A draft of it, never landed, was held to eleven of After Effects 2027's
// (2026-12-25, card what-another-row-tells-joins-the-fx-list): each channel
// by how much more of it the row has a pixel towards the light than a pixel
// away. This is another formula (card effects-made-our-own-way).
//
// Its words:
//   0…3  the paper's left, top, right and bottom, i32s: its edge stands in for
//        what lies past it, and nothing off it is lit
//   4, 5 the way the light comes from, 2^14 at one: i32s
//   6    how steep a row is that is a 65535th brighter on one side than on
//        the other, each side its three pixels and the middle one twice:
//        2^-41 at one
//
// Needs shared/luma.wgsl, shared/wide.wgsl, shared/isqrt.wgsl, linear.wgsl and
// told.wgsl.

// One, of a slope and of what is lit by it. A row six pixels high at the most
// rises no more than three from a pixel to the next, across or down: their
// squares together are below 2^31.
const TEXTURED_ONE: i32 = 8192;

// How high the row lies at `there`, all it can at 65535.
fn textured_high(there: vec2<i32>) -> i32 {
  let paper = vec4<i32>(colour_words[0]);
  let first = vec2<i32>(held.grid_x0, held.grid_y0);
  let past = first + vec2<i32>(vec2<u32>(held.grid_columns, held.grid_rows) * TILE_SIDE);
  return i32(told_bright(clamp(there, max(paper.xy, first), min(paper.zw, past) - 1)));
}

fn textured_slope(higher: i32) -> i32 {
  return bitcast<i32>(wide_round(wide_mul_i32(bitcast<i32>(law_word(6u)), higher), 28u).x);
}

// How much of a flat one's light falls at `at`, 2^16 at all of it: at most
// the square root of two of it, where the row faces the light.
fn textured_share(at: vec2<i32>) -> u32 {
  let nw = textured_high(at + vec2<i32>(-1, -1));
  let ne = textured_high(at + vec2<i32>(1, -1));
  let sw = textured_high(at + vec2<i32>(-1, 1));
  let se = textured_high(at + vec2<i32>(1, 1));
  let across = textured_high(at + vec2<i32>(1, 0)) - textured_high(at - vec2<i32>(1, 0));
  let down = textured_high(at + vec2<i32>(0, 1)) - textured_high(at - vec2<i32>(0, 1));
  let slope = vec2<i32>(
    textured_slope(ne + se - nw - sw + 2 * across),
    textured_slope(sw + se - nw - ne + 2 * down),
  );
  let towards = bitcast<vec2<i32>>(vec2<u32>(law_word(4u), law_word(5u)));
  let turned = (slope.x * towards.x + slope.y * towards.y + 8192) >> 14u;
  let faces = u32(max(TEXTURED_ONE - turned, 0));
  let steep = isqrt_round(u32(TEXTURED_ONE * TEXTURED_ONE + slope.x * slope.x + slope.y * slope.y));
  return ((faces << 16u) + steep / 2u) / steep;
}

fn textured_at(at: vec2<i32>) -> vec4<u32> {
  let own = held_straight(at.x, at.y);
  let share = textured_share(at);
  let lit = vec3<u32>(
    light_value(light_part(light_of(own.x), share)),
    light_value(light_part(light_of(own.y), share)),
    light_value(light_part(light_of(own.z), share)),
  );
  return blend_premultiplied(vec4<u32>(select(own.xyz, lit, on_the_paper(0u, at)), own.w));
}
