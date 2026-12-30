// A float's sums and builtins, each the same on every device. The probe's
// pass puts every float operation of a kernel through these
// (same_floats_probe.rs); a `same_raw_` function is left as it is written,
// the others go through the pass themselves — a `same_light_` one by the
// barrier alone, its numbers being of a size where nothing is flushed that
// shows and nothing overflows.
//
// A value held is never below 2^-125, never past the largest there is, and
// zero has no sign: what a device flushes, saturates or signs its own way is
// not there to be told apart.

@group(0) @binding(2) var<uniform> same_told: SameTold;

struct SameTold {
  // Zero, which no compiler can know.
  zero: vec4<u32>,
  knobs: array<vec4<f32>, 2>,
}

fn same_raw_hold1(x: f32) -> f32 {
  let bits = bitcast<u32>(x) ^ same_told.zero.x;
  let size = bits & 0x7fffffffu;
  let kept = select(bits, 0u, size < 0x01000000u);
  return bitcast<f32>(select(kept, (bits & 0x80000000u) | 0x7f7fffffu, size >= 0x7f800000u));
}

fn same_raw_hold2(x: vec2<f32>) -> vec2<f32> {
  let bits = bitcast<vec2<u32>>(x) ^ same_told.zero.xx;
  let size = bits & vec2<u32>(0x7fffffffu);
  let kept = select(bits, vec2<u32>(0u), size < vec2<u32>(0x01000000u));
  return bitcast<vec2<f32>>(select(kept, (bits & vec2<u32>(0x80000000u)) | vec2<u32>(0x7f7fffffu), size >= vec2<u32>(0x7f800000u)));
}

fn same_raw_hold3(x: vec3<f32>) -> vec3<f32> {
  let bits = bitcast<vec3<u32>>(x) ^ same_told.zero.xxx;
  let size = bits & vec3<u32>(0x7fffffffu);
  let kept = select(bits, vec3<u32>(0u), size < vec3<u32>(0x01000000u));
  return bitcast<vec3<f32>>(select(kept, (bits & vec3<u32>(0x80000000u)) | vec3<u32>(0x7f7fffffu), size >= vec3<u32>(0x7f800000u)));
}

fn same_raw_hold4(x: vec4<f32>) -> vec4<f32> {
  let bits = bitcast<vec4<u32>>(x) ^ same_told.zero.xxxx;
  let size = bits & vec4<u32>(0x7fffffffu);
  let kept = select(bits, vec4<u32>(0u), size < vec4<u32>(0x01000000u));
  return bitcast<vec4<f32>>(select(kept, (bits & vec4<u32>(0x80000000u)) | vec4<u32>(0x7f7fffffu), size >= vec4<u32>(0x7f800000u)));
}

// The barrier alone: nothing is fused over it, and what is tiny, past the
// largest or signed zero is the device's still.
fn same_raw_light1(x: f32) -> f32 { return bitcast<f32>(bitcast<u32>(x) ^ same_told.zero.x); }
fn same_raw_light2(x: vec2<f32>) -> vec2<f32> { return bitcast<vec2<f32>>(bitcast<vec2<u32>>(x) ^ same_told.zero.xx); }
fn same_raw_light3(x: vec3<f32>) -> vec3<f32> { return bitcast<vec3<f32>>(bitcast<vec3<u32>>(x) ^ same_told.zero.xxx); }
fn same_raw_light4(x: vec4<f32>) -> vec4<f32> { return bitcast<vec4<f32>>(bitcast<vec4<u32>>(x) ^ same_told.zero.xxxx); }

