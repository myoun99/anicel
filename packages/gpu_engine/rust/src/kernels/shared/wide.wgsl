// Signed 64- and 128-bit integers on u32 words. WGSL has no 64-bit
// integer, and the integer specs need exact sums and products past 32 bits
// (gpu-int-spec-canvas 1b 공통: an i64 is two u32 emulated exactly, a
// product is four 16-bit pieces; a device with SHADER_INT64 would get the
// same values, being integers). Two's complement throughout, so a sum
// wraps as an i64 does — keeping a value in range is the caller's.
// Needs nothing before it.

// x the low word, y the high.
alias Wide = vec2<u32>;
// x the lowest word.
alias Wide128 = vec4<u32>;

fn wide(v: i32) -> Wide {
  return Wide(bitcast<u32>(v), select(0u, 0xffffffffu, v < 0));
}

fn wide_add(a: Wide, b: Wide) -> Wide {
  let low = a.x + b.x;
  return Wide(low, a.y + b.y + select(0u, 1u, low < a.x));
}

fn wide_neg(a: Wide) -> Wide {
  return wide_add(~a, Wide(1u, 0u));
}

fn wide_sub(a: Wide, b: Wide) -> Wide {
  return wide_add(a, wide_neg(b));
}

fn wide_negative(a: Wide) -> bool {
  return (a.y >> 31u) != 0u;
}

// |a| read as unsigned, so |i64::MIN| is 2^63 rather than itself.
fn wide_abs(a: Wide) -> Wide {
  return select(a, wide_neg(a), wide_negative(a));
}

fn wide_less(a: Wide, b: Wide) -> bool {
  let high_a = bitcast<i32>(a.y);
  let high_b = bitcast<i32>(b.y);
  return high_a < high_b || (high_a == high_b && a.x < b.x);
}

// a < b with both read as unsigned.
fn wide_below(a: Wide, b: Wide) -> bool {
  return a.y < b.y || (a.y == b.y && a.x < b.x);
}

// Whether a is an i32 — the high word only repeats the low's sign.
fn wide_fits(a: Wide) -> bool {
  return a.y == bitcast<u32>(bitcast<i32>(a.x) >> 31u);
}

// a >> k, arithmetic, 0 <= k < 64. A shift by 32 or more is taken modulo
// 32 in WGSL, so the word that would need one is moved instead.
fn wide_shr(a: Wide, k: u32) -> Wide {
  let high = bitcast<i32>(a.y);
  if (k == 0u) {
    return a;
  }
  if (k < 32u) {
    return Wide((a.x >> k) | (a.y << (32u - k)), bitcast<u32>(high >> k));
  }
  return Wide(bitcast<u32>(high >> (k - 32u)), bitcast<u32>(high >> 31u));
}

// a << k, 0 <= k < 64; what passes the top is lost.
fn wide_shl(a: Wide, k: u32) -> Wide {
  if (k == 0u) {
    return a;
  }
  if (k < 32u) {
    return Wide(a.x << k, (a.y << k) | (a.x >> (32u - k)));
  }
  return Wide(0u, a.x << (k - 32u));
}

// rnd(a, k) = (a + 2^(k-1)) >> k — a half always goes up. 1 <= k < 64.
fn wide_round(a: Wide, k: u32) -> Wide {
  return wide_shr(wide_add(a, wide_shl(Wide(1u, 0u), k - 1u)), k);
}

// The exact product of two u32 from four 16-bit pieces.
fn wide_mul_u32(a: u32, b: u32) -> Wide {
  let low_a = a & 0xffffu;
  let high_a = a >> 16u;
  let low_b = b & 0xffffu;
  let high_b = b >> 16u;
  let low = low_a * low_b;
  let cross_one = low_a * high_b;
  let cross = cross_one + high_a * low_b;
  // A cross sum past 2^32 carries 2^48, which is 2^16 in the high word.
  let cross_carry = select(0u, 0x10000u, cross < cross_one);
  let word = low + (cross << 16u);
  let carry = select(0u, 1u, word < low);
  return Wide(word, high_a * high_b + (cross >> 16u) + cross_carry + carry);
}

