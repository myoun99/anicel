// The blend family's integer arithmetic (gpu-canonical-store ⑥): what a
// dab piles, what a stamp lands, how a stroke and a row composite. Every
// kernel that blends prepends this file (`BLEND_WGSL`) — one formula, so a
// stroke shown and the same stroke landed cannot differ.
//
// Integer ops only, and every intermediate inside u32: WGSL core has no
// 64-bit integer — wgpu's SHADER_INT64 is a feature a device may lack —
// and when this was decided DX12 ran FXC, which had none at all
// (gpu-engine-feasibility ③; DXC since its Q4). Floats may be fused or
// reassociated per backend (gpu-engine-skeleton), so none is used.
//
// A channel and an alpha are on the 16-bit scale, 0..=65535 meaning 0..=1:
// a byte c is c·257. Colour is straight, never premultiplied (1a ①).
//
// Needs shared/isqrt.wgsl before it.

const W_ONE: u32 = 65535u;
// A channel at or under this is "at most half" — the formulas' cs <= 0.5.
// For a channel a byte gave, c·257 <= 32767 is exactly c <= 127.
const W_HALF: u32 = 32767u;

// Mode ids: the app's stroke table (brush_stroke_blend.dart's
// `strokeBlendModeNativeId` — the C stroke kernel's ids, which outlived
// it), the one the app's layer blend maps onto, and
// normal beside it — srcOver had no id there because it never reached
// the table.
const BLEND_BEHIND: u32 = 0u;
const BLEND_ADD: u32 = 1u;
const BLEND_DARKEN: u32 = 2u;
const BLEND_MULTIPLY: u32 = 3u;
const BLEND_COLOR_BURN: u32 = 4u;
const BLEND_LIGHTEN: u32 = 5u;
const BLEND_SCREEN: u32 = 6u;
const BLEND_COLOR_DODGE: u32 = 7u;
const BLEND_OVERLAY: u32 = 8u;
const BLEND_SOFT_LIGHT: u32 = 9u;
const BLEND_HARD_LIGHT: u32 = 10u;
const BLEND_DIFFERENCE: u32 = 11u;
const BLEND_EXCLUSION: u32 = 12u;
const BLEND_LINEAR_BURN: u32 = 13u;
const BLEND_SUBTRACT: u32 = 14u;
const BLEND_VIVID_LIGHT: u32 = 15u;
const BLEND_LINEAR_LIGHT: u32 = 16u;
const BLEND_PIN_LIGHT: u32 = 17u;
const BLEND_HARD_MIX: u32 = 18u;
const BLEND_DIVIDE: u32 = 19u;
const BLEND_DARKER_COLOR: u32 = 20u;
const BLEND_LIGHTER_COLOR: u32 = 21u;
const BLEND_HUE: u32 = 22u;
const BLEND_SATURATION: u32 = 23u;
const BLEND_CHROMA: u32 = 24u;
const BLEND_LUMINOSITY: u32 = 25u;
const BLEND_GLOW_DODGE: u32 = 26u;
const BLEND_GLOW_ADD: u32 = 27u;
const BLEND_NORMAL: u32 = 28u;
// The eraser, which the C engine's table never had — a stroke lands by it
// (compositeStrokePixelsOntoBitmapSurface) — laid by blend_erase, not
// blend_composite.
const BLEND_ERASE: u32 = 29u;
// Plus, which no table of the app's has: Flutter's BlendMode.plus, the
// executor's own — a crossfade adds its second pass onto its first by it
// (composite_effect_paint.dart, resolveAdjustmentScopePass) — laid by
// blend_plus, not blend_composite.
const BLEND_PLUS: u32 = 30u;

// round(a·b / 65535), for a, b <= 65535. With t = a·b + 32768,
// (t + (t >> 16)) >> 16 is that rounding exactly; t + (t >> 16) is at most
// 4,294,934,527 (11-05: every a against fifteen b and three million random
// pairs, none off).
fn blend_mul(a: u32, b: u32) -> u32 {
  let t = a * b + 32768u;
  return (t + (t >> 16u)) >> 16u;
}

// An opacity under a coverage byte — a selection's at a pixel, 255 where
// none covers it: R28's mul255(m, o) on the 16-bit scale, 255 leaving the
// opacity as it is. ⛔ONE COVER: the executor's rows take it, and a blur's
// finish is to (브러시/렌더링 · 캔버스 베이스, gpu-canonical-store 11-06).
fn blend_cover(opacity: u32, byte: u32) -> u32 {
  return blend_mul(opacity, byte * 257u);
}

