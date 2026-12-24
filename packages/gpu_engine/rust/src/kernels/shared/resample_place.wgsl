// WHERE A DESTINATION PIXEL LANDS IN ITS SOURCE, by R1's map: what the
// integer resample (resample.wgsl) lands every pixel by, and an effect that
// reads each of its pixels from another place (effects/blur/placed.wgsl).
//
// The rounding names are the spec's (gpu-int-spec-canvas 1b (1/4) R1):
// rnd(x, k) = (x + 2^(k-1)) >> k, arithmetic, so a half always goes up.
// Positions are Q.16 source pixels; |u| >= 2^31 is outside.
//
// Needs shared/wide.wgsl before it.

// 1 in Q.20, the matrix's scale.
const RESAMPLE_ONE: i32 = 1048576;

// Blend's radius ceiling and exact Pick's widest preimage: 16 px, Q.16.
//
// Unlike the floor this is not a quality knob. A homography re-derives the
// radius per pixel from `1/w` while the destination size stays fixed, so
// it grows as `1/w²` with nothing to cancel it: an ordinary corner-pin
// whose far edge is 6% of its near edge reaches r=262 — 2.8e5 taps for ONE
// output pixel, and about a second for a single 256×256 tile.
//
// Clamping is contract-safe because a narrower tent is still convex, so
// Blend still cannot ring. Past the bound minification aliases exactly as
// a mip-less sampler does, which is the honest trade.
//
// Pick needs none of this. The same corner-pin costs it 256 samples like
// every other pixel, because the subsample ceiling (resample_samples)
// bounds the work where a radius had to be clamped to.
const RESAMPLE_CEILING: u32 = 1048576u;

// A homography's w at or below 2^-12 (Q.37) is outside.
const RESAMPLE_W_FLOOR: u32 = 33554432u;

// Words one map takes, resample.rs's ResampleMap::WORDS.
const RESAMPLE_MAP_WORDS: u32 = 16u;

// The map as the CPU quantised it once: x' = a·x + b·y + c and the rest,
// a homography divided through by its corner w farthest from 0, so w is
// positive on the side of the output's centre.
struct ResampleMap {
  // Q.20
  a: i32,
  b: i32,
  d: i32,
  e: i32,
  // Q.(36 − shift)
  g: i32,
  h: i32,
  // Blend's radius floor, Q.16.
  floor: u32,
  // RESAMPLE_BLEND, RESAMPLE_PICK, RESAMPLE_COPY, RESAMPLE_NEAREST or
  // RESAMPLE_BILINEAR.
  mode: u32,
  // Q.20
  c: Wide,
  f: Wide,
  // Q.36
  i: Wide,
  // 0 when g = h = 0 and i = 1, so the map is affine — decided once on the
  // CPU (resample.rs), where the plan reading the map needs it too.
  projective: u32,
  // How much coarser than Q.36 g and h are held: 0 but for a steep
  // homography, whose g or h is past an i32 at Q.36 (resample.rs).
  shift: u32,
}

// The map from the words resample.rs's ResampleMap::words lays down, in
// the order a host keeps them — the one place that order is read.
fn resample_map(w: array<u32, RESAMPLE_MAP_WORDS>) -> ResampleMap {
  return ResampleMap(
    bitcast<i32>(w[0]),
    bitcast<i32>(w[1]),
    bitcast<i32>(w[2]),
    bitcast<i32>(w[3]),
    bitcast<i32>(w[4]),
    bitcast<i32>(w[5]),
    w[6],
    w[7],
    Wide(w[8], w[9]),
    Wide(w[10], w[11]),
    Wide(w[12], w[13]),
    w[14],
    w[15],
  );
}

// Where a destination pixel's centre lands and what its preimage spans.
struct ResamplePoint {
  // Q.16, the pixel's own centre at 0.5: rnd(u, 16) is the nearest pixel.
  u: i32,
  v: i32,
  // |du/dx| + |du/dy| and the same for v, Q.16 — a homography's capped
  // at the ceiling, past which no reader tells them apart.
  extent: vec2<u32>,
  // The Jacobian, Q.16, a homography's only: [du/dx, du/dy, dv/dx, dv/dy].
  du_dx: Wide,
  du_dy: Wide,
  dv_dx: Wide,
  dv_dy: Wide,
}

fn resample_affine(map: ResampleMap) -> bool {
  return map.projective == 0u;
}

// |u| < 2^31: an i32 other than its minimum.
fn resample_within(a: Wide) -> bool {
  return wide_fits(a) && a.x != 0x80000000u;
}

// a·X + b·Y + 2c — the numerator at doubled pixel coordinates, Q.21.
fn resample_numerator(a: i32, b: i32, c: Wide, xx: i32, yy: i32) -> Wide {
  return wide_add(wide_add(wide_mul_i32(a, xx), wide_mul_i32(b, yy)), wide_shl(c, 1u));
}

// One Jacobian entry: rnd((m − rnd(projected · n, 32 − shift)) · r, 41),
// Q.16.
fn resample_derivative(m: i32, projected: Wide, n: i32, shift: u32, r: Wide) -> Wide {
  let slope = wide_sub(wide(m), wide_round(wide_mul(projected, wide(n)), 32u - shift));
  return wide128_round(wide_mul128(slope, r), 41u).xy;
}

fn resample_capped(a: Wide) -> u32 {
  return select(a.x, RESAMPLE_CEILING, a.y != 0u || a.x > RESAMPLE_CEILING);
}

