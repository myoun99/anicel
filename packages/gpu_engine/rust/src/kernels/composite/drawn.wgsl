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
// sheet's or a buffer's own (drawn.rs `record_of`). A line's is its own
// (`line_strip`).
@group(0) @binding(0) var<storage, read> plan: array<u32>;
@group(0) @binding(1) var sheet: texture_2d<f32>;
@group(0) @binding(2) var by: sampler;

// Where the record's own words start: past a step and an outline.
const DRAW_OWN: u32 = 38u;

fn own_f32(at: u32) -> f32 {
  return bitcast<f32>(plan[DRAW_OWN + at]);
}

// R1's source, which resample.wgsl's own readers name: none reads it
// here — a sheet is read Nearest by R1's point alone (drawn_nearest).
fn resample_texel(source: u32, x: i32, y: i32) -> u32 {
  return 0u;
}

// Where R1's map is in a sheet's record (drawn.rs).
const DRAW_MAP: u32 = DRAW_OWN + 12u;
// And where the piece of a sheet that is drawn is (drawn.rs
// `DrawStep::Piece`): its first texel, and the one past its last.
const DRAW_PIECE: u32 = DRAW_MAP + 16u;

fn piece_first() -> vec2<i32> {
  return bitcast<vec2<i32>>(vec2<u32>(plan[DRAW_PIECE], plan[DRAW_PIECE + 1u]));
}

fn piece_past() -> vec2<i32> {
  return bitcast<vec2<i32>>(vec2<u32>(plan[DRAW_PIECE + 2u], plan[DRAW_PIECE + 3u]));
}

@fragment
fn drawn_clear() -> @location(0) vec4<f32> {
  return vec4<f32>(0.0);
}

// The world's texels, which a sheet's texture may hold more than (sheet.rs
// `Sheet::over`): none past them is read.
fn sheet_side() -> vec2<i32> {
  let world = plan[DRAW_OWN + 9u];
  return vec2<i32>(i32(world & 0xffffu), i32(world >> 16u));
}

struct SheetPlace {
  // The texel a centre lies in.
  cell: vec2<i32>,
  // How far into it.
  part: vec2<f32>,
}

// Where a target's pixel lies on a sheet: told from the camera alone, whole
// pixels and the rest, and the sheet's corner taken off in whole ones
// (drawn.rs).
// ↩️Told from the sheet's corner till 2026-12-29, folded into the map's
// offsets: the last bits went by where that lay, and where a box carried a
// picture past what its canvas had reached, a column of the screen was a
// level off the one it let go of there (card a-float-is-one-level-off-
// where-it-lands-at-an-odd-zoom).
fn sheet_place(centre: vec2<f32>) -> SheetPlace {
  let place = vec2<f32>(
    own_f32(0u) * centre.x + own_f32(1u) * centre.y + own_f32(2u),
    own_f32(3u) * centre.x + own_f32(4u) * centre.y + own_f32(5u),
  );
  let whole = floor(place);
  let corner = bitcast<vec2<i32>>(vec2<u32>(plan[DRAW_OWN + 10u], plan[DRAW_OWN + 11u]));
  return SheetPlace(vec2<i32>(whole) + corner, place - whole);
}

// `share` of the way from a texel's middle to the next one's, as a sampler
// is asked for it.
//
// ⚠️TO THE 256TH A SAMPLER TELLS, AND A QUARTER OF ONE PAST IT: it is handed
// a place as a share of the texture's side, which rounds one way or the
// other by how large that is — and one between two of its steps went to the
// one or the other by that.
fn sampled_share(share: f32) -> f32 {
  return (floor(share * 256.0 + 0.5) + 0.25) / 256.0;
}

// What texel `i`, counted from the one the centre lies in, weighs in R1's
// tent of radius `r`, the centre `p` into that one, along one axis
// (resample.wgsl `resample_blend`): max(0, r − |i + ½ − p|).
fn tent_weight(i: i32, p: f32, r: f32) -> f32 {
  return max(0.0, r - abs(f32(i) + 0.5 - p));
}

// Texels `i` and `i + 1` along one axis as one read by the sampler between
// their centres where their weights put it: how far past the first's, and
// what the two weigh.
fn tent_pair(i: i32, p: f32, r: f32) -> vec2<f32> {
  let first = tent_weight(i, p, r);
  let second = tent_weight(i + 1, p, r);
  let both = first + second;
  if (both == 0.0) {
    return vec2<f32>(0.0);
  }
  return vec2<f32>(sampled_share(second / both), both);
}