// round(n·65535 / d) — the ratio n/d as a channel — for n <= d, d > 0.
// n·65535 + d/2 is at most 4,294,868,992.
fn blend_div(n: u32, d: u32) -> u32 {
  return (n * W_ONE + d / 2u) / d;
}

// A channel's byte: round(w / 257). No w is a tie, so a byte widened comes
// back as itself.
fn blend_to8(w: u32) -> u32 {
  return (w + 128u) / 257u;
}

// round(√(x/65535)) as a channel, x <= 65535: round(√(x·65535)), and
// x·65535 <= 65535² stays in u32.
fn blend_sqrt(x: u32) -> u32 {
  return isqrt_round(x * W_ONE);
}

fn blend_burn(cs: u32, cd: u32) -> u32 {
  if (cd >= W_ONE) {
    return W_ONE;
  }
  if (cs == 0u) {
    return 0u;
  }
  let lack = W_ONE - cd;
  if (lack >= cs) {
    return 0u;
  }
  return W_ONE - blend_div(lack, cs);
}

fn blend_dodge(cs: u32, cd: u32) -> u32 {
  if (cd == 0u) {
    return 0u;
  }
  if (cs >= W_ONE) {
    return W_ONE;
  }
  let room = W_ONE - cs;
  if (cd >= room) {
    return W_ONE;
  }
  return blend_div(cd, room);
}

fn blend_hard_light(cs: u32, cd: u32) -> u32 {
  if (cs <= W_HALF) {
    return blend_mul(2u * cs, cd);
  }
  let raised = 2u * cs - W_ONE;
  return raised + cd - blend_mul(raised, cd);
}

fn blend_soft_light(cs: u32, cd: u32) -> u32 {
  if (cs <= W_HALF) {
    return cd - blend_mul(blend_mul(W_ONE - 2u * cs, cd), W_ONE - cd);
  }
  // ((16x - 12)x + 4)x as 16x³ - 12x² + 4x, each power one blend_mul: the
  // nested form's first product overflows u32. Never under cd (11-05, every
  // cd checked in both branches), so d - cd needs no sign.
  var d: u32;
  if (cd <= 16383u) {
    let square = blend_mul(cd, cd);
    let cube = blend_mul(square, cd);
    d = 16u * cube + 4u * cd - 12u * square;
  } else {
    d = blend_sqrt(cd);
  }
  return cd + blend_mul(2u * cs - W_ONE, d - cd);
}

// B(cs, cd) of the separable modes (`blendSeparableChannel`'s table). A
// glow reads its source already times its alpha (blend_composite).
fn blend_channel(mode: u32, cs: u32, cd: u32) -> u32 {
  switch (mode) {
    case BLEND_DARKEN: {
      return min(cs, cd);
    }
    case BLEND_MULTIPLY: {
      return blend_mul(cs, cd);
    }
    case BLEND_COLOR_BURN: {
      return blend_burn(cs, cd);
    }
    case BLEND_LIGHTEN: {
      return max(cs, cd);
    }
    case BLEND_SCREEN: {
      return cs + cd - blend_mul(cs, cd);
    }
    case BLEND_ADD, BLEND_GLOW_ADD: {
      return min(cs + cd, W_ONE);
    }
    case BLEND_COLOR_DODGE, BLEND_GLOW_DODGE: {
      return blend_dodge(cs, cd);
    }
    case BLEND_OVERLAY: {
      return blend_hard_light(cd, cs);
    }
    case BLEND_SOFT_LIGHT: {
      return blend_soft_light(cs, cd);
    }
    case BLEND_HARD_LIGHT: {
      return blend_hard_light(cs, cd);
    }
    case BLEND_DIFFERENCE: {
      return max(cs, cd) - min(cs, cd);
    }
    case BLEND_LINEAR_BURN: {
      return select(0u, cs + cd - W_ONE, cs + cd > W_ONE);
    }
    case BLEND_SUBTRACT: {
      return select(0u, cd - cs, cd > cs);
    }
    case BLEND_VIVID_LIGHT: {
      if (cs <= W_HALF) {
        return blend_burn(2u * cs, cd);
      }
      return blend_dodge(2u * cs - W_ONE, cd);
    }
    case BLEND_LINEAR_LIGHT: {
      let sum = i32(cd) + 2 * i32(cs) - i32(W_ONE);
      return u32(clamp(sum, 0, i32(W_ONE)));
    }
    case BLEND_PIN_LIGHT: {
      if (cs <= W_HALF) {
        return min(cd, 2u * cs);
      }
      return max(cd, 2u * cs - W_ONE);
    }
    case BLEND_HARD_MIX: {
      // A byte pair summing to 255 widens to exactly 65535.
      return select(0u, W_ONE, cs + cd >= W_ONE);
    }
    case BLEND_DIVIDE: {
      if (cd == 0u) {
        return 0u;
      }
      if (cs == 0u || cd >= cs) {
        return W_ONE;
      }
      return blend_div(cd, cs);
    }
    case BLEND_NORMAL: {
      return cs;
    }
    default: {
      // BLEND_EXCLUSION. blend_mul(a, b) <= min(a, b), so this is >= 0.
      return cs + cd - 2u * blend_mul(cs, cd);
    }
  }
}