// The low 64 bits of a · b for a word b — the product itself while it
// fits: the low word's product, and the high word b times over. One
// product of words where wide_mul's four would give the same.
fn wide_by_u32(a: Wide, b: u32) -> Wide {
  let low = wide_mul_u32(a.x, b);
  return Wide(low.x, low.y + a.y * b);
}

fn wide_magnitude32(a: i32) -> u32 {
  return select(bitcast<u32>(a), 0u - bitcast<u32>(a), a < 0);
}

// The exact product of two i32.
fn wide_mul_i32(a: i32, b: i32) -> Wide {
  let product = wide_mul_u32(wide_magnitude32(a), wide_magnitude32(b));
  return select(product, wide_neg(product), (a < 0) != (b < 0));
}

// How much of its whole `far` is, 1024 to the pixel, `each` pixel so much of
// it, 2^24 at all of it: none to 65536 — how far along its edge a pattern's
// pixel lies, and how much of a move one keeps near the paper's.
fn wide_part(far: i32, each: i32) -> u32 {
  if (far <= 0) {
    return 0u;
  }
  let part = wide_shr(wide_mul_i32(far, each), 18u);
  return select(min(part.x, 65536u), 65536u, part.y != 0u);
}

// `part` of 65536 eased, as After Effects softens an edge: 3p² − 2p³.
fn wide_eased(part: u32) -> u32 {
  let half = part >> 1u;
  return (((half * half) >> 15u) * (98304u - 2u * half)) >> 14u;
}

fn wide128_add(a: Wide128, b: Wide128) -> Wide128 {
  let low = wide_add(a.xy, b.xy);
  let carry = select(0u, 1u, wide_below(low, a.xy));
  return Wide128(low, wide_add(wide_add(a.zw, b.zw), Wide(carry, 0u)));
}

fn wide128_neg(p: Wide128) -> Wide128 {
  return wide128_add(~p, Wide128(1u, 0u, 0u, 0u));
}

// The exact product of two i64: the magnitudes' four u32 products summed
// by columns, then the sign.
fn wide_mul128(a: Wide, b: Wide) -> Wide128 {
  let magnitude_a = wide_abs(a);
  let magnitude_b = wide_abs(b);
  let ll = wide_mul_u32(magnitude_a.x, magnitude_b.x);
  let lh = wide_mul_u32(magnitude_a.x, magnitude_b.y);
  let hl = wide_mul_u32(magnitude_a.y, magnitude_b.x);
  let hh = wide_mul_u32(magnitude_a.y, magnitude_b.y);
  let s1 = ll.y + lh.x;
  let c1 = select(0u, 1u, s1 < ll.y);
  let w1 = s1 + hl.x;
  let c1_more = select(0u, 1u, w1 < s1);
  let s2 = lh.y + hl.y;
  let c2 = select(0u, 1u, s2 < lh.y);
  let s2_more = s2 + hh.x;
  let c2_more = select(0u, 1u, s2_more < s2);
  // The carries into it are two at most, so adding them carries once at most.
  let w2 = s2_more + c1 + c1_more;
  let c2_last = select(0u, 1u, w2 < s2_more);
  let product = Wide128(ll.x, w1, w2, hh.y + c2 + c2_more + c2_last);
  return select(product, wide128_neg(product), wide_negative(a) != wide_negative(b));
}

// The low 64 bits of a · b — the product itself while it fits.
fn wide_mul(a: Wide, b: Wide) -> Wide {
  return wide_mul128(a, b).xy;
}