// What every texel the tent reaches weighs along one axis, from `first` to
// `last` — on the sheet or past it: R1 divides by them all.
fn tent_total(first: i32, last: i32, p: f32, r: f32) -> f32 {
  var total = 0.0;
  for (var i = first; i <= last; i = i + 1) {
    total = total + tent_weight(i, p, r);
  }
  return total;
}

// A SHEET THROUGH ITS CAMERA, AT ITS OPACITY: what the canvas shows there,
// whichever sheet holds it. Three ways to read one, each a draw of its own
// (drawn.rs `reading`): what one asks for is in no other's shader.

// The texel a centre lands on.
//
// 🔬BY R1'S OWN POINT, NOT THE SAMPLER'S (drawn_tests.rs, 12-13): a centre
// on a texel's border reads the texel right of it and under it in R1, and
// the one before in a sampler — at 325% a pixel in eight on the RTX 4080
// took its neighbour's texel. The point alone, not R1 whole: the Galaxy Tab
// S9 drew a screen at 125% in 16.5 ms through resample() and 7.8 by the
// point alone — every filter's draw went 9.7 → 6.8 ms with the rest of R1
// out of the shader (the walk: 25–47).
fn nearest_texel(centre: vec2<f32>, texel: ptr<function, vec2<i32>>) -> bool {
  let m = DRAW_MAP;
  let map = resample_map(array<u32, RESAMPLE_MAP_WORDS>(
    plan[m], plan[m + 1u], plan[m + 2u], plan[m + 3u], plan[m + 4u], plan[m + 5u], plan[m + 6u],
    plan[m + 7u], plan[m + 8u], plan[m + 9u], plan[m + 10u], plan[m + 11u], plan[m + 12u],
    plan[m + 13u], plan[m + 14u], plan[m + 15u],
  ));
  var at: vec2<i32>;
  if (!resample_affine_located(map, i32(centre.x), i32(centre.y), &at)) {
    return false;
  }
  *texel = vec2<i32>(resample_round16(at.x), resample_round16(at.y));
  return true;
}

@fragment
fn drawn_nearest(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  var texel: vec2<i32>;
  if (!nearest_texel(centre.xy, &texel) || any(texel < vec2<i32>(0)) || any(texel >= sheet_side())) {
    return vec4<f32>(0.0);
  }
  return textureLoad(sheet, texel, 0) * own_f32(7u);
}

// A piece's: past its edge, the texel at it.
@fragment
fn drawn_piece_nearest(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  var texel: vec2<i32>;
  if (!nearest_texel(centre.xy, &texel)) {
    return vec4<f32>(0.0);
  }
  return textureLoad(sheet, clamp(texel, piece_first(), piece_past() - 1), 0) * own_f32(7u);
}

// R1's tent of radius 1, which no more than two texels an axis lie in and
// which weigh one together: one read by the sampler. Its outermost hold
// nothing (sheet.rs `ringed`): none is read with one past them.
@fragment
fn drawn_between(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  let place = sheet_place(centre.xy);
  let share = place.part - 0.5;
  let whole = floor(share);
  let first = place.cell + vec2<i32>(whole);
  if (any(first < vec2<i32>(0)) || any(first > sheet_side() - 2)) {
    return vec4<f32>(0.0);
  }
  let between = vec2<f32>(sampled_share(share.x - whole.x), sampled_share(share.y - whole.y));
  let at = (vec2<f32>(first) + 0.5 + between) * (1.0 / vec2<f32>(textureDimensions(sheet, 0)));
  return textureSampleLevel(sheet, by, at, 0.0) * own_f32(7u);
}