// Where pixel (x, y)'s centre lands by an affine `map`, ResamplePoint's u
// and v: false when it lands outside. The point alone, what a sheet's
// draw reads Nearest by (composite/drawn.wgsl) — resample_locate's own.
fn resample_affine_located(map: ResampleMap, x: i32, y: i32, at: ptr<function, vec2<i32>>) -> bool {
  let xx = 2 * x + 1;
  let yy = 2 * y + 1;
  let half = wide(RESAMPLE_ONE);
  let u = wide_round(wide_sub(resample_numerator(map.a, map.b, map.c, xx, yy), half), 5u);
  let v = wide_round(wide_sub(resample_numerator(map.d, map.e, map.f, xx, yy), half), 5u);
  if (!resample_within(u) || !resample_within(v)) {
    return false;
  }
  *at = vec2<i32>(bitcast<i32>(u.x), bitcast<i32>(v.x));
  return true;
}

// Locates pixel (x, y) — absolute, a clip already added — in the source;
// false when it lands outside.
fn resample_locate(map: ResampleMap, x: i32, y: i32, point: ptr<function, ResamplePoint>) -> bool {
  if (resample_affine(map)) {
    var at: vec2<i32>;
    if (!resample_affine_located(map, x, y, &at)) {
      return false;
    }
    (*point).u = at.x;
    (*point).v = at.y;
    let extent_u = wide_round(wide_add(wide(abs(map.a)), wide(abs(map.b))), 4u);
    let extent_v = wide_round(wide_add(wide(abs(map.d)), wide(abs(map.e))), 4u);
    (*point).extent = vec2<u32>(extent_u.x, extent_v.x);
    return true;
  }
  let xx = 2 * x + 1;
  let yy = 2 * y + 1;
  let nu = resample_numerator(map.a, map.b, map.c, xx, yy);
  let nv = resample_numerator(map.d, map.e, map.f, xx, yy);
  let gh = wide_add(wide_mul_i32(map.g, xx), wide_mul_i32(map.h, yy));
  let w = wide_add(wide_shl(gh, map.shift), wide_shl(map.i, 1u));
  if (!wide_less(Wide(RESAMPLE_W_FLOOR, 0u), w)) {
    return false;
  }
  // 1/w, Q.37.
  let r = wide_pow2_over(74u, w);
  let pu = wide128_round(wide_mul128(nu, r), 42u);
  let pv = wide128_round(wide_mul128(nv, r), 42u);
  if (!wide128_fits(pu) || !wide128_fits(pv)) {
    return false;
  }
  let half = Wide(32768u, 0u);
  let u = wide_sub(pu.xy, half);
  let v = wide_sub(pv.xy, half);
  if (!resample_within(u) || !resample_within(v)) {
    return false;
  }
  (*point).u = bitcast<i32>(u.x);
  (*point).v = bitcast<i32>(v.x);
  (*point).du_dx = resample_derivative(map.a, pu.xy, map.g, map.shift, r);
  (*point).du_dy = resample_derivative(map.b, pu.xy, map.h, map.shift, r);
  (*point).dv_dx = resample_derivative(map.d, pv.xy, map.g, map.shift, r);
  (*point).dv_dy = resample_derivative(map.e, pv.xy, map.h, map.shift, r);
  (*point).extent = vec2<u32>(
    resample_capped(wide_add(wide_abs((*point).du_dx), wide_abs((*point).du_dy))),
    resample_capped(wide_add(wide_abs((*point).dv_dx), wide_abs((*point).dv_dy))),
  );
  return true;
}

// The part of a subsample's move its row's offset `oy` gives, unrounded:
// b·oy and e·oy (Q.20), or a homography's du/dy·oy and dv/dy·oy (Q.16).
// Taken once a row, as the row's subsamples all share it.
fn resample_row_move(map: ResampleMap, point: ResamplePoint, oy: i32) -> array<Wide, 2> {
  if (resample_affine(map)) {
    return array<Wide, 2>(wide_mul_i32(map.b, oy), wide_mul_i32(map.e, oy));
  }
  return array<Wide, 2>(wide_mul(point.du_dy, wide(oy)), wide_mul(point.dv_dy, wide(oy)));
}

// Where one subsample lands, as ResamplePoint's u and v: the centre moved
// by the map's linear part — a homography's Jacobian at the pixel centre
// standing in for it — at offset `ox` in a row whose move is `row`. False
// where it lands outside.
fn resample_moved(
  map: ResampleMap,
  point: ResamplePoint,
  ox: i32,
  row: array<Wide, 2>,
  at: ptr<function, vec2<i32>>,
) -> bool {
  var du: Wide;
  var dv: Wide;
  if (resample_affine(map)) {
    du = wide_round(wide_add(wide_mul_i32(map.a, ox), row[0]), 20u);
    dv = wide_round(wide_add(wide_mul_i32(map.d, ox), row[1]), 20u);
  } else {
    du = wide_round(wide_add(wide_mul(point.du_dx, wide(ox)), row[0]), 16u);
    dv = wide_round(wide_add(wide_mul(point.dv_dx, wide(ox)), row[1]), 16u);
  }
  let su = wide_add(wide(point.u), du);
  let sv = wide_add(wide(point.v), dv);
  if (!resample_within(su) || !resample_within(sv)) {
    return false;
  }
  *at = vec2<i32>(bitcast<i32>(su.x), bitcast<i32>(sv.x));
  return true;
}