// ---- The six that mix the three channels ----
// W3C Compositing Level 1's Lum, ClipColor, SetLum, Sat, SetSat, and
// Photoshop's darker / lighter colour. ↩️The app's CPU mirror of the six
// (`_ChannelMix`, brush_stroke_blend.dart) went 2026-11-14.

// Lum with the weights 0.3 / 0.59 / 0.11 as 19661 / 38666 / 7209 — they sum
// to 65536, so Lum(c + d) is Lum(c) + d for any whole d, exactly.
fn blend_lum(c: vec3<u32>) -> u32 {
  return (19661u * c.x + 38666u * c.y + 7209u * c.z + 32768u) >> 16u;
}

fn blend_sat(c: vec3<u32>) -> u32 {
  return max(max(c.x, c.y), c.z) - min(min(c.x, c.y), c.z);
}

// Every channel (c - min)·s / (max - min), the way Skia writes SetSat: no
// ranking of the three, ties included.
fn blend_set_sat(c: vec3<u32>, s: u32) -> vec3<u32> {
  let low = min(min(c.x, c.y), c.z);
  let spread = max(max(c.x, c.y), c.z) - low;
  if (spread == 0u) {
    return vec3<u32>(0u);
  }
  let half = spread / 2u;
  return vec3<u32>(
    ((c.x - low) * s + half) / spread,
    ((c.y - low) * s + half) / spread,
    ((c.z - low) * s + half) / spread,
  );
}

// `start` moved toward `to` by k/n of the way: start + (to - start)·k/n,
// rounded on magnitudes — half away from zero, and with n = 65535, odd, no
// half at all. |to - start| and k are at most 65535, so the product and its
// rounding fit u32. ⛔ONE MOVE: ClipColor's toward the luminosity and a
// blur dab's toward its blur each spelled it, and the blur's finish came as
// a third (11-06, rule of three).
fn blend_toward(start: i32, to: i32, k: u32, n: u32) -> i32 {
  let offset = to - start;
  let moved = i32((u32(abs(offset)) * k + n / 2u) / n);
  return start + select(moved, -moved, offset < 0);
}

// A pixel on the 16-bit scale moved toward `to` by `share` / 65535, every
// channel by the same share.
fn blend_toward4(start: vec4<u32>, to: vec4<u32>, share: u32) -> vec4<u32> {
  return vec4<u32>(
    u32(blend_toward(i32(start.x), i32(to.x), share, W_ONE)),
    u32(blend_toward(i32(start.y), i32(to.y), share, W_ONE)),
    u32(blend_toward(i32(start.z), i32(to.z), share, W_ONE)),
    u32(blend_toward(i32(start.w), i32(to.w), share, W_ONE)),
  );
}