// R1's tent of any other radius, premultiplied — R1 weighs a texel's colour
// by its alpha, and a sheet holds them so —: its texels read two along x and
// two along y a tap, the weights apart along each axis as R1's are.
// 🚨THE SHEET'S OWN TEXELS, NO HALVING (sheet.rs has why).
//
// Of a `piece`, each texel past its edge is the one at it: two read as one
// lie both past it or both on it but for the edge's own, so the place they
// are read at is held between the middles of its outermost.
fn tent_read(centre: vec2<f32>, piece: bool) -> vec4<f32> {
  let place = sheet_place(centre);
  let cell = place.cell;
  let p = place.part;
  let r = vec2<f32>(own_f32(6u), own_f32(8u));
  let first = vec2<i32>(floor(p - r - 0.5)) + 1;
  let last = vec2<i32>(ceil(p + r - 0.5)) - 1;
  let total = tent_total(first.x, last.x, p.x, r.x) * tent_total(first.y, last.y, p.y, r.y);
  if (total == 0.0) {
    return vec4<f32>(0.0);
  }
  // Two by two from the first the tent reaches, on the sheet or past it, so
  // the same two go together on any. Its outermost hold nothing (sheet.rs
  // `ringed`): none is read with one past them.
  var start = first;
  var stop = last;
  if (!piece) {
    start = first + (max(-cell - first, vec2<i32>(0)) + 1) / 2 * 2;
    stop = min(last, sheet_side() - 2 - cell);
  }
  let texel = 1.0 / vec2<f32>(textureDimensions(sheet, 0));
  var sum = vec4<f32>(0.0);
  for (var j = start.y; j <= stop.y; j = j + 2) {
    let y = tent_pair(j, p.y, r.y);
    if (y.y == 0.0) {
      continue;
    }
    for (var i = start.x; i <= stop.x; i = i + 2) {
      let x = tent_pair(i, p.x, r.x);
      if (x.y == 0.0) {
        continue;
      }
      var between = vec2<f32>(cell + vec2<i32>(i, j)) + 0.5 + vec2<f32>(x.x, y.x);
      if (piece) {
        between = clamp(between, vec2<f32>(piece_first()) + 0.5, vec2<f32>(piece_past()) - 0.5);
      }
      sum = sum + textureSampleLevel(sheet, by, between * texel, 0.0) * (x.y * y.y);
    }
  }
  return sum * (own_f32(7u) / total);
}

@fragment
fn drawn_tent(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  return tent_read(centre.xy, false);
}

@fragment
fn drawn_piece_tent(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  return tent_read(centre.xy, true);
}

// A quadrilateral: its colour, premultiplied as a surface holds it, over
// the share of the pixel its outline covers, or leaves (mod.rs
// `quad_step`).
@fragment
fn drawn_quad(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  let x = i32(centre.x);
  let y = i32(centre.y);
  let cover = outline_cover(plan[6u], x, y) ^ plan[7u];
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
  return vec4<f32>(f32(outline_cover(plan[6u], i32(centre.x), i32(centre.y)) ^ plan[7u]) / 255.0);
}

// A LINE'S STRIP (line.rs), two corners at each of its turns: `aside` a
// corner's own side of the line, half a pixel past its edge, for the edge to
// cover a pixel in part. ⛔Bits of the corner's number and no share of it by a
// written constant (Adreno).
struct OnTheLine {
  @builtin(position) at: vec4<f32>,
  @location(0) aside: f32,
  @location(1) along: f32,
}

// Where the turns start in the line's words: past the target's size and
// how it looks (line.rs `Lines::words`).
const LINE_TURNS: u32 = 8u;

fn line_f32(at: u32) -> f32 {
  return bitcast<f32>(plan[at]);
}

@vertex
fn line_strip(@builtin(vertex_index) corner: u32) -> OnTheLine {
  let turn = LINE_TURNS + (corner >> 1u) * 5u;
  let side = corner & 1u;
  let x = line_f32(turn + side * 2u) / line_f32(0u);
  let y = line_f32(turn + side * 2u + 1u) / line_f32(1u);
  var out: OnTheLine;
  out.at = vec4<f32>(x * 2.0 - 1.0, 1.0 - y * 2.0, 0.0, 1.0);
  out.aside = (line_f32(2u) + 0.5) * (1.0 - 2.0 * f32(side));
  out.along = line_f32(turn + 4u);
  return out;
}

// The line's light, and its dark where a dash lies: each by what it covers of
// the pixel.
@fragment
fn line_dashes(line: OnTheLine) -> @location(0) vec4<f32> {
  let period = line_f32(3u);
  let way = line.along + line_f32(5u);
  // Into the dash begun last, and how far the next still is.
  let into = way - floor(way / period) * period;
  let begun = clamp(min(into, line_f32(4u) - into) + 0.5, 0.0, 1.0);
  let begins = clamp(into - period + 0.5, 0.0, 1.0);
  let colour = mix(unpack4x8unorm(plan[6u]), unpack4x8unorm(plan[7u]), max(begun, begins));
  let cover = clamp(line_f32(2u) + 0.5 - abs(line.aside), 0.0, 1.0) * colour.a;
  return vec4<f32>(colour.rgb * cover, cover);
}

// A buffer closed: its texel under the pixel — a buffer is the target's
// size (drawn.rs) — at its opacity.
@fragment
fn drawn_closed(@builtin(position) centre: vec4<f32>) -> @location(0) vec4<f32> {
  return textureLoad(sheet, vec2<i32>(centre.xy), 0) * own_f32(7u);
}