// `m` over 2^26, times 2^(e - 127), to the nearest float, a tie to the even
// one; its last bit says whether anything was past it.
fn same_raw_put(sign: u32, m: u32, e: i32) -> f32 {
  if (m == 0u) {
    return 0.0;
  }
  let lead = countLeadingZeros(m);
  var at = e + 5 - i32(lead);
  var wide = m << (max(lead, 5u) - 5u);
  if (lead < 5u) {
    let down = 5u - lead;
    wide = (m >> down) | select(0u, 1u, (m & ((1u << down) - 1u)) != 0u);
  }
  let low = wide & 7u;
  var kept = wide >> 3u;
  kept = kept + select(0u, 1u, low > 4u || (low == 4u && (kept & 1u) == 1u));
  if (kept == 0x1000000u) {
    kept = 0x800000u;
    at = at + 1;
  }
  if (at < 2) {
    return 0.0;
  }
  if (at > 254) {
    return bitcast<f32>(sign | 0x7f7fffffu);
  }
  return bitcast<f32>(sign | (u32(at) << 23u) | (kept & 0x7fffffu));
}

fn same_raw_add(a: f32, b: f32) -> f32 {
  let x = bitcast<u32>(a);
  let y = bitcast<u32>(b);
  let turned = (x & 0x7fffffffu) < (y & 0x7fffffffu);
  let big = select(x, y, turned);
  let small = select(y, x, turned);
  if ((small & 0x7fffffffu) == 0u) {
    return bitcast<f32>(big);
  }
  let e = (big >> 23u) & 255u;
  let apart = min(e - ((small >> 23u) & 255u), 31u);
  let most = ((big & 0x7fffffu) | 0x800000u) << 3u;
  let least = ((small & 0x7fffffu) | 0x800000u) << 3u;
  let moved = (least >> apart) | select(0u, 1u, (least & ((1u << apart) - 1u)) != 0u);
  let m = select(most + moved, most - moved, ((big ^ small) >> 31u) == 1u);
  return same_raw_put(big & 0x80000000u, m, i32(e));
}

fn same_raw_sub(a: f32, b: f32) -> f32 {
  return same_raw_add(a, same_raw_neg(b));
}

fn same_raw_neg(a: f32) -> f32 {
  let x = bitcast<u32>(a);
  return bitcast<f32>(select(x ^ 0x80000000u, 0u, x == 0u));
}

fn same_raw_mul(a: f32, b: f32) -> f32 {
  let x = bitcast<u32>(a);
  let y = bitcast<u32>(b);
  if ((x & 0x7fffffffu) == 0u || (y & 0x7fffffffu) == 0u) {
    return 0.0;
  }
  let ma = (x & 0x7fffffu) | 0x800000u;
  let mb = (y & 0x7fffffu) | 0x800000u;
  let ah = ma >> 12u;
  let al = ma & 0xfffu;
  let bh = mb >> 12u;
  let bl = mb & 0xfffu;
  let middle = ah * bl + al * bh;
  let low = al * bl + ((middle & 0xfffu) << 12u);
  let high = ah * bh + (middle >> 12u) + (low >> 24u);
  let past = low & 0xffffffu;
  let m = (high << 4u) | (past >> 20u) | select(0u, 1u, (past & 0xfffffu) != 0u);
  return same_raw_put((x ^ y) & 0x80000000u, m, i32((x >> 23u) & 255u) + i32((y >> 23u) & 255u) - 127);
}

// The device's own quotient, a few of its last places out, put right by what
// is left over, in integers: the nearest float, whatever the device guessed.
fn same_raw_div(a: f32, b: f32) -> f32 {
  let x = bitcast<u32>(a);
  let y = bitcast<u32>(b);
  let sign = (x ^ y) & 0x80000000u;
  let ma = (x & 0x7fffffu) | 0x800000u;
  let mb = (y & 0x7fffffu) | 0x800000u;
  // So that the quotient is of 24 bits, whichever is the more.
  let less = select(0u, 1u, ma < mb);
  let guess = i32(f32(ma) / f32(mb) * f32(0x800000u << less));
  let over = bitcast<i32>((ma << (23u + less)) - bitcast<u32>(guess) * mb);
  let more = i32(round(f32(over) / f32(mb)));
  // Never half a one over: no quotient of two such is a tie.
  let left = 2 * (over - more * i32(mb));
  let q = guess + more + select(0, 1, left > i32(mb)) - select(0, 1, left < -i32(mb));
  let e = i32((x >> 23u) & 255u) - i32((y >> 23u) & 255u) + 126 - i32(less);
  let bits = (clamp(e, -250, 253) << 23u) + q;
  let none = (x & 0x7fffffffu) == 0u;
  let past = e > 253 || bits >= 0x7f800000 || (y & 0x7fffffffu) == 0u;
  let kept = select(sign | bitcast<u32>(bits), 0u, bits < 0x01000000);
  return bitcast<f32>(select(select(kept, sign | 0x7f7fffffu, past), 0u, none));
}