// SetLum(c, l) with its ClipColor. The luminosity after the shift is l
// itself (blend_lum's weights sum to 65536), so it is not measured again
// on channels that may lie outside the scale.
fn blend_set_lum(c: vec3<u32>, l: u32) -> vec3<u32> {
  let shift = i32(l) - i32(blend_lum(c));
  var v = vec3<i32>(c) + vec3<i32>(shift);
  let lum = i32(l);
  let low = min(min(v.x, v.y), v.z);
  let high = max(max(v.x, v.y), v.z);
  if (low < 0 && lum - low != 0) {
    let n = u32(lum - low);
    v = vec3<i32>(
      blend_toward(lum, v.x, l, n),
      blend_toward(lum, v.y, l, n),
      blend_toward(lum, v.z, l, n),
    );
  }
  if (high > i32(W_ONE) && high - lum != 0) {
    let n = u32(high - lum);
    let k = W_ONE - l;
    v = vec3<i32>(
      blend_toward(lum, v.x, k, n),
      blend_toward(lum, v.y, k, n),
      blend_toward(lum, v.z, k, n),
    );
  }
  return vec3<u32>(clamp(v, vec3<i32>(0), vec3<i32>(i32(W_ONE))));
}

fn blend_triple(mode: u32, cs: vec3<u32>, cd: vec3<u32>) -> vec3<u32> {
  switch (mode) {
    case BLEND_DARKER_COLOR: {
      // A tie keeps what is there.
      return select(cd, cs, cs.x + cs.y + cs.z < cd.x + cd.y + cd.z);
    }
    case BLEND_LIGHTER_COLOR: {
      return select(cd, cs, cs.x + cs.y + cs.z > cd.x + cd.y + cd.z);
    }
    case BLEND_HUE: {
      return blend_set_lum(blend_set_sat(cs, blend_sat(cd)), blend_lum(cd));
    }
    case BLEND_SATURATION: {
      return blend_set_lum(blend_set_sat(cd, blend_sat(cs)), blend_lum(cd));
    }
    case BLEND_CHROMA: {
      return blend_set_lum(cs, blend_lum(cd));
    }
    default: {
      // BLEND_LUMINOSITY.
      return blend_set_lum(cd, blend_lum(cs));
    }
  }
}

fn blend_is_triple(mode: u32) -> bool {
  return mode >= BLEND_DARKER_COLOR && mode <= BLEND_LUMINOSITY;
}

fn blend_glows(mode: u32) -> bool {
  return mode == BLEND_GLOW_DODGE || mode == BLEND_GLOW_ADD;
}

// What a pixel that ends with no alpha holds: nothing, its colour too.
fn blend_settled(colour: vec3<u32>, alpha: u32) -> vec4<u32> {
  return select(vec4<u32>(colour, alpha), vec4<u32>(0u), alpha == 0u);
}

// 🔬Whether blend_over_alpha takes its quotient through the float unit
// (blend_quotient) — the composite's variant 6 alone (composite.wgsl's
// VARIANT_FLOAT_DIVISION; card a-transform-drag-over-folder-rows-draws-a-
// frame-in-a-third-of-a-second, 2026-12-09): the blend was two thirds of a
// row's work on a Surface's Arc 140V and a third on an RTX 4080, and a GPU
// with no integer divider writes each u32 division out in tens of steps.
// The quotient is the same either way (blend_quotient has why), so a
// picture made under it is the picture — what it changes is the time.
override blend_divides_by_float: bool = false;

// One division over the alpha out, rounded once: the colour is the weights'
// sum over their total, and the weights sum to that total exactly — so
// three equal colours give that colour back, whatever the alphas.
fn blend_over_alpha(numerator: u32, alpha: u32) -> u32 {
  let rounded = numerator + alpha / 2u;
  if (blend_divides_by_float) {
    return min(blend_quotient(rounded, alpha), W_ONE);
  }
  return min(rounded / alpha, W_ONE);
}

// floor(n / d) for d > 0, the float's quotient put right by the remainder.
// ⚠️The float is a guess and never the answer — this file's integer law
// (its head) holds: whatever a backend fuses or rounds, an f32 n is within
// n·2⁻²⁴ of n and a division within a few ulps, so below 2²² the guess is
// at most one off, and the remainder — exact, wrapping u32 — says which
// way. Above it the guess is far past W_ONE, where the caller's min puts
// W_ONE whatever the last step.
fn blend_quotient(n: u32, d: u32) -> u32 {
  var q = u32(f32(n) / f32(d));
  let rest = bitcast<i32>(n - q * d);
  if (rest < 0i) {
    q -= 1u;
  } else if (u32(rest) >= d) {
    q += 1u;
  }
  return q;
}

// The alpha out of a_s laid over a_d: as + ad(1-as) — every composite's,
// behind's with the two the other way, and what a second tip's dab piles
// its plane by (dab.wgsl).
fn blend_alpha_over(a_s: u32, a_d: u32) -> u32 {
  return a_s + blend_mul(a_d, W_ONE - a_s);
}

