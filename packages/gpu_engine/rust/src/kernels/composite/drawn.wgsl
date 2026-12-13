// The screen drawn from sheets (drawn.rs): each step of a show a draw of
// one render pass, onto the target's pixels the scissor keeps, laid on
// what is there as the walk lays a step in normal (composite.wgsl) — by
// the blender, premultiplied, as the target holds them.
//
// Needs shared/wide.wgsl, shared/resample.wgsl, blend/blend.wgsl,
// shared/premultiply.wgsl, composite/outline.wgsl and shared/cover.wgsl
// before it.

// A draw's record: the step's words as the plan lays a quadrilateral's or
// a cut's (mod.rs `quad_step`) — its outline's right after it —, then a
// sheet's or a buffer's own (drawn.rs `record_of`).
@group(0) @binding(0) var<storage, read> plan: array<u32>;
@group(0) @binding(1) var sheet: texture_2d<f32>;
@group(0) @binding(2) var by: sampler;

// Where the record's own words start: past a step and an outline.
const DRAW_OWN: u32 = 38u;
// How a sheet is read (drawn.rs `Filter`).
const DRAW_NEAREST: u32 = 0u;

fn own_f32(at: u32) -> f32 {
  return bitcast<f32>(plan[DRAW_OWN + at]);
}

// R1's source, which resample.wgsl's own readers name: none reads it
// here — a sheet is read Nearest by R1's point alone (drawn_sheet).
fn resample_texel(source: u32, x: i32, y: i32) -> u32 {
  return 0u;
}

// Where R1's map is in a sheet's record (drawn.rs).
const DRAW_MAP: u32 = DRAW_OWN + 11u;

@fragment
fn drawn_clear() -> @location(0) vec4<f32> {
  return vec4<f32>(0.0);
}

// What of a sheet's texel footprint at `p` lies on the sheet, along one
// axis: R1 reads nothing past a picture's edge, where a sampler takes the
// edge's texel again. Exact for one level read between two texels; a
// halving's read is held to its level's texels.
fn on_sheet(p: f32, side: f32, level: f32) -> f32 {
  let texel = exp2(floor(level));
  return clamp(min(p, side - p) / texel + 0.5, 0.0, 1.0);
}

// A sheet through its camera: the centre's world pixel less the sheet's
// corner, folded into the map's offsets (drawn.rs), read at its level by
// its filter, at its opacity.
@fragment
fn drawn_sheet(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  let p = vec2<f32>(
    own_f32(0u) * centre.x + own_f32(1u) * centre.y + own_f32(2u),
    own_f32(3u) * centre.x + own_f32(4u) * centre.y + own_f32(5u),
  );
  let side = vec2<f32>(textureDimensions(sheet, 0));
  let level = own_f32(6u);
  let opacity = own_f32(7u);
  // 🔬NEAREST BY R1'S OWN POINT, NOT THE SAMPLER'S (drawn_tests.rs, 12-13):
  // a centre on a texel's border reads the texel right of it and under it
  // in R1, and the one before in a sampler — at 325% a pixel in eight on
  // the RTX 4080 took its neighbour's texel. The point alone, not R1
  // whole: the Galaxy Tab S9 drew a screen at 125% in 16.5 ms through
  // resample() and 7.8 by the point alone — every filter's draw went 9.7
  // → 6.8 ms with the rest of R1 out of the shader (the walk: 25–47).
  if (plan[DRAW_OWN + 8u] == DRAW_NEAREST) {
    let m = DRAW_MAP;
    let map = resample_map(array<u32, RESAMPLE_MAP_WORDS>(
      plan[m], plan[m + 1u], plan[m + 2u], plan[m + 3u], plan[m + 4u], plan[m + 5u], plan[m + 6u],
      plan[m + 7u], plan[m + 8u], plan[m + 9u], plan[m + 10u], plan[m + 11u], plan[m + 12u],
      plan[m + 13u], plan[m + 14u], plan[m + 15u],
    ));
    var at: vec2<i32>;
    if (!resample_affine_located(map, i32(centre.x), i32(centre.y), &at)) {
      return vec4<f32>(0.0);
    }
    let texel = vec2<i32>(resample_round16(at.x), resample_round16(at.y));
    if (any(texel < vec2<i32>(0)) || any(texel >= vec2<i32>(side))) {
      return vec4<f32>(0.0);
    }
    return textureLoad(sheet, texel, 0) * opacity;
  }
  let on = on_sheet(p.x, side.x, level) * on_sheet(p.y, side.y, level);
  return textureSampleLevel(sheet, by, p / side, level) * (opacity * on);
}

// A quadrilateral: its colour, premultiplied as a surface holds it, over
// the share of the pixel its outline covers.
@fragment
fn drawn_quad(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  let x = i32(centre.x);
  let y = i32(centre.y);
  let cover = outline_cover(plan[6u], x, y);
  if (cover == 0u) {
    return vec4<f32>(0.0);
  }
  let colour = unpack4x8unorm(premultiply8(blend_pack8(quad_colour(0u, x, y))));
  return colour * (f32(cover) / 255.0);
}

// A cut to an outline: what is there times the share the outline covers
// — the blender multiplies by it (drawn.rs).
@fragment
fn drawn_within(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  return vec4<f32>(f32(outline_cover(plan[6u], i32(centre.x), i32(centre.y))) / 255.0);
}

// A buffer closed: its texel under the pixel — a buffer is the target's
// size (drawn.rs) — at its opacity.
@fragment
fn drawn_closed(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  return textureLoad(sheet, vec2<i32>(centre.xy), 0) * own_f32(7u);
}