// As the quotient: the device's own root put right by what is left over.
fn same_raw_sqrt(a: f32) -> f32 {
  let x = bitcast<u32>(a);
  if (x == 0u || (x >> 31u) == 1u) {
    return 0.0;
  }
  let even = 1u - ((x >> 23u) & 1u);
  let m = ((x & 0x7fffffu) | 0x800000u) << even;
  let e = i32(x >> 23u) - i32(even);
  let guess = i32(sqrt(f32(m)) * 2896.3093);
  let over = bitcast<i32>((m << 23u) - bitcast<u32>(guess) * bitcast<u32>(guess));
  let more = i32(floor(f32(over) / f32(2 * guess)));
  var s = guess + more;
  var left = over - more * (2 * guess + more);
  if (left < 0) {
    s = s - 1;
    left = left + 2 * s + 1;
  }
  if (left > 2 * s) {
    left = left - (2 * s + 1);
    s = s + 1;
  }
  let up = select(0, 1, left > s);
  return bitcast<f32>((((e - 173) / 2 + 150) << 23u) + s - 0x800000 + up);
}

// One of so few bits that it is a float as it is.
fn same_raw_small(v: u32) -> f32 { return f32(v); }

// `x` times 2^k.
fn same_raw_scale(x: f32, k: i32) -> f32 {
  let bits = bitcast<u32>(x);
  let at = i32((bits >> 23u) & 255u) + clamp(k, -600, 600);
  if ((bits & 0x7fffffffu) == 0u || at < 2) {
    return 0.0;
  }
  if (at > 254) {
    return bitcast<f32>((bits & 0x80000000u) | 0x7f7fffffu);
  }
  return bitcast<f32>((bits & 0x807fffffu) | (u32(at) << 23u));
}

// A float in [0.7071, 1.4142) and the power of two it is of.
fn same_raw_part(x: f32) -> f32 {
  let bits = (bitcast<u32>(x) & 0x7fffffu) | 0x3f800000u;
  return bitcast<f32>(select(bits, bits - 0x800000u, bits > 0x3fb504f3u));
}

fn same_raw_power(x: f32) -> i32 {
  let bits = bitcast<u32>(x);
  let past = ((bits & 0x7fffffu) | 0x3f800000u) > 0x3fb504f3u;
  return i32((bits >> 23u) & 255u) - 127 + select(0, 1, past);
}

fn same_from_u32(v: u32) -> f32 {
  // Every whole number to 2^24 is a float.
  if (v <= 0x1000000u) {
    return same_raw_small(v);
  }
  return same_raw_small(v >> 16u) * 65536.0 + same_raw_small(v & 0xffffu);
}

fn same_from_i32(v: i32) -> f32 {
  let bits = bitcast<u32>(v);
  if (v < 0) {
    return -same_from_u32(0u - bits);
  }
  return same_from_u32(bits);
}

// The constants of the polynomials below: Moshier's Cephes, single
// precision (sinf, expf, exp2f).
fn same_light_wave(x: f32, ahead: u32) -> f32 {
  let turns = floor(x * 0.63661975 + 0.5);
  let near = ((x - turns * 1.5703125) - turns * 4.837512969970703e-4) - turns * 7.549789948768648e-8;
  let r = clamp(near, -1.0, 1.0);
  let quarter = (bitcast<u32>(i32(clamp(turns, -8388608.0, 8388608.0))) + ahead) & 3u;
  let z = r * r;
  let s = ((-1.9515295891e-4 * z + 8.3321608736e-3) * z - 1.6666654611e-1) * z * r + r;
  let c = ((2.443315711809948e-5 * z - 1.388731625493765e-3) * z + 4.166664568298827e-2) * z * z - 0.5 * z + 1.0;
  let w = select(s, c, (quarter & 1u) == 1u);
  return select(w, -w, quarter >= 2u);
}