// src over dst in `mode` — the W3C composite on straight alpha:
// (as(1-ad)·cs + ad(1-as)·cd + as·ad·B) / ao, ao = as + ad(1-as). The
// third weight is taken as as - as(1-ad), so the three sum to ao with no
// rounding between them: a dab over its own colour, or over nothing, lands
// its own colour exactly (ABI 40's rule, here by the formula and not by a
// shortcut beside it). ↩️The Dart reference took that shortcut
// (`strokeSourceOverAt`: the three divisions it skipped were most of what
// the 16-bit plane cost a soft size-100 stroke, 9.6 → 24.1 ms, 2026-10-01)
// till it went on 2026-11-14 with the commit off the engine's grid. Normal
// is the mode whose B is cs. src's alpha carries its opacity already.
fn blend_composite(mode: u32, src: vec4<u32>, dst: vec4<u32>) -> vec4<u32> {
  let a_s = src.w;
  let a_d = dst.w;
  if (mode == BLEND_BEHIND) {
    // dst over src: the destination's own weight is ad, the source's the
    // rest of the alpha out.
    let a_o = blend_alpha_over(a_d, a_s);
    if (a_o == 0u) {
      return vec4<u32>(0u);
    }
    let rest = a_o - a_d;
    return vec4<u32>(
      blend_over_alpha(a_d * dst.x + rest * src.x, a_o),
      blend_over_alpha(a_d * dst.y + rest * src.y, a_o),
      blend_over_alpha(a_d * dst.z + rest * src.z, a_o),
      a_o,
    );
  }
  let a_o = blend_alpha_over(a_s, a_d);
  let under = a_o - a_s;
  if (a_o == 0u) {
    return vec4<u32>(0u);
  }
  let own = blend_mul(a_s, W_ONE - a_d);
  let both = a_s - own;
  let cs = src.xyz;
  let cd = dst.xyz;
  var b: vec3<u32>;
  if (blend_is_triple(mode)) {
    b = blend_triple(mode, cs, cd);
  } else {
    // Clip Studio's 発光: B read with the source times its alpha, and not
    // mixed by the alpha after (SeparableBlendMode.glows).
    var read = cs;
    if (blend_glows(mode)) {
      read = vec3<u32>(blend_mul(cs.x, a_s), blend_mul(cs.y, a_s), blend_mul(cs.z, a_s));
    }
    b = vec3<u32>(
      blend_channel(mode, read.x, cd.x),
      blend_channel(mode, read.y, cd.y),
      blend_channel(mode, read.z, cd.z),
    );
  }
  if (blend_glows(mode)) {
    return vec4<u32>(
      blend_over_alpha(own * cs.x + a_d * b.x, a_o),
      blend_over_alpha(own * cs.y + a_d * b.y, a_o),
      blend_over_alpha(own * cs.z + a_d * b.z, a_o),
      a_o,
    );
  }
  return vec4<u32>(
    blend_over_alpha(own * cs.x + under * cd.x + both * b.x, a_o),
    blend_over_alpha(own * cs.y + under * cd.y + both * b.y, a_o),
    blend_over_alpha(own * cs.z + under * cd.z + both * b.z, a_o),
    a_o,
  );
}

// A channel of the four modes that After Effects' effects blend by what there
// is of a colour — premultiplied, out of `a_o` — where every other mode is
// blended straight and mixed by the alphas after: an add's sum, held to all
// there is, a difference's, a dodge's quotient, and a burn's, which is a
// dodge's of what each lacks.
fn blend_of_what_there_is(mode: u32, s: u32, d: u32, a_s: u32, a_d: u32, a_o: u32) -> u32 {
  switch (mode) {
    case BLEND_ADD: {
      return min(s + d, a_o);
    }
    case BLEND_DIFFERENCE: {
      return max(s, d) - min(s, d);
    }
    case BLEND_COLOR_DODGE: {
      return min(blend_dodge(s, d), a_o);
    }
    default: {
      // BLEND_COLOR_BURN. A product rounded is no more than its alpha.
      return a_o - min(blend_dodge(a_s - s, a_d - d), a_o);
    }
  }
}