// p >> k, arithmetic, 0 <= k < 64.
fn wide128_shr(p: Wide128, k: u32) -> Wide128 {
  var q = p;
  var s = k;
  if (s >= 32u) {
    q = Wide128(q.y, q.z, q.w, bitcast<u32>(bitcast<i32>(q.w) >> 31u));
    s = s - 32u;
  }
  if (s == 0u) {
    return q;
  }
  return Wide128(
    (q.x >> s) | (q.y << (32u - s)),
    (q.y >> s) | (q.z << (32u - s)),
    (q.z >> s) | (q.w << (32u - s)),
    bitcast<u32>(bitcast<i32>(q.w) >> s),
  );
}

// rnd(p, k) of a 128-bit value, 1 <= k < 64.
fn wide128_round(p: Wide128, k: u32) -> Wide128 {
  let half = wide_shl(Wide(1u, 0u), k - 1u);
  return wide128_shr(wide128_add(p, Wide128(half, 0u, 0u)), k);
}

// Whether p is an i64 — the high words only repeat its sign.
fn wide128_fits(p: Wide128) -> bool {
  let sign = bitcast<u32>(bitcast<i32>(p.y) >> 31u);
  return p.z == sign && p.w == sign;
}

// ⌊n / d⌋ for n >= 0 and 0 < d < 2^63, when the quotient is below 2^bits
// (1 <= bits <= 64) — restoring division, n's low `bits` bits shifted in
// one at a time under n >> bits: the rest stays below d, so every step is
// on two words whatever n's width. ⛔THE ONE LONG DIVISION (CLAUDE.md
// 절대명령 1): ⌊2^e / d⌋'s and a 64-bit dividend's were two walks of their
// own until the lens blur's mean, a 128-bit dividend, made the third
// (11-05) — every division below is this one.
//
// 🚨A QUOTIENT UNDER 2^16 IS GUESSED AND CHECKED (card
// the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-11-25): Blend divides
// four times a pixel, for eight bits each, and walked them a bit at a
// time — of a screen drawn whole under 100%, the walks and what they made
// the pass hold were the most of it. Now n / d is guessed in f32 — the
// RTX 4080's screen at ×0.63 went from 3.77 ms to 3.01, fifteen turns
// each (composite/show_cost.rs) — a few ulps out, so under a
// tenth of a unit off a quotient under 2^16 — and its floor moved by one
// where q · d, worked exactly, says it is one out: the same quotient.
// `bits` is a constant where every kernel calls it, so a call keeps one of
// the two ways.
const WIDE_GUESSED_BITS: u32 = 16u;

fn wide128_div(n: Wide128, d: Wide, bits: u32) -> Wide {
  if (bits <= WIDE_GUESSED_BITS) {
    return Wide(wide128_div_guessed(n, d), 0u);
  }
  var rest = n.zw;
  if (bits < 64u) {
    rest = wide128_shr(n, bits).xy;
  }
  var quotient = Wide(0u, 0u);
  for (var k = bits; k > 0u; k = k - 1u) {
    let at = k - 1u;
    rest = wide_shl(rest, 1u);
    rest.x = rest.x | ((n[at / 32u] >> (at % 32u)) & 1u);
    if (!wide_below(rest, d)) {
      rest = wide_sub(rest, d);
      quotient[at / 32u] = quotient[at / 32u] | (1u << (at % 32u));
    }
  }
  return quotient;
}

// wide128_div's quotient below 2^16 (WIDE_GUESSED_BITS): the guess's
// floor, then one up or down where q · d says so — n under q · d, or not
// under q · d + d.
fn wide128_div_guessed(n: Wide128, d: Wide) -> u32 {
  var q = u32(wide128_f32(n) / wide_f32(d));
  let product = wide_times_u32(d, q);
  if (wide128_below(n, product)) {
    q = q - 1u;
  } else if (!wide128_below(n, wide128_add(product, Wide128(d, 0u, 0u)))) {
    q = q + 1u;
  }
  return q;
}

// An unsigned value as an f32, its words from the top.
fn wide_f32(n: Wide) -> f32 {
  return f32(n.y) * WIDE_WORD + f32(n.x);
}