fn same_sin(x: f32) -> f32 { return same_raw_hold1(same_light_wave(x, 0u)); }
fn same_cos(x: f32) -> f32 { return same_raw_hold1(same_light_wave(x, 1u)); }
fn same_tan(x: f32) -> f32 { return same_sin(x) / same_cos(x); }

fn same_light_exp2(x: f32) -> f32 {
  let k = floor(clamp(x, -300.0, 300.0) + 0.5);
  let f = clamp(x, -300.0, 300.0) - k;
  let p = ((((1.535336188319500e-4 * f + 1.339887440266574e-3) * f + 9.618437357674640e-3) * f
    + 5.550332471162809e-2) * f + 2.402264791363012e-1) * f + 6.931472028550421e-1;
  return same_raw_scale(p * f + 1.0, i32(k));
}

fn same_exp2(x: f32) -> f32 { return same_light_exp2(x); }
fn same_exp(x: f32) -> f32 { return same_light_exp(x); }

fn same_light_exp(x: f32) -> f32 {
  let held = clamp(x, -200.0, 200.0);
  let k = floor(held * 1.44269504 + 0.5);
  let r = (held - k * 0.693359375) + k * 2.12194440e-4;
  let p = ((((1.9875691500e-4 * r + 1.3981999507e-3) * r + 8.3334519073e-3) * r + 4.1665795894e-2) * r
    + 1.6666665459e-1) * r + 5.0000001201e-1;
  return same_raw_scale(p * r * r + r + 1.0, i32(k));
}

// The logarithm by the series of its inverse tangent: ln((1 + s) / (1 - s))
// is 2 (s + s^3 / 3 + s^5 / 5 + ...).
fn same_log2(x: f32) -> f32 {
  return select(same_raw_hold1(same_light_log2(x)), -3.4028235e38, x <= 0.0);
}

fn same_light_log2(x: f32) -> f32 {
  let m = same_raw_part(x);
  let s = (m - 1.0) / (m + 1.0);
  let z = s * s;
  let p = ((((0.11111111 * z + 0.14285715) * z + 0.2) * z + 0.33333334) * z) * s + s;
  return p * 2.8853900 + same_from_i32(same_raw_power(x));
}

fn same_log(x: f32) -> f32 { return same_log2(x) * 0.6931472; }

fn same_pow(x: f32, y: f32) -> f32 {
  if (x <= 0.0) {
    return 0.0;
  }
  return same_exp2(y * same_log2(x));
}

fn same_inverse_sqrt(x: f32) -> f32 { return 1.0 / sqrt(x); }
fn same_fract(x: f32) -> f32 { return x - floor(x); }
fn same_mix(a: f32, b: f32, part: f32) -> f32 { return a * (1.0 - part) + b * part; }
fn same_fma(a: f32, b: f32, c: f32) -> f32 { return a * b + c; }
fn same_radians(x: f32) -> f32 { return x * 0.017453292; }
fn same_degrees(x: f32) -> f32 { return x * 57.29578; }
fn same_rem(a: f32, b: f32) -> f32 { return a - b * trunc(a / b); }
fn same_smoothstep(low: f32, high: f32, x: f32) -> f32 {
  let t = clamp((x - low) / (high - low), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}
fn same_dot2(a: vec2<f32>, b: vec2<f32>) -> f32 { return a.x * b.x + a.y * b.y; }
fn same_dot3(a: vec3<f32>, b: vec3<f32>) -> f32 { return a.x * b.x + a.y * b.y + a.z * b.z; }
fn same_dot4(a: vec4<f32>, b: vec4<f32>) -> f32 { return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w; }
fn same_length2(a: vec2<f32>) -> f32 { return sqrt(same_dot2(a, a)); }
fn same_length3(a: vec3<f32>) -> f32 { return sqrt(same_dot3(a, a)); }
fn same_length4(a: vec4<f32>) -> f32 { return sqrt(same_dot4(a, a)); }