// src over dst as an After Effects effect lays what it makes by a Blending
// Mode and an Opacity of its own (🔬AE 2027, 2026-12-26, every mode over
// eight colours at every alpha, card
// a-pattern-laid-by-a-blend-stays-within-the-drawing: to 2 of 255). Over what
// is all there it is a row's own composite but for four that blend what there
// is of a colour (blend_of_what_there_is): 204 at 60 % added to 201 is 255,
// where mixed after it is 233. Over what is half clear the four that mix the
// channels find dst laid over src's own colour, so that a grey takes the
// source's hue.
fn blend_by_an_effect(mode: u32, src: vec4<u32>, dst: vec4<u32>) -> vec4<u32> {
  if (blend_is_triple(mode)) {
    let there = blend_composite(BLEND_BEHIND, src, dst);
    // None of either is black, and none of that is black still.
    return vec4<u32>(blend_composite(mode, src, vec4<u32>(there.xyz, W_ONE)).xyz, there.w);
  }
  let a_o = blend_alpha_over(src.w, dst.w);
  let own = (mode == BLEND_ADD) | (mode == BLEND_DIFFERENCE) | (mode == BLEND_COLOR_DODGE) | (mode == BLEND_COLOR_BURN);
  if (!own | (a_o == 0u)) {
    return blend_composite(mode, src, dst);
  }
  var made = vec3<u32>(0u);
  for (var channel = 0; channel < 3; channel = channel + 1) {
    let s = blend_mul(src[channel], src.w);
    let d = blend_mul(dst[channel], dst.w);
    let held = blend_of_what_there_is(mode, s, d, src.w, dst.w, a_o);
    made[channel] = blend_over_alpha(held * W_ONE, a_o);
  }
  return vec4<u32>(made, a_o);
}

// An eraser of alpha a_s on dst: the alpha falls by it, the colour stays —
// and a pixel left with no alpha holds no colour (blend_settled).
fn blend_erase(a_s: u32, dst: vec4<u32>) -> vec4<u32> {
  return blend_settled(dst.xyz, blend_mul(dst.w, W_ONE - a_s));
}

// src plus dst — Porter-Duff plus: the premultiplied colours summed over the
// alphas summed, each sum held at one. Where the alphas sum to one at most,
// as a crossfade's two passes always do, it is one division over the alpha
// out, so two equal colours give that colour back whatever the alphas; past
// one the alpha out is whole, so a colour is its premultiplied sum, held.
// as + ad <= 65535 keeps as·cs + ad·cd + ao/2 inside u32.
fn blend_plus(src: vec4<u32>, dst: vec4<u32>) -> vec4<u32> {
  let a_o = src.w + dst.w;
  // Without it nothing plus nothing still comes out nothing — WGSL's x / 0
  // is x, and x is 0 there — so no test tells it gone (mutant p02, 11-07);
  // kept so the case does not rest on that rule.
  if (a_o == 0u) {
    return vec4<u32>(0u);
  }
  if (a_o <= W_ONE) {
    return vec4<u32>(
      blend_over_alpha(src.w * src.x + dst.w * dst.x, a_o),
      blend_over_alpha(src.w * src.y + dst.w * dst.y, a_o),
      blend_over_alpha(src.w * src.z + dst.w * dst.z, a_o),
      a_o,
    );
  }
  return vec4<u32>(
    min(blend_mul(src.w, src.x) + blend_mul(dst.w, dst.x), W_ONE),
    min(blend_mul(src.w, src.y) + blend_mul(dst.w, dst.y), W_ONE),
    min(blend_mul(src.w, src.z) + blend_mul(dst.w, dst.z), W_ONE),
    W_ONE,
  );
}

// src laid on dst by dst's alpha — `srcATop`, what a clipping group lays
// its clipped rows on its base with (I-92, drawClipAsImage): the alpha out
// is the base's, and the colour src at its alpha over the base's. The two
// weights are taken as under and ab - under, so they sum to ab exactly, as
// blend_composite's three sum to ao.
fn blend_atop(src: vec4<u32>, dst: vec4<u32>) -> vec4<u32> {
  let a_b = dst.w;
  if (a_b == 0u) {
    return vec4<u32>(0u);
  }
  let under = blend_mul(a_b, W_ONE - src.w);
  let both = a_b - under;
  return vec4<u32>(
    blend_over_alpha(both * src.x + under * dst.x, a_b),
    blend_over_alpha(both * src.y + under * dst.y, a_b),
    blend_over_alpha(both * src.z + under * dst.z, a_b),
    a_b,
  );
}