fn wide128_f32(n: Wide128) -> f32 {
  return (f32(n.w) * WIDE_WORD + f32(n.z)) * WIDE_WORD * WIDE_WORD + wide_f32(n.xy);
}

const WIDE_WORD: f32 = 4294967296.0;

// a < b with both read as unsigned 128-bit values.
fn wide128_below(a: Wide128, b: Wide128) -> bool {
  return a.w < b.w || (a.w == b.w && (a.z < b.z || (a.z == b.z && wide_below(a.xy, b.xy))));
}

// d · q of a word q, all 96 bits of it.
fn wide_times_u32(d: Wide, q: u32) -> Wide128 {
  let low = wide_mul_u32(d.x, q);
  let high = wide_mul_u32(d.y, q);
  let middle = low.y + high.x;
  return Wide128(low.x, middle, high.y + select(0u, 1u, middle < low.y), 0u);
}

// divr(n, d) = ⌊(2n + d) / (2d)⌋ for n >= 0 and 0 < d < 2^62, when the
// quotient is below 2^bits.
fn wide128_divr(n: Wide128, d: Wide, bits: u32) -> Wide {
  return wide128_div(wide128_add(wide128_add(n, n), Wide128(d, 0u, 0u)), wide_shl(d, 1u), bits);
}

// ⌊2^e / d⌋ for 0 < d < 2^63 and e < 128, when the quotient fits in 63 bits.
fn wide_pow2_over(e: u32, d: Wide) -> Wide {
  var power = Wide128(0u, 0u, 0u, 0u);
  power[e / 32u] = 1u << (e % 32u);
  return wide128_div(power, d, 63u);
}

// ⌊n / d⌋ of an unsigned n, 0 < d < 2^63, when the quotient is below 2^bits
// (bits <= 32).
fn wide_div_floor(n: Wide, d: Wide, bits: u32) -> u32 {
  return wide128_div(Wide128(n, 0u, 0u), d, bits).x;
}

// divr(n, d) of an unsigned n, 0 < d < 2^62, when the quotient is below
// 2^bits (bits <= 32).
fn wide_divr(n: Wide, d: Wide, bits: u32) -> u32 {
  return wide128_divr(Wide128(n, 0u, 0u), d, bits).x;
}

// divr(n, d) of a word, 0 < d: the quotient, up by one where the rest is
// half of d or more — 2n + d would pass a word.
fn word_divr(n: u32, d: u32) -> u32 {
  let q = n / d;
  let rest = n - q * d;
  return q + select(0u, 1u, rest >= d - rest);
}

// ⌊√n⌋ for 0 <= n < 2^62, guessed and checked as wide128_div's quotient is:
// a root in f32, that moved by what is left of n past its square over twice
// it, and the floor of the two — of them both, not of how much: that is two
// out below a square — by one where a square, worked exactly, says it is
// one out. ⚠️A root right to a part in 2^17 is enough — the first
// guess is then 2^14 out at the most, and what is left of that a sixteenth:
// an f32's is right to a few parts in 2^24.
//
// ↩️Walked a digit at a time till 2026-12-23, thirty-one steps of two words
// for every pixel a round gradient, a twirl or a mask's edge asks one for:
// over a page of 2340 × 1654 a round gradient took 4.4 ms on the Arc 140V
// and takes 3.0 — 2.8 is what a straight one does, which asks none.
fn wide_isqrt(n: Wide) -> u32 {
  let guess = u32(sqrt(wide_f32(n)));
  let left = wide_sub(n, wide_mul_u32(guess, guess));
  let by = wide_f32(wide_abs(left)) / (2.0 * f32(max(guess, 1u)));
  let root = guess + bitcast<u32>(i32(floor(select(by, -by, wide_negative(left)))));
  let square = wide_mul_u32(root, root);
  if (wide_below(n, square)) {
    return root - 1u;
  }
  return root + select(0u, 1u, wide_below(Wide(2u * root, 0u), wide_sub(n, square)));
}