// A stored pixel — straight RGBA8, red in the low byte (1a ①) — on the
// 16-bit scale.
fn blend_unpack8(texel: u32) -> vec4<u32> {
  return vec4<u32>(
    texel & 0xffu,
    (texel >> 8u) & 0xffu,
    (texel >> 16u) & 0xffu,
    texel >> 24u,
  ) * 257u;
}

// A pixel on the 16-bit scale as two words — red and green, blue and
// alpha, the low half first — as the planes between passes hold it, and
// back: the composite's work, a stroke's planes, a blur's.
fn blend_unpack16(pair: vec2<u32>) -> vec4<u32> {
  return vec4<u32>(pair.x & 0xffffu, pair.x >> 16u, pair.y & 0xffffu, pair.y >> 16u);
}

fn blend_pack16(pixel: vec4<u32>) -> vec2<u32> {
  return vec2<u32>(pixel.x | (pixel.y << 16u), pixel.z | (pixel.w << 16u));
}

// A pixel on the 16-bit scale as it is stored, each channel rounded once
// (blend_to8); one whose alpha rounds to no byte holds no colour either
// (blend_settled), so a stored pixel never keeps a colour no one sees.
// Why (2026-10-25): a round tip's square reaches half a pixel past its
// rim, and what a dab lays there rounds to an alpha of 0 while its
// channels stand — the premultiplied copies downstream drop such a colour
// where a straight composite keeps it, so one stroke landed as two
// artworks (measured). The plane keeps its colour: the dabs that pile on
// read it there.
fn blend_pack8(pixel: vec4<u32>) -> u32 {
  let a = blend_to8(pixel.w);
  if (a == 0u) {
    return 0u;
  }
  return blend_to8(pixel.x) | (blend_to8(pixel.y) << 8u) | (blend_to8(pixel.z) << 16u)
    | (a << 24u);
}

// A stored pixel premultiplied on the 16-bit scale, as every blur reads one
// (effects/blur/held.wgsl, the blur brush's picture — kernels/dab/
// blur_cel.wgsl): round(c·a·257 / 255), which is
// blend_mul(c·257, a·257) exactly. So a transparent pixel carries no colour
// into its neighbours.
fn blend_unpack8_premultiplied(texel: u32) -> vec4<u32> {
  let pixel = blend_unpack8(texel);
  return vec4<u32>(
    blend_mul(pixel.x, pixel.w),
    blend_mul(pixel.y, pixel.w),
    blend_mul(pixel.z, pixel.w),
    pixel.w,
  );
}

// A premultiplied pixel as every blur stores one — as the blur brush's
// picture lands on the cel: its alpha rounded to a byte, each
// channel over that alpha rounded once, and nothing where the alpha rounds
// to none. (Its (2a + 257) / 514 is blend_to8's (a + 128) / 257, and its
// (510c + a) / 2a is blend_over_alpha's (255c + ⌊a/2⌋) / a: for an odd a
// they part only where a(2k − 1) = 510c, odd against even.)
fn blend_pack8_premultiplied(pixel: vec4<u32>) -> u32 {
  let alpha = blend_to8(pixel.w);
  if (alpha == 0u) {
    return 0u;
  }
  return blend_over_alpha(pixel.x * 255u, pixel.w)
    | (blend_over_alpha(pixel.y * 255u, pixel.w) << 8u)
    | (blend_over_alpha(pixel.z * 255u, pixel.w) << 16u)
    | (alpha << 24u);
}

// A row or a buffer laid on the one under it at `opacity` under the
// coverage byte `cover` (blend_cover), in `mode` — an eraser's taking its
// alpha off what is under it, as a stroke of the eraser lands on its cel,
// and a plus adding itself to it, as a crossfade's second pass does. The
// composite lays its rows by it, and an export a frame's pictures
// (export/lay.wgsl): one law for a picture laid at a strength.
fn blend_laid(mode: u32, opacity: u32, cover: u32, src: vec4<u32>, dst: vec4<u32>) -> vec4<u32> {
  let alpha = blend_mul(src.w, blend_cover(opacity, cover));
  if (mode == BLEND_ERASE) {
    return blend_erase(alpha, dst);
  }
  if (mode == BLEND_PLUS) {
    return blend_plus(vec4<u32>(src.xyz, alpha), dst);
  }
  return blend_composite(mode, vec4<u32>(src.xyz, alpha), dst);
}
