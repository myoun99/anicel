//! The shared functions on a real GPU. R1 is checked against the ledger
//! and cases worked out by hand from the spec — never a CPU copy of it
//! (`kernels/mod.rs` has why). The wide integers are checked against the
//! machine's own i64 and i128: their contract is "the exact two's
//! complement result", and the machine's integer operators ARE that
//! definition, not a second spelling of any kernel's formula.

use std::ops::Range;
use std::sync::OnceLock;


use super::pages::NO_PAGE;
use super::{
    Encoded, ISQRT_WGSL, Own, PREMULTIPLY_WGSL, Pages, RESAMPLE_WGSL, ResampleMap, ResampleMode, WIDE_WGSL, bands,
    encode, fits, flat, page_table, passes_on_the_plan, pipeline, rows_a_binding, runs, tiles_a_pass,
    whole,
};
use crate::device::Engine;
use crate::kernels::warp::{Boxed, Warp, Window};
use crate::testing::{assert_pinned, first_engine, last_error, read_buffer};

// cases.wgsl's ids.
const ADD: u32 = 0;
const SUB: u32 = 1;
const MUL_I32: u32 = 2;
const MUL_U32: u32 = 3;
const MUL: u32 = 4;
const MUL128: u32 = 5;
const SHR: u32 = 6;
const SHL: u32 = 7;
const ROUND: u32 = 8;
const ROUND128: u32 = 9;
const POW2_OVER: u32 = 10;
const DIVR: u32 = 11;
const LESS: u32 = 12;
const FITS: u32 = 13;
const SAMPLES: u32 = 14;
const SUBSAMPLE: u32 = 15;
const WALK: u32 = 16;
const DIV_FLOOR: u32 = 17;
const ISQRT: u32 = 18;
const BY_U32: u32 = 19;
const ROOT: u32 = 20;

/// The device and the compiled cases every test here runs on, and the warp
/// that runs R1 over a picture.
struct Rig {
    engine: &'static Engine,
    wide: wgpu::ComputePipeline,
    warp: Warp,
    premultiply: wgpu::ComputePipeline,
    divide: wgpu::ComputePipeline,
}

/// One compile for the whole test process, on the tests' one device
/// (blend's rig has the crash that taught both).
fn rig() -> &'static Rig {
    static RIG: OnceLock<Rig> = OnceLock::new();
    RIG.get_or_init(|| {
        let engine = first_engine();
        let sources = [WIDE_WGSL, ISQRT_WGSL, RESAMPLE_WGSL, PREMULTIPLY_WGSL, include_str!("cases.wgsl")];
        let pipeline = |entry: &str| pipeline(engine, &sources, entry);
        let wide = pipeline("run_wide");
        let premultiply = pipeline("run_premultiply");
        let divide = pipeline("run_divide");
        Rig {
            engine,
            wide,
            warp: Warp::new(engine).expect("the warp compiled"),
            premultiply,
            divide,
        }
    })
}

fn storage(engine: &Engine, words: &[u32]) -> wgpu::Buffer {
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    engine.filled("shared cases", &bytes, wgpu::BufferUsages::STORAGE)
}

/// Runs `pipeline` over `groups` with `buffers` at their bindings and
/// returns the `words` words of the last.
fn dispatch(
    pipeline: &wgpu::ComputePipeline,
    buffers: &[(u32, &wgpu::Buffer)],
    groups: (u32, u32),
    words: usize,
) -> Vec<u32> {
    let engine = rig().engine;
    let results = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("shared results"),
        size: (words.max(1) * 4) as u64,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    });
    let mut bound = whole(buffers);
    bound.extend(whole(&[(2, &results)]));
    encode(engine, &[Encoded { pipeline, bound, groups: flat(groups) }]);
    read_buffer(engine, &results)
        .chunks_exact(4)
        .take(words)
        .map(|word| u32::from_le_bytes(word.try_into().unwrap()))
        .collect()
}

// ---- The wide integers ----

/// Runs each `(run, a, b, k)` and returns its four words as one i128.
fn wide(cases: &[(u32, i64, i64, u32)]) -> Vec<i128> {
    let Rig { engine, wide, .. } = rig();
    let words: Vec<u32> = cases
        .iter()
        .flat_map(|&(run, a, b, k)| {
            let (a, b) = (a as u64, b as u64);
            [run, a as u32, (a >> 32) as u32, b as u32, (b >> 32) as u32, k]
        })
        .collect();
    let job = storage(engine, &words);
    let groups = (cases.len() as u32).div_ceil(64);
    let out = dispatch(wide, &[(0, &job)], (groups, 1), cases.len() * 4);
    out.chunks_exact(4)
        .map(|w| {
            let unsigned = u128::from(w[0])
                | u128::from(w[1]) << 32
                | u128::from(w[2]) << 64
                | u128::from(w[3]) << 96;
            unsigned as i128
        })
        .collect()
}

/// A run of i64s that reaches every width and both signs, after the ones
/// at the edges (splitmix64, from `seed`).
fn operands(seed: u64, count: usize) -> Vec<i64> {
    let mut edges = vec![
        0,
        1,
        -1,
        2,
        i64::from(i32::MAX),
        i64::from(i32::MIN),
        1 << 31,
        -(1 << 31) - 1,
        (1 << 32) - 1,
        1 << 32,
        -(1 << 32),
        0xffff,
        0x1_0000,
        1 << 62,
        -(1 << 62),
        i64::MAX,
        i64::MIN,
    ];
    let mut state = seed;
    while edges.len() < count {
        state = state.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = state;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        z ^= z >> 31;
        // Its low six bits pick how far to narrow it.
        edges.push((z as i64) >> (z & 63));
    }
    edges
}

/// Every operand against every other, through `run` with count `k`.
fn pairs(run: u32, k: impl Fn(usize) -> u32) -> Vec<(u32, i64, i64, u32)> {
    let a = operands(1, 48);
    let b = operands(2, 48);
    let mut cases = Vec::new();
    for (i, &x) in a.iter().enumerate() {
        for &y in &b {
            cases.push((run, x, y, k(i)));
        }
    }
    cases
}

fn check(cases: &[(u32, i64, i64, u32)], expect: impl Fn(i64, i64, u32) -> i128) {
    for (&(run, a, b, k), got) in cases.iter().zip(wide(cases)) {
        assert_eq!(got, expect(a, b, k), "run {run} a {a} b {b} k {k}");
    }
}

/// The low 64 bits, as the GPU leaves the rest of the case's words 0.
fn low(v: i64) -> i128 {
    i128::from(v as u64)
}

#[test]
fn sums_and_products_are_the_machines() {
    check(&pairs(ADD, |_| 0), |a, b, _| low(a.wrapping_add(b)));
    check(&pairs(SUB, |_| 0), |a, b, _| low(a.wrapping_sub(b)));
    check(&pairs(MUL_I32, |_| 0), |a, b, _| {
        low(i64::from(a as i32) * i64::from(b as i32))
    });
    check(&pairs(MUL_U32, |_| 0), |a, b, _| {
        low((u64::from(a as u32) * u64::from(b as u32)) as i64)
    });
    check(&pairs(MUL, |_| 0), |a, b, _| low(a.wrapping_mul(b)));
    check(&pairs(BY_U32, |_| 0), |a, b, _| {
        low((a as u64).wrapping_mul(u64::from(b as u32)) as i64)
    });
    check(&pairs(MUL128, |_| 0), |a, b, _| i128::from(a) * i128::from(b));
    // The one carry no random pair reached (11-05 mutant): 2·0x55555555 +
    // 0x55555555 fills the third column, and the second carries into it.
    let (a, b) = (0x2_ffff_ffff_i64, 0x5555_5555_ffff_ffff_i64);
    let cases = [(MUL128, a, b, 0), (MUL128, -a, b, 0), (MUL128, b, a, 0)];
    check(&cases, |a, b, _| i128::from(a) * i128::from(b));
}

#[test]
fn shifts_and_roundings_are_the_machines() {
    let k = |i: usize| (i % 64) as u32;
    check(&pairs(SHR, k), |a, _, k| low(a >> k));
    check(&pairs(SHL, k), |a, _, k| low(((a as u64) << k) as i64));
    let k = |i: usize| (i % 63) as u32 + 1;
    check(&pairs(ROUND, k), |a, _, k| low(a.wrapping_add(1 << (k - 1)) >> k));
    // rnd(a · b, k) as an i128; the case's third word says whether it fits.
    check(&pairs(ROUND128, k), |a, b, k| {
        let rounded = (i128::from(a) * i128::from(b) + (1 << (k - 1))) >> k;
        low(rounded as i64) | i128::from(i64::try_from(rounded).is_ok()) << 64
    });
}

#[test]
fn comparisons_are_the_machines() {
    check(&pairs(LESS, |_| 0), |a, b, _| {
        i128::from(a < b) | i128::from((a as u64) < (b as u64)) << 32
    });
    check(&pairs(FITS, |_| 0), |a, _, _| {
        let fits = i32::try_from(a).is_ok();
        i128::from(fits) | i128::from(fits && a != i64::from(i32::MIN)) << 32
    });
}

#[test]
fn divisions_are_the_machines() {
    // ⌊2^e / d⌋ wherever the quotient fits in 63 bits.
    let mut cases = Vec::new();
    for (i, &d) in operands(3, 200).iter().enumerate() {
        let d = d.unsigned_abs() as i64;
        let e = (i * 37 % 101) as u32;
        if d > 0 && (1i128 << e) / i128::from(d) < 1 << 63 {
            cases.push((POW2_OVER, d, 0, e));
        }
    }
    // R1's own: 1/w in Q.37 at both ends of w's range.
    cases.push((POW2_OVER, (1 << 25) + 1, 0, 74));
    cases.push((POW2_OVER, 1 << 37, 0, 74));
    check(&cases, |d, _, e| (1i128 << e) / i128::from(d));

    // divr(n, d) of d below 2^62 wherever its quotient fits a word.
    let mut cases = Vec::new();
    for (&n, &d) in operands(4, 300).iter().zip(operands(5, 300).iter()) {
        let (n, d) = (n.unsigned_abs() >> 2, d.unsigned_abs() >> 2);
        if d == 0 {
            continue;
        }
        let quotient = (2 * u128::from(n) + u128::from(d)) / (2 * u128::from(d));
        let bits = (128 - quotient.leading_zeros()).max(1);
        if bits <= 32 {
            cases.push((DIVR, n as i64, d as i64, bits));
        }
    }
    assert!(cases.len() > 100, "{} divr cases", cases.len());
    check(&cases, |n, d, _| {
        i128::from(((2 * n as u128 + d as u128) / (2 * d as u128)) as u32)
    });

    // ⌊n / d⌋ of d below 2^63 wherever its quotient fits a word — with bits
    // just enough, and with seven to spare, as the iris table asks for 14.
    let mut cases = Vec::new();
    for (&n, &d) in operands(6, 300).iter().zip(operands(7, 300).iter()) {
        let (n, d) = (n.unsigned_abs() >> 1, d.unsigned_abs() >> 1);
        if d == 0 {
            continue;
        }
        let least = (64 - (n / d).leading_zeros()).max(1);
        for bits in [least, least + 7] {
            if bits <= 32 {
                cases.push((DIV_FLOOR, n as i64, d as i64, bits));
            }
        }
    }
    assert!(cases.len() > 100, "{} floor division cases", cases.len());
    check(&cases, |n, d, _| i128::from(n / d));
}

/// 🚨A quotient under 2^16 is guessed in f32 and checked (wide.wgsl's
/// `wide128_div`): at every edge of a quotient, where a guess a part out
/// would land on its neighbour — n at q · d, one under it, the last
/// before (q + 1) · d, and either side of the half divr rounds at —, for
/// divisors of one word to sixty-two bits (a dividend past 2^64 there)
/// and quotients up to 2^16 − 1, the floor and divr are the long
/// division's, asked for sixteen bits and for the fewest that hold the
/// quotient. ⚠️A divisor a few off a power of two only ever has its guess
/// one over: 2^24 + 3 and the two of scattered bits are where f32 rounds d
/// up and n down — a guess one under. And d · q carries out of its
/// middle word only where d's high word times q leaves that word at
/// 2^32 − 1: 0x0101_0101 · 255 and 0x0001_0001 · 65 535 do.
#[test]
fn a_guessed_quotient_is_the_long_division_s_at_its_edges() {
    let least = |quotient: u128| (128 - quotient.leading_zeros()).max(1);
    let mut cases = Vec::new();
    let divisors = [
        1u64,
        3,
        255,
        65_535,
        (1 << 24) + 3,
        (1 << 31) + 1,
        (1 << 46) - 3,
        0x0001_0001_ffff_ffff,
        0x0123_4567_89ab_cdef,
        0x0101_0101_ffff_ffff,
        (1 << 55) + 7,
        0x1234_5678_9abc_def0,
        (1 << 62) - 1,
    ];
    for d in divisors {
        let wide = u128::from(d);
        for q in [0u128, 1, 2, 255, 256, 65_534, 65_535] {
            let at = q * wide;
            let half = wide / 2;
            let near = [at.checked_sub(1), Some(at), Some(at + wide - 1), Some(at + half), Some(at + half + 1)];
            for n in near.into_iter().flatten() {
                for (rounded, quotient) in [(false, n / wide), (true, (2 * n + wide) / (2 * wide))] {
                    if quotient < 1 << 16 {
                        for bits in [16, least(quotient)] {
                            cases.push((n, d, bits, rounded));
                        }
                    }
                }
            }
        }
    }
    for (&(n, d, bits, rounded), got) in cases.iter().zip(divide(&cases)) {
        let d = u128::from(d);
        let want = if rounded { (2 * n + d) / (2 * d) } else { n / d };
        assert_eq!(u128::from(got), want, "n {n} d {d} bits {bits} rounded {rounded}");
    }
}

/// Runs each `(n, d, bits, rounded)` through wide128_div — wide128_divr
/// where it rounds — and returns the quotients.
fn divide(cases: &[(u128, u64, u32, bool)]) -> Vec<u64> {
    let Rig { engine, divide, .. } = rig();
    let words: Vec<u32> = cases
        .iter()
        .flat_map(|&(n, d, bits, rounded)| {
            let n = [0, 32, 64, 96].map(|at| (n >> at) as u32);
            [n[0], n[1], n[2], n[3], d as u32, (d >> 32) as u32, bits, u32::from(rounded)]
        })
        .collect();
    let job = storage(engine, &words);
    let groups = (cases.len() as u32).div_ceil(64);
    dispatch(divide, &[(0, &job)], (groups, 1), cases.len() * 2)
        .chunks_exact(2)
        .map(|w| u64::from(w[0]) | u64::from(w[1]) << 32)
        .collect()
}

/// The one long division on a 128-bit dividend: n = q·d + r, r below d,
/// for quotients of every width to 64 bits, and divr of each that rounds
/// within its bits — and the lens blur's own, a sum past 2^64 over a weight
/// near 2^44.
#[test]
fn a_wide_dividend_divides_as_the_machine_does() {
    let mut cases = vec![((1 << 67) - 12_345, (1 << 44) + 3, 24, true)];
    let triples = operands(9, 160).into_iter().zip(operands(10, 160)).zip(operands(11, 160));
    for (i, ((d, q), r)) in triples.enumerate() {
        let d = d.unsigned_abs() >> 1;
        if d == 0 {
            continue;
        }
        let bits = (i % 64) as u32 + 1;
        let q = u128::from(q as u64) & ((1 << bits) - 1);
        let n = q * u128::from(d) + u128::from(r.unsigned_abs() % d);
        cases.push((n, d, bits, false));
        let rounded = (2 * n + u128::from(d)) / (2 * u128::from(d));
        if d < 1 << 62 && rounded < 1 << bits {
            cases.push((n, d, bits, true));
        }
    }
    assert!(cases.len() > 200, "{} cases", cases.len());
    for (&(n, d, bits, rounded), got) in cases.iter().zip(divide(&cases)) {
        let d = u128::from(d);
        let want = if rounded { (2 * n + d) / (2 * d) } else { n / d };
        assert_eq!(u128::from(got), want, "n {n} d {d} bits {bits} rounded {rounded}");
    }
}

/// ⌊√n⌋ below 2^62, guessed in f32 and checked (wide.wgsl's `wide_isqrt`):
/// on either side of a square, where a guess a part out lands on its
/// neighbour, of every root to four thousand, about every power of two and
/// of roots of every width — and the most there is.
#[test]
fn a_square_root_is_the_machines() {
    let mut cases: Vec<u64> = operands(8, 300).iter().map(|n| n.unsigned_abs() >> 2).collect();
    let powers = (12..32).flat_map(|power| (0..8).map(move |past| (1u64 << power) + past - 4));
    let any = operands(9, 40_000).into_iter().map(|n| n.unsigned_abs() >> 33);
    for k in (1..4096).chain(powers).chain(any).filter(|k| (1..1 << 31).contains(k)) {
        cases.extend([k * k - 1, k * k, k * k + 1, k * k + 2 * k]);
    }
    cases.push((1 << 62) - 1);
    let cases: Vec<_> = cases.iter().map(|&n| (ISQRT, n as i64, 0, 0)).collect();
    check(&cases, |n, _, _| i128::from((n as u64).isqrt()));
}

/// round(√n) of a word, guessed and checked likewise (isqrt.wgsl's
/// `isqrt_round`): at every root there is, 0 to 65536, the first n that
/// rounds to it and the last, and its square.
#[test]
fn a_word_s_root_rounds_at_every_half() {
    let mut cases = vec![(ROOT, 0, 0, 0)];
    let mut want = vec![0];
    for root in 1..=65_536i64 {
        for n in [root * root - root + 1, root * root, root * root + root] {
            if n <= i64::from(u32::MAX) {
                cases.push((ROOT, n, 0, 0));
                want.push(i128::from(root));
            }
        }
    }
    assert_eq!(cases[cases.len() - 1].1, 65_536 * 65_535 + 1, "⛔premise: the last rounds up to 65536");
    for ((case, want), got) in cases.iter().zip(want).zip(wide(&cases)) {
        assert_eq!(got, want, "the root of {}", case.1);
    }
    check(&[(ROOT, i64::from(u32::MAX), 0, 0)], |_, _, _| 65_536);
}

// ---- R1's own pieces, by hand ----

#[test]
fn a_step_sets_how_many_subsamples_an_axis_takes() {
    // n of 8..16 is the least with step² <= (n/2)²: steps of 4, 4.5 and
    // 7.5 px sit on 8, 9 and 15; one Q.16 past each is the next.
    let px = |x: f64| (x * 65536.0) as i64;
    let cases = [
        (0, 0, 8),
        (px(4.0), 0, 8),
        (px(4.0) + 1, 0, 9),
        (px(4.5), 0, 9),
        (px(4.5) + 1, 0, 10),
        (px(7.5), 0, 15),
        (px(7.5) + 1, 0, 16),
        (px(16.0), px(16.0), 16),
        // 3-4-5: the two components make a step of 5.
        (px(3.0), px(4.0), 10),
        (px(4.0), px(3.0) + 1, 11),
    ];
    let runs: Vec<_> = cases.iter().map(|&(along, across, _)| (SAMPLES, along, across, 0)).collect();
    let got: Vec<_> = wide(&runs).iter().map(|&n| n as u32).collect();
    let want: Vec<_> = cases.iter().map(|&(_, _, n)| n).collect();
    assert_eq!(got, want);
}

#[test]
fn a_subsample_sits_at_its_cell_centre_from_the_pixel_centre() {
    // divr((2s+1) · 2^15, n) − 2^15: thirds round to the nearest Q.16.
    let cases = [(0, 1, 0), (0, 2, -16384), (1, 2, 16384), (0, 3, -21845), (1, 3, 0), (2, 3, 21845), (15, 16, 30720)];
    let runs: Vec<_> = cases.iter().map(|&(s, n, _)| (SUBSAMPLE, s, 0, n)).collect();
    let got: Vec<_> = wide(&runs).iter().map(|&o| o as u32 as i32).collect();
    let want: Vec<_> = cases.iter().map(|&(_, _, o)| o).collect();
    assert_eq!(got, want);
}

// Pick walks a row's subsamples by resample_subsample's quotient with its
// remainder carried; each is the divided one, at every count it samples at.
// A count of 9 to 15 is where a carry falls between subsamples.
#[test]
fn a_walked_subsample_is_the_divided_one() {
    let cases: Vec<(i64, u32)> =
        (1..=16u32).flat_map(|n| (0..i64::from(n)).map(move |s| (s, n))).collect();
    let walked: Vec<_> = cases.iter().map(|&(s, n)| (WALK, s, 0, n)).collect();
    let divided: Vec<_> = cases.iter().map(|&(s, n)| (SUBSAMPLE, s, 0, n)).collect();
    assert_eq!(wide(&walked), wide(&divided));
}

// ---- R1 on pictures ----

/// A straight RGBA8 picture, row after row.
pub(crate) struct Picture {
    pub(crate) width: u32,
    pub(crate) height: u32,
    pub(crate) pixels: Vec<u32>,
}

impl Picture {
    pub(crate) fn filled(width: u32, height: u32, word: u32) -> Self {
        Picture {
            width,
            height,
            pixels: vec![word; (width * height) as usize],
        }
    }

    pub(crate) fn put(&mut self, x: u32, y: u32, word: u32) {
        self.pixels[(y * self.width + x) as usize] = word;
    }

    fn rect(&mut self, x0: u32, y0: u32, x1: u32, y1: u32, word: u32) {
        for y in y0..y1 {
            for x in x0..x1 {
                self.put(x, y, word);
            }
        }
    }
}

/// The picture every scene resamples: paper, ink, a half-clear red over
/// both, a clear corner, one-pixel lines either way and a patch of noise
/// with more words than Pick's sixteen slots.
fn fixture() -> Picture {
    let mut picture = Picture::filled(64, 48, 0xfff4_f0e8);
    picture.rect(8, 6, 28, 22, 0xff18_2030);
    picture.rect(20, 14, 44, 34, 0x80e0_4020);
    picture.rect(44, 0, 64, 16, 0);
    for t in 0..20 {
        picture.put(4 + t, 44 - t, 0xff00_00ff);
    }
    for y in 20..48 {
        picture.put(50, y, 0xff00_ff00);
    }
    let mut state = 0x2545_f491u32;
    for y in 30..46 {
        for x in 30..46 {
            // xorshift32
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            // Its top byte is its alpha; under 32, nothing (a stored pixel
            // holds no colour without alpha).
            picture.put(x, y, if state >> 24 < 32 { 0 } else { state });
        }
    }
    picture
}

/// The window of `size` at `clip` in an output the map was made for, as
/// the warp's one-map pass puts it (kernels/warp).
pub(crate) fn window(
    map: &ResampleMap,
    picture: &Picture,
    size: (u32, u32),
    clip: (i32, i32),
) -> Vec<u32> {
    let Rig { engine, warp, .. } = rig();
    let pixels = storage(engine, &picture.pixels);
    let source = Boxed { pixels: &pixels, size: (picture.width, picture.height) };
    let warped = warp.one(engine, &source, Some(map), Window { at: clip, size }).expect("warp");
    read_buffer(engine, &warped)
        .chunks_exact(4)
        .map(|word| u32::from_le_bytes(word.try_into().unwrap()))
        .collect()
}

/// A scene: an inverse map over an output of `size`.
struct Scene {
    name: &'static str,
    inverse: [f64; 9],
    size: (u32, u32),
}

fn affine(a: f64, b: f64, c: f64, d: f64, e: f64, f: f64) -> [f64; 9] {
    [a, b, c, d, e, f, 0.0, 0.0, 1.0]
}

/// Every route through R1 the fixture can reach. Every entry is a double
/// the literal names exactly or rounds to by IEEE alone — no sin or cos,
/// whose last bit is the device's (the spec's 대조 필요 ①).
fn scenes() -> Vec<Scene> {
    vec![
        // 2.5 times larger: Pick's exact path, Blend under its floor.
        Scene { name: "enlarge", inverse: affine(0.4, 0.0, 17.3, 0.0, 0.4, 9.6), size: (48, 40) },
        // 1.37 times smaller, past every edge.
        Scene { name: "reduce", inverse: affine(1.37, 0.0, 0.4, 0.0, 1.37, -0.6), size: (48, 40) },
        // A 3-4-5 turn, 1.3 times larger: Pick subsamples.
        Scene { name: "turn", inverse: affine(0.8 / 1.3, -0.6 / 1.3, 24.0, 0.6 / 1.3, 0.8 / 1.3, 2.0), size: (48, 40) },
        // A quarter turn: exact Pick with the axes swapped.
        Scene { name: "quarter", inverse: affine(0.0, -0.75, 47.5, 0.75, 0.0, 3.25), size: (40, 40) },
        // Near ten times smaller: wide exact Pick, a wide tent.
        Scene { name: "squeeze", inverse: affine(9.5, 0.0, 1.0, 0.0, 7.25, -2.0), size: (8, 8) },
        // Past the 16 px ceiling: Pick subsamples an axis-aligned map.
        Scene { name: "far", inverse: affine(20.0, 0.0, -3.0, 0.0, 18.0, 1.0), size: (4, 4) },
        // A shear: subsampled Pick, an elongated tent.
        Scene { name: "shear", inverse: affine(1.0, 0.7, -5.0, 0.3, 1.2, 2.0), size: (40, 32) },
        // A quarter and a half pixel off: ties on the halves.
        Scene { name: "nudge", inverse: affine(1.0, 0.0, 0.25, 0.0, 1.0, -0.5), size: (40, 32) },
        // A gentle homography.
        Scene {
            name: "perspective",
            inverse: [1.1, -0.3, 14.0, 0.05, 1.2, 1.0, 0.004, -0.002, 1.0],
            size: (48, 40),
        },
        // A homography six times smaller, whose Jacobian's columns and
        // rows give the subsample counts apart.
        Scene {
            name: "dive",
            inverse: [6.0, 3.0, -20.0, 0.5, 6.0, -25.0, 0.004, 0.003, 1.0],
            size: (10, 8),
        },
        // A 3-4-5 turn six times smaller: twelve subsamples an axis.
        Scene { name: "spin", inverse: affine(4.8, -3.6, 20.0, 3.6, 4.8, -30.0), size: (10, 10) },
        // A strong one, shrinking 2.4 times towards its far side.
        Scene {
            name: "tilt",
            inverse: [0.9, 0.1, 1.0, -0.05, 0.8, 3.0, -0.012, 0.001, 1.0],
            size: (48, 40),
        },
        // A small piece in steep perspective over the noise: w falls from
        // 1 to a quarter across 8 px, so g = −1/16 is past an i32 at Q.36
        // and g and h take a shift of 2 — a small float pinched hard. It
        // lands at 30 + 0.625 · (x, y) / w: 1.5 times larger at the near
        // corner, five times smaller at the far one.
        Scene {
            name: "steep",
            inverse: [-1.25, -0.9375, 30.0, -1.875, -0.3125, 30.0, -1.0 / 16.0, -1.0 / 32.0, 1.0],
            size: (8, 8),
        },
    ]
}

const MODES: [(ResampleMode, &str); 4] = [
    (ResampleMode::Blend, "blend"),
    (ResampleMode::Pick, "pick"),
    (ResampleMode::Nearest, "nearest"),
    (ResampleMode::Bilinear, "bilinear"),
];

fn map_of(scene: &Scene, mode: ResampleMode) -> ResampleMap {
    ResampleMap::new(scene.inverse, 1.0, mode, scene.size.0, scene.size.1).expect("a map that lands")
}

fn bytes(words: &[u32]) -> Vec<u8> {
    words.iter().flat_map(|word| word.to_le_bytes()).collect()
}

#[test]
fn every_device_resamples_the_pinned_scenes() {
    let picture = fixture();
    for scene in scenes() {
        for (mode, mode_name) in MODES {
            let out = window(&map_of(&scene, mode), &picture, scene.size, (0, 0));
            assert_pinned(&format!("resample/{}-{mode_name}", scene.name), &bytes(&out));
        }
    }
    // A whole-pixel move copies, in any mode.
    let moved = ResampleMap::new(affine(1.0, 0.0, -7.0, 0.0, 1.0, 5.0), 1.0, ResampleMode::Blend, 48, 40);
    let out = window(&moved.unwrap(), &picture, (48, 40), (0, 0));
    assert_pinned("resample/move", &bytes(&out));
}

#[test]
fn a_window_is_that_window_of_the_whole() {
    // The spec's ✅: whole integers add in any order, so a window keeps the
    // whole's grid and its pixels to the bit, wherever it is cut.
    let picture = fixture();
    for scene in scenes() {
        for (mode, mode_name) in MODES {
            let map = map_of(&scene, mode);
            let (columns, rows) = scene.size;
            let whole = window(&map, &picture, scene.size, (0, 0));
            let (cut_x, cut_y) = (columns * 5 / 9, rows * 2 / 7);
            for (x0, y0, x1, y1) in [(0, 0, cut_x, cut_y), (cut_x, 0, columns, cut_y), (0, cut_y, cut_x, rows), (cut_x, cut_y, columns, rows)] {
                let part = window(&map, &picture, (x1 - x0, y1 - y0), (x0 as i32, y0 as i32));
                for y in y0..y1 {
                    for x in x0..x1 {
                        assert_eq!(
                            part[((y - y0) * (x1 - x0) + x - x0) as usize],
                            whole[(y * columns + x) as usize],
                            "{}-{mode_name} at ({x}, {y})",
                            scene.name,
                        );
                    }
                }
            }
        }
    }
}

// ---- R1 by hand ----

fn one_map(inverse: [f64; 9], mode: ResampleMode, size: (u32, u32)) -> ResampleMap {
    ResampleMap::new(inverse, 1.0, mode, size.0, size.1).expect("a map that lands")
}

#[test]
fn a_whole_pixel_move_copies_words_even_with_no_alpha() {
    let mut picture = Picture::filled(4, 2, 0xff00_0000);
    // A colour under no alpha: a copy keeps it, a blend could not.
    picture.put(1, 0, 0x00ab_cdef);
    picture.put(2, 1, 0x7f12_3456);
    for (mode, _) in MODES {
        let map = one_map(affine(1.0, 0.0, 1.0, 0.0, 1.0, -1.0), mode, (4, 3));
        // Pixel (x, y) is the source's (x + 1, y − 1).
        let out = window(&map, &picture, (4, 3), (0, 0));
        assert_eq!(out[0..4], [0, 0, 0, 0]);
        assert_eq!(out[4..8], [0x00ab_cdef, 0xff00_0000, 0xff00_0000, 0]);
        assert_eq!(out[8..12], [0xff00_0000, 0x7f12_3456, 0xff00_0000, 0]);
    }
}

#[test]
fn one_word_everywhere_resamples_to_that_word() {
    let word = 0x80c0_4020;
    let picture = Picture::filled(40, 40, word);
    for scene in [affine(0.8 / 1.3, -0.6 / 1.3, 18.0, 0.6 / 1.3, 0.8 / 1.3, 6.0), affine(2.5, 0.0, 4.0, 0.0, 2.5, 4.0)] {
        for (mode, mode_name) in MODES {
            let out = window(&one_map(scene, mode, (12, 12)), &picture, (12, 12), (0, 0));
            assert!(out.iter().all(|&w| w == word), "{mode_name}: {out:x?}");
        }
    }
}

#[test]
fn a_tent_weighs_by_distance_and_by_alpha() {
    // Shifted a quarter pixel: u = 0.25, so source 0 is 0.25 px away and
    // source 1 0.75 — weights rnd((1 − 0.25) · 2^8) = 192 and 64, rows
    // 256 and 0. Red opaque, blue at alpha 51:
    //   α   = (255·192 + 51·64) / 256          = 204
    //   red = 255·255·192 / (255·192 + 51·64)  = 239.06 → 239
    //   blue = 255·51·64 / 52224               = 15.94  → 16
    let mut picture = Picture::filled(2, 1, 0xff00_00ff);
    picture.put(1, 0, 0x33ff_0000);
    let map = one_map(affine(1.0, 0.0, 0.25, 0.0, 1.0, 0.0), ResampleMode::Blend, (1, 1));
    assert_eq!(window(&map, &picture, (1, 1), (0, 0)), [0xcc10_00ef]);
    // Both opaque: red 255·192/256 = 191.25 → 191, blue 63.75 → 64.
    picture.put(1, 0, 0xffff_0000);
    assert_eq!(window(&map, &picture, (1, 1), (0, 0)), [0xff40_00bf]);
}

// Bilinear is the tent at its floor: twice smaller across, output pixel 1's
// centre lands at u = 2.5, so a floor of 1 weighs source 2 and 3 each half
// (rnd((1 − 0.5) · 2^8) = 128) and nothing past them — red (100 + 200) / 2
// = 150 —, where Blend's tent, two wide, weighs sources 1 to 4 by 128,
// 384, 384 and 128 — (0 + 100·3 + 200·3 + 250) / 8 = 143.75 → 144. Down
// the rows the map moves nothing, so both read row 0 alone.
#[test]
fn a_bilinear_reduction_weighs_the_two_words_round_the_centre_a_side() {
    let mut picture = Picture::filled(8, 1, 0xff00_0000);
    for (x, red) in [(2, 100), (3, 200), (4, 250)] {
        picture.put(x, 0, 0xff00_0000 | red);
    }
    let halved = affine(2.0, 0.0, 0.0, 0.0, 1.0, 0.0);
    let pixel_one = |mode| window(&one_map(halved, mode, (4, 1)), &picture, (4, 1), (0, 0))[1];
    assert_eq!(pixel_one(ResampleMode::Bilinear), 0xff00_0096);
    assert_eq!(pixel_one(ResampleMode::Blend), 0xff00_0090);
}

// Where a pixel spans no more than the floor, the tent is the floor's in
// either mode: an enlargement and a sub-pixel move are Blend's to the byte.
#[test]
fn a_bilinear_enlargement_is_blend_s() {
    let picture = fixture();
    for scene in scenes().into_iter().filter(|scene| ["enlarge", "nudge"].contains(&scene.name)) {
        assert_eq!(
            window(&map_of(&scene, ResampleMode::Bilinear), &picture, scene.size, (0, 0)),
            window(&map_of(&scene, ResampleMode::Blend), &picture, scene.size, (0, 0)),
            "{}",
            scene.name,
        );
    }
}

#[test]
fn words_with_no_alpha_blend_to_nothing() {
    // A checkerboard of two, so no reach is one word and the tent runs.
    let mut picture = Picture::filled(6, 6, 0x0011_2233);
    for y in 0..6 {
        for x in (y % 2..6).step_by(2) {
            picture.put(x, y, 0x0044_5566);
        }
    }
    let map = one_map(affine(0.5, 0.0, 1.0, 0.0, 0.5, 1.0), ResampleMode::Blend, (6, 6));
    assert!(window(&map, &picture, (6, 6), (0, 0)).iter().all(|&w| w == 0));
}

// A reach of one word blends to that word even with no alpha, where the
// tent alone gives 0, and where no tap weighs anything.
// - Shifted a quarter pixel, output (1, 1) taps source (1, 1) and (2, 1);
//   its reach, a pixel round the centre, is 0..=2 both ways, the rest under
//   no weight. One colour under no alpha everywhere is that word; one other
//   word in the reach, under no weight, and the tent's 0 it is.
// - Under a radius floor of a quarter pixel, four times larger, most output
//   pixels weigh no tap; inside one opaque word, every pixel is that word.
// Nearest reads the one word where a pixel's centre lands, floor(p) a
// side (canvas base, gpu-int-spec-canvas 11-05 21:39), over a picture of
// sixteen words:
// - turned a quarter (x' = 4 − y, y' = x), output (x, y)'s centre lands at
//   (3.5 − y, x + 0.5): the word at (3 − y, x);
// - twice smaller, the centre (2x + 1, 2y + 1) lands on a border both ways
//   and reads right of it and under it;
// - three and a half pixels on, it lands past the picture: nothing.
#[test]
fn nearest_reads_the_word_where_the_centre_lands() {
    let word = |x: u32, y: u32| 0xff00_0000 | (y * 4 + x) * 0x0001_0101;
    let mut picture = Picture::filled(4, 4, 0);
    for y in 0..4 {
        for x in 0..4 {
            picture.put(x, y, word(x, y));
        }
    }
    let nearest = |inverse, size| {
        window(&one_map(inverse, ResampleMode::Nearest, size), &picture, size, (0, 0))
    };
    let turned: Vec<u32> = (0..4).flat_map(|y| (0..4).map(move |x| word(3 - y, x))).collect();
    assert_eq!(nearest(affine(0.0, -1.0, 4.0, 1.0, 0.0, 0.0), (4, 4)), turned);
    let halved = [word(1, 1), word(3, 1), word(1, 3), word(3, 3)];
    assert_eq!(nearest(affine(2.0, 0.0, 0.0, 0.0, 2.0, 0.0), (2, 2)), halved);
    assert_eq!(nearest(affine(1.0, 0.0, 3.5, 0.0, 1.0, 0.0), (1, 1)), [0]);
}

// 🔬A Nearest move by part of a pixel is R1's copy of the whole-pixel move
// its centres read (resample.rs's nearest_move_made_whole): at every
// quarter of a pixel either way, at the ties and a unit either side of
// them, the words the move as it was asked reads by Nearest, by a copy.
#[test]
fn a_nearest_move_by_part_of_a_pixel_copies_the_words_its_centres_read() {
    let picture = fixture();
    let size = (40, 32);
    let unit = 1.0 / 1_048_576.0;
    let quarters = (-10..=10).map(|quarter| f64::from(quarter) / 4.0);
    let ties = [-0.5 - unit, -0.5 + unit, 0.5 - unit, 0.5 + unit, 1.5 - unit, 1.5 + unit];
    for dx in quarters.chain(ties) {
        for dy in [-1.5, -0.5, -0.25, 0.0, 0.25, 0.5 - unit, 0.5, 0.75] {
            let inverse = affine(1.0, 0.0, 7.0 + dx, 0.0, 1.0, 5.0 + dy);
            let made = one_map(inverse, ResampleMode::Nearest, size);
            let asked = ResampleMap::as_asked(inverse, 1.0, ResampleMode::Nearest, size.0, size.1);
            let asked = asked.expect("a move that lands");
            assert!(made.is_copy(), "({dx}, {dy}): R1's copy");
            let (copied, read) = (window(&made, &picture, size, (0, 0)), window(&asked, &picture, size, (0, 0)));
            assert_eq!(copied, read, "({dx}, {dy})");
        }
    }
}

// A steep homography's centres land where its doubles put them, though
// g = −1/16 is past an i32 at Q.36 and takes a shift: w = 1 − X/16 at
// centre X = x + 0.5, so u = X / w lands at 0.52, 1.66, 2.96, 4.48, 6.26,
// 8.38, 10.95 and 14.12 — each a 30th of a pixel or more off a border —
// and v, with f/i and d/g both a half, at 0.5.
#[test]
fn nearest_reads_where_a_steep_homography_s_centres_land() {
    let word = |x: u32| 0xff00_0000 | x * 0x0001_0101;
    let mut picture = Picture::filled(16, 1, 0);
    for x in 0..16 {
        picture.put(x, 0, word(x));
    }
    let inverse = [1.0, 0.0, 0.0, -1.0 / 32.0, 0.0, 0.5, -1.0 / 16.0, 0.0, 1.0];
    let map = one_map(inverse, ResampleMode::Nearest, (8, 1));
    let landed: Vec<u32> = [0, 1, 2, 4, 6, 8, 10, 14].into_iter().map(word).collect();
    assert_eq!(window(&map, &picture, (8, 1), (0, 0)), landed);
}

// g and h held coarser with the shift taking them back are the same w and
// the same Jacobian — rnd(P · 2^k g, 32) is rnd(P · g, 32 − k) — so the
// same bytes in every mode.
#[test]
fn a_shift_is_the_same_map_held_coarser() {
    let picture = fixture();
    let scene = scenes().into_iter().find(|scene| scene.name == "steep").expect("steep");
    for (mode, mode_name) in MODES {
        let map = map_of(&scene, mode);
        let coarser = map.coarser(3).expect("g and h whole at Q.31");
        assert_ne!(coarser.words(), map.words(), "{mode_name}");
        let by = |map| window(&map, &picture, scene.size, (0, 0));
        assert_eq!(by(coarser), by(map), "{mode_name}");
    }
}

// Enlarged on the axes, Nearest is what Pick picks — what the screen
// showed by Pick before canvas base gave it Nearest: a pixel's preimage is
// cut at most once a side, and the longer part holds its centre. The
// enlarge scene lands no centre on a border, so Pick breaks no tie.
#[test]
fn an_enlargement_on_the_axes_picks_what_is_nearest() {
    let picture = fixture();
    let scene = scenes().into_iter().find(|scene| scene.name == "enlarge").expect("enlarge");
    let by = |mode| window(&map_of(&scene, mode), &picture, scene.size, (0, 0));
    assert_eq!(by(ResampleMode::Nearest), by(ResampleMode::Pick));
}

#[test]
fn a_reach_of_one_word_blends_to_that_word_whatever_the_taps_weigh() {
    // Blend's tent, and Bilinear's: a floor of a pixel or less is summed in
    // words of its own (resample.wgsl's resample_bilinear), the same rule.
    for mode in [ResampleMode::Blend, ResampleMode::Bilinear] {
        let clear = 0x00ab_cdef;
        let mut picture = Picture::filled(4, 3, clear);
        let quarter = one_map(affine(1.0, 0.0, 0.25, 0.0, 1.0, 0.0), mode, (4, 3));
        assert_eq!(window(&quarter, &picture, (1, 1), (1, 1)), [clear], "{mode:?}");
        picture.put(0, 0, 0x0012_3456);
        assert_eq!(window(&quarter, &picture, (1, 1), (1, 1)), [0], "{mode:?}");
        let word = 0xff40_8020;
        let enlarge = affine(0.25, 0.0, 4.0, 0.0, 0.25, 4.0);
        let thin = ResampleMap::new(enlarge, 0.25, mode, 8, 8).expect("a map");
        let out = window(&thin, &Picture::filled(12, 12, word), (8, 8), (0, 0));
        assert!(out.iter().all(|&w| w == word), "{mode:?} {out:x?}");
    }
}

#[test]
fn pick_takes_the_word_covering_most_and_the_first_met_on_a_tie() {
    // Halving: output (0, 0) is source 0..2 × 0..2, each pixel a quarter.
    let (a, b, c) = (0xff00_00ffu32, 0xff00_ff00u32, 0xffff_0000u32);
    let halve = one_map(affine(2.0, 0.0, 0.0, 0.0, 2.0, 0.0), ResampleMode::Pick, (1, 1));
    let block = |words: [u32; 4]| {
        let mut picture = Picture::filled(2, 2, 0);
        picture.pixels.copy_from_slice(&words);
        window(&halve, &picture, (1, 1), (0, 0))[0]
    };
    assert_eq!(block([a, a, a, b]), a);
    assert_eq!(block([b, a, a, a]), a);
    assert_eq!(block([a, b, c, c]), c);
    // Two and two: the one met first, row by row.
    assert_eq!(block([b, a, a, b]), b);
    assert_eq!(block([a, b, b, a]), a);
}

#[test]
fn a_homography_at_its_horizon_is_outside() {
    // w = (63x − 31) / 2048: 1 at the right edge of 33 columns, exactly
    // 2^-12 at pixel 0's centre, where W = 2^25 — outside, though the
    // point it would map to, (2047.5, 0.5), is in the source and its tent
    // all one word. Pixel 1 is in. The second row is the third, so v stays
    // at 0.5.
    let word = 0xff20_4080;
    let picture = Picture::filled(2100, 3, word);
    let (g, i) = (63.0 / 2048.0, -31.0 / 2048.0);
    let map = one_map([1.0, 0.0, 0.0, g, 0.0, i, g, 0.0, i], ResampleMode::Blend, (33, 1));
    assert_eq!(window(&map, &picture, (2, 1), (0, 0)), [0, word]);
}

#[test]
fn a_projection_past_an_i64_is_outside() {
    // w = (23x − 11) / 1024 over 45 columns is 2^-11 at pixel 0, inside,
    // but c = 2^40 px puts its point at 2^51 px: rnd(N · r, 42) is
    // 2^67 + 2^26, past an i64. Its low 64 bits alone would be 2^26 —
    // (1023.5, 0.5), a point in the source.
    let word = 0xff20_4080;
    let picture = Picture::filled(2100, 3, word);
    let (g, i) = (23.0 / 1024.0, -11.0 / 1024.0);
    let far = (1u64 << 40) as f64;
    let map = one_map([1.0, 0.0, far, g, 0.0, i, g, 0.0, i], ResampleMode::Blend, (45, 1));
    assert_eq!(window(&map, &picture, (1, 1), (0, 0)), [0]);
}

#[test]
fn a_subsample_past_2_to_the_31_votes_for_nothing() {
    // w = (11x − 5) / 512 over 47 columns is 2^-10 at pixel 0, where
    // a = 128 and c = −64 make u = −0.5 and du/dx = 128 · 1024 = 2^17 px:
    // the sixteen columns of subsamples land 4096 px apart, from −61440 to
    // 61440. Four land in the source (4096 … 28672), four more past −2^15
    // px — nothing, though their low 32 bits would wrap into the source
    // and tie the vote. With dv/dy = 0 the rows take 8: 32 of 128 for the
    // word, so nothing wins.
    let word = 0xff20_4080;
    let picture = Picture::filled(32768, 2, word);
    let (g, i) = (11.0 / 512.0, -5.0 / 512.0);
    let map = one_map([128.0, 0.0, -64.0, g, 0.0, i, g, 0.0, i], ResampleMode::Pick, (47, 1));
    assert_eq!(window(&map, &picture, (1, 1), (0, 0)), [0]);
}

#[test]
fn a_half_pixel_move_is_not_a_copy() {
    // c = 0.5: the tent sits on the edge between the two, 128 each —
    // red 255·128/256 = 127.5 rounds up. The same down the rows with f.
    let (red, blue) = (0xff00_00ffu32, 0xffff_0000u32);
    let mut across = Picture::filled(2, 1, red);
    across.put(1, 0, blue);
    let map = one_map(affine(1.0, 0.0, 0.5, 0.0, 1.0, 0.0), ResampleMode::Blend, (1, 1));
    assert_eq!(window(&map, &across, (1, 1), (0, 0)), [0xff80_0080]);
    let mut down = Picture::filled(1, 2, red);
    down.put(0, 1, blue);
    let map = one_map(affine(1.0, 0.0, 0.0, 0.0, 1.0, 0.5), ResampleMode::Blend, (1, 1));
    assert_eq!(window(&map, &down, (1, 1), (0, 0)), [0xff80_0080]);
}

#[test]
fn a_tent_weight_on_a_half_rounds_up() {
    // f = 2^-9 px puts v at 128 in Q.16: rows weigh rnd(65408, 8) = 256
    // and rnd(128, 8) = 1, both halves. Red over blue:
    //   red 255·256/257 = 254.0, blue 255/257 = 0.99 → 1.
    let (red, blue) = (0xff00_00ffu32, 0xffff_0000u32);
    let mut down = Picture::filled(1, 2, red);
    down.put(0, 1, blue);
    let nudge = 1.0 / 512.0;
    let map = one_map(affine(1.0, 0.0, 0.0, 0.0, 1.0, nudge), ResampleMode::Blend, (1, 1));
    assert_eq!(window(&map, &down, (1, 1), (0, 0)), [0xff01_00fe]);
    let mut across = Picture::filled(2, 1, red);
    across.put(1, 0, blue);
    let map = one_map(affine(1.0, 0.0, nudge, 0.0, 1.0, 0.0), ResampleMode::Blend, (1, 1));
    assert_eq!(window(&map, &across, (1, 1), (0, 0)), [0xff01_00fe]);
}

#[test]
fn a_tent_at_its_ceiling_lays_what_the_taps_alike_weighed() {
    // Sixteen times smaller, the radius at its ceiling: u = v = 23.5, so
    // sources 8..=39 weigh 256k + 128 an axis (k = 0..=15 out from the
    // centre, twice) — 65536 an axis, 2^32 in all, the most a tent holds.
    // One opaque word over another, halved at row 24: the taps read the
    // upper alone for sixteen rows of them, 2^31 of the weight, before the
    // first that reads the lower — where what they weighed is laid down as
    // the upper's, sums past a word (its alpha's 255·2^31, a channel's that
    // by its byte). A half each, every channel is the two's mean:
    //   red c0 and 40 → 80, green 40 and 80 → 60, blue 20 and 60 → 40.
    // Across, the one reads alone for sixteen taps of the first row only.
    let (upper, lower) = (0xff20_40c0u32, 0xff60_8040u32);
    let map = one_map(affine(16.0, 0.0, 16.0, 0.0, 16.0, 16.0), ResampleMode::Blend, (1, 1));
    let mut down = Picture::filled(48, 48, upper);
    let mut across = Picture::filled(48, 48, upper);
    for at in 0..48 {
        for far in 24..48 {
            down.put(at, far, lower);
            across.put(far, at, lower);
        }
    }
    assert_eq!(window(&map, &down, (1, 1), (0, 0)), [0xff40_6080]);
    assert_eq!(window(&map, &across, (1, 1), (0, 0)), [0xff40_6080]);
}

/// Opaque word `n` of a run no two of which match.
fn token(n: u32) -> u32 {
    0xff00_0000 | (n * 0x0010_3050)
}

#[test]
fn sixteen_words_fill_the_slots_and_a_seventeenth_evicts() {
    // A quarter of four by four, every word once: sixteen slots hold them
    // all, the tie goes to the one met first.
    let mut picture = Picture::filled(4, 4, 0);
    for n in 0..16 {
        picture.put(n % 4, n / 4, token(n + 1));
    }
    let quarter = one_map(affine(4.0, 0.0, 0.0, 0.0, 4.0, 0.0), ResampleMode::Pick, (1, 1));
    assert_eq!(window(&quarter, &picture, (1, 1), (0, 0)), [token(1)]);
    // Four by five, row by row: sixteen words, then the seventeenth three
    // times and the first again. The seventeenth takes the lightest slot
    // (the first, lowest index), the first comes back in the next; the
    // recount gives 3, 2 and 1s.
    let mut picture = Picture::filled(4, 5, 0);
    let order = (1..=16).chain([17, 17, 17, 1]);
    for (n, word) in order.enumerate() {
        picture.put(n as u32 % 4, n as u32 / 4, token(word));
    }
    let map = one_map(affine(4.0, 0.0, 0.0, 0.0, 5.0, 0.0), ResampleMode::Pick, (1, 1));
    assert_eq!(window(&map, &picture, (1, 1), (0, 0)), [token(17)]);
    // Six by three: sixteen words, then the sixteenth and the fifteenth
    // again. The sixteenth has a slot of its own, so nothing is evicted and
    // the tie of two goes to the fifteenth, met first.
    let mut picture = Picture::filled(6, 3, 0);
    let order = (1..=16).chain([16, 15]);
    for (n, word) in order.enumerate() {
        picture.put(n as u32 % 6, n as u32 / 6, token(word));
    }
    let map = one_map(affine(6.0, 0.0, 0.0, 0.0, 3.0, 0.0), ResampleMode::Pick, (1, 1));
    assert_eq!(window(&map, &picture, (1, 1), (0, 0)), [token(15)]);
}

#[test]
fn a_sixteen_times_reduction_weighs_areas_not_subsamples() {
    // 16 px is the exact path's widest. The preimage [−0.25, 15.75] across
    // covers column 0 by 0.75 and column 16 by 0.25: A (column 0) has 0.75,
    // B (columns 1 and 16) 1.25 — B. Subsampled, columns 0 … 15 would get
    // 16 votes each and the tie go to A, met first. The same on its side.
    let (a, b) = (token(1), token(2));
    let mut picture = Picture::filled(17, 17, 0);
    for y in 0..17 {
        for x in 0..17 {
            let word = match x {
                0 => a,
                1 | 16 => b,
                _ => token(x + 1),
            };
            picture.put(x, y, word);
        }
    }
    let across = one_map(affine(16.0, 0.0, 0.25, 0.0, 16.0, 0.0), ResampleMode::Pick, (1, 1));
    assert_eq!(window(&across, &picture, (1, 1), (0, 0)), [b]);
    // A quarter turn: u follows y, v follows x — still axis-aligned.
    let turned = one_map(affine(0.0, 16.0, 0.25, 16.0, 0.0, 0.0), ResampleMode::Pick, (1, 1));
    assert_eq!(window(&turned, &picture, (1, 1), (0, 0)), [b]);
}

#[test]
fn each_axis_steps_by_its_own_column_of_the_map() {
    // Seventeen times along x, past the exact path: x steps 16 px (capped)
    // and takes sixteen subsamples, landing on columns ⌊17(2k+1)/32⌋ — all
    // but 8. Eight would land on the odd ones, ⌊17(2k+1)/16⌋. A on 1, 3, 5,
    // 7 and 9, B elsewhere: sixteen give B 11 to 5, eight would give A 5 to
    // 3. y steps 1 px and takes eight, all on the one row.
    let (a, b) = (token(1), token(2));
    let stripe = |k: u32| if k < 10 && k % 2 == 1 { a } else { b };
    let mut across = Picture::filled(17, 1, 0);
    for x in 0..17 {
        across.put(x, 0, stripe(x));
    }
    let map = one_map(affine(17.0, 0.0, 0.0, 0.0, 1.0, 0.0), ResampleMode::Pick, (1, 1));
    assert_eq!(window(&map, &across, (1, 1), (0, 0)), [b]);
    // A homography whose x runs down the rows: x's step is dv/dx = 17, and
    // du/dy = 1/4 is y's. g = 2^-30 keeps it off the affine path while its
    // Jacobian rounds to the affine one's.
    let mut down = Picture::filled(1, 17, 0);
    for y in 0..17 {
        down.put(0, y, stripe(y));
    }
    let g = 1.0 / (1u64 << 30) as f64;
    let map = one_map([0.0, 0.25, 0.375, 17.0, 0.0, 0.0, g, 0.0, 1.0], ResampleMode::Pick, (1, 1));
    assert_eq!(window(&map, &down, (1, 1), (0, 0)), [b]);
}

#[test]
fn a_preimage_under_a_pixel_still_votes() {
    // Along x the source runs (0.35, −0.35), along y barely (0.01, 0.01): a
    // sliver centred at (1.01, 1.08), just right of and below the corner of
    // four words — in the bottom right one. Eight by eight subsamples: the
    // four left of the middle land bottom left, the next two bottom right,
    // the last two top right, so bottom left wins 32 to 16 and 16. The
    // probe still looks one ring out, where the words differ.
    let mut picture = Picture::filled(2, 2, 0);
    picture.pixels.copy_from_slice(&[token(1), token(2), token(3), token(4)]);
    let sliver = one_map(affine(0.35, 0.01, 0.83, -0.35, 0.01, 1.25), ResampleMode::Pick, (1, 1));
    assert_eq!(window(&sliver, &picture, (1, 1), (0, 0)), [token(3)]);
}

// ---- The premultiply ----

/// `words` premultiplied on the GPU (premultiply.wgsl).
pub(crate) fn premultiplied(words: &[u32]) -> Vec<u32> {
    let Rig {
        engine,
        premultiply,
        ..
    } = rig();
    let pixels = storage(engine, words);
    dispatch(premultiply, &[(1, &pixels)], (words.len().div_ceil(64) as u32, 1), words.len())
}

fn rgba([r, g, b, a]: [u32; 4]) -> u32 {
    r | (g << 8) | (b << 16) | (a << 24)
}

#[test]
fn a_premultiplied_byte_rounds_as_skia_does() {
    let cases = [
        // 25728, 12928 and 6528 over 255: 100.4, 50.2, 25.1.
        ([200, 100, 50, 128], [100, 50, 25, 128]),
        // Half a step rounds up: 128 / 255 is 1, where dividing gives 0.
        ([1, 1, 1, 128], [1, 1, 1, 128]),
        // Where the word is opaque, its bytes; 254 · 254 / 255 is 253.0,
        // which the shifted product alone, 252, misses.
        ([255, 0, 128, 255], [255, 0, 128, 255]),
        ([254, 254, 3, 254], [253, 253, 3, 254]),
        // 3 · 85 is 255 exactly; 255 · 85 / 255 is 85; 128 · 85 / 255 is
        // 42.7.
        ([3, 255, 128, 85], [1, 85, 43, 85]),
        // No alpha, no colour.
        ([90, 80, 70, 0], [0, 0, 0, 0]),
    ];
    let words: Vec<u32> = cases.iter().map(|&(straight, _)| rgba(straight)).collect();
    let want: Vec<u32> = cases.iter().map(|&(_, premultiplied)| rgba(premultiplied)).collect();
    assert_eq!(premultiplied(&words), want);
}

/// Every alpha (outer) by every byte c (inner) as R c, G 255 − c, B 7c mod
/// 256 — the words of the ledger row the app's own premultiply pins too
/// (test/core/the_small_shared_laws_test.dart).
fn every_byte_by_every_alpha() -> Vec<u32> {
    (0..256u32)
        .flat_map(|alpha| (0..256u32).map(move |c| rgba([c, 255 - c, (7 * c) % 256, alpha])))
        .collect()
}

// The GPU shows the bytes the app shows: one ledger row, pinned here and by
// premultiplyRgbaInPlace, so the two are one law by the ledger with no CPU
// copy in the engine.
#[test]
fn every_device_premultiplies_as_the_app_does() {
    assert_pinned("surface/premultiply", &bytes(&premultiplied(&every_byte_by_every_alpha())));
}

// ---- The pool's pages ----

// A pass reads the pages it binds, the k-th by its k, and nothing of a page
// of the pool it binds none of: the table holds NO_PAGE for it, and
// page_word reads 0 there. Here pool page 3 is bound first and page 1
// second.
#[test]
fn a_pass_reads_the_pages_it_binds_and_nothing_else() {
    let engine = first_engine();
    let pages = Pages::new(engine, Own { storage: 2, uniform: 0 }, 2).expect("a page to bind");
    let table: Vec<u32> = page_table(&[3, 1], 4).collect();
    assert_eq!(table, [NO_PAGE, 1, NO_PAGE, 0]);
    let source = pages.source();
    let kernel = [
        "@group(0) @binding(0) var<storage, read> asks: array<u32>;",
        "@group(0) @binding(1) var<storage, read_write> got: array<u32>;",
        &source,
        "@compute @workgroup_size(1)",
        "fn read_pages(@builtin(global_invocation_id) at: vec3<u32>) {",
        "  got[at.x] = page_word(asks[at.x * 2u], asks[at.x * 2u + 1u]);",
        "}",
    ];
    let reader = pipeline(engine, &kernel, "read_pages");
    let asks = storage(engine, &[table[3], 2, table[1], 1, table[0], 0, table[2], 1]);
    let got = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("page words"),
        size: 16,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    });
    let (third, first) = (storage(engine, &[30, 31, 32]), storage(engine, &[10, 11]));
    let mut bound = whole(&[(0, &asks), (1, &got)]);
    bound.extend(pages.entries([&third, &first]));
    encode(engine, &[Encoded { pipeline: &reader, bound, groups: flat((4, 1)) }]);
    let words: Vec<u32> = read_buffer(engine, &got)
        .chunks_exact(4)
        .map(|word| u32::from_le_bytes(word.try_into().unwrap()))
        .collect();
    assert_eq!(words, [32, 11, 0, 0]);
}

// A pass puts on the pages it binds, the k-th by its k, and nowhere for a
// page of the pool it binds none of. Here pool page 2 is bound first and
// page 0 second, and the blank binding past them is one buffer many times.
#[test]
fn a_pass_puts_on_the_pages_it_binds_and_nowhere_else() {
    let engine = first_engine();
    let own = Own { storage: 1, uniform: 0 };
    let pages = Pages::writable(engine, own, 1, usize::MAX).expect("a page to bind");
    let table: Vec<u32> = page_table(&[2, 0], 3).collect();
    assert_eq!(table, [1, NO_PAGE, 0]);
    let source = pages.source();
    let kernel = [
        "@group(0) @binding(0) var<storage, read> asks: array<u32>;",
        &source,
        "@compute @workgroup_size(1)",
        "fn put_pages(@builtin(global_invocation_id) at: vec3<u32>) {",
        "  let ask = at.x * 3u;",
        "  page_put(asks[ask], asks[ask + 1u], asks[ask + 2u]);",
        "}",
    ];
    let putter = pipeline(engine, &kernel, "put_pages");
    // A word on page 0, one on page 2, and one on page 1, bound by none.
    let asks = storage(engine, &[table[0], 1, 7, table[2], 0, 9, table[1], 2, 8]);
    let page = |words: &[u32]| {
        let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
        engine.filled("page", &bytes, wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC)
    };
    let (zeroth, second) = (page(&[1, 2, 3]), page(&[4, 5, 6]));
    let mut bound = whole(&[(0, &asks)]);
    bound.extend(pages.entries([&second, &zeroth]));
    encode(engine, &[Encoded { pipeline: &putter, bound, groups: flat((3, 1)) }]);
    let words = |buffer| -> Vec<u32> {
        read_buffer(engine, buffer)
            .chunks_exact(4)
            .map(|word| u32::from_le_bytes(word.try_into().unwrap()))
            .collect()
    };
    assert_eq!((words(&zeroth), words(&second)), (vec![1, 7, 3], vec![9, 5, 6]));
}

// Tiles in their order are cut where the next would bring a run past the
// pages a pass binds or the tiles it takes. Tiles on pages 0, 1, 0, 2, 2, 1
// at two pages and three tiles a pass are the runs 0..3, on pages 0 and
// 1, and 3..6, on 2 and 1; at one page a pass, five runs; at three pages
// and two tiles, the tiles alone cut them: 0..2, 2..4 and 4..6.
#[test]
fn runs_cut_where_the_next_tile_would_take_a_pass_past_its_room() {
    let pages = [0, 1, 0, 2, 2, 1].map(Some);
    let two_by_three = [(0..3, vec![0, 1]), (3..6, vec![2, 1])];
    assert_eq!(runs(pages.into_iter(), None, 2, 3), two_by_three);
    let one_a_pass =
        [(0..1, vec![0]), (1..2, vec![1]), (2..3, vec![0]), (3..5, vec![2]), (5..6, vec![1])];
    assert_eq!(runs(pages.into_iter(), None, 1, 6), one_a_pass);
    let two_a_pass = [(0..2, vec![0, 1]), (2..4, vec![0, 2]), (4..6, vec![2, 1])];
    assert_eq!(runs(pages.into_iter(), None, 3, 2), two_a_pass);
}

// A tile on no page adds none to its run: tiles on none, 0, none, 1, none
// at one page a pass are the runs 0..3, on page 0, and 3..5, on 1; at two
// tiles a pass the first run is of tiles on none alone, and binds none.
#[test]
fn a_tile_on_no_page_takes_its_place_in_a_run_and_binds_none() {
    let pages = [None, Some(0), None, Some(1), None];
    let one_a_pass = [(0..3, vec![0]), (3..5, vec![1])];
    assert_eq!(runs(pages.into_iter(), None, 1, 6), one_a_pass);
    let pages = [None, None, Some(0), None];
    let two_a_pass = [(0..2, vec![]), (2..4, vec![0])];
    assert_eq!(runs(pages.into_iter(), None, 1, 2), two_a_pass);
}

// Under a selection a run reaches no more tile rows than it takes tiles,
// lowest to highest, as a pass holds a tile row of the mask a tile: tiles
// on rows 0, 0, 5, 6, 6 at three a pass are the runs 0..2 and 2..5, where
// by their count alone they are 0..3 and 3..5; rows -2 and 1 at three are
// a run each, and a run that leaves its first row keeps it — rows 0, 5, 1
// at two are three runs.
#[test]
fn runs_under_a_selection_reach_no_more_tile_rows_than_tiles() {
    let none = |count| std::iter::repeat_n(None, count);
    let rows = [0, 0, 5, 6, 6];
    assert_eq!(runs(none(5), None, 1, 3), [(0..3, vec![]), (3..5, vec![])]);
    assert_eq!(runs(none(5), Some(rows.as_slice()), 1, 3), [(0..2, vec![]), (2..5, vec![])]);
    assert_eq!(runs(none(2), Some(&[-2, 1][..]), 1, 3), [(0..1, vec![]), (1..2, vec![])]);
    let three = [(0..1, vec![]), (1..2, vec![]), (2..3, vec![])];
    assert_eq!(runs(none(3), Some(&[0, 5, 1][..]), 1, 2), three);
    assert_eq!(runs(none(1), Some(&[7][..]), 1, 1), [(0..1, vec![])]);
}

// ---- A pass's reach ----

#[test]
fn a_plane_past_a_binding_or_a_dispatch_past_its_groups_is_refused() {
    let engine = first_engine();
    let limits = engine.device().limits();
    let room = u64::from(limits.max_storage_buffer_binding_size).min(limits.max_buffer_size);
    let most = limits.max_compute_workgroups_per_dimension;
    let none = std::iter::empty;
    assert!(fits(engine, &[1, room], none()).is_some());
    assert!(fits(engine, &[1, room + 1], none()).is_none());
    assert!(fits(engine, &[], [(most, 1), (1, most)].into_iter()).is_some());
    assert!(fits(engine, &[], [(1, 1), (most + 1, 1)].into_iter()).is_none());
    assert!(fits(engine, &[], [(1, most + 1)].into_iter()).is_none());
}

// A pass takes as many tiles as its binding holds past what it binds of
// its own, a tile's bytes each — at a tile so large, and so placed, that
// the binding ends the pass short of a dispatch's reach and its own bytes
// cost a tile —; a dispatch's reach where a tile takes nothing of it; and
// none, refused, where one tile does not fit.
#[test]
fn a_pass_takes_the_tiles_its_binding_holds_past_its_own() {
    let engine = first_engine();
    let limits = engine.device().limits();
    let room = u64::from(limits.max_storage_buffer_binding_size).min(limits.max_buffer_size);
    let reach = u64::from(limits.max_compute_workgroups_per_dimension);
    let fixed = 4096;
    let per_tile = (room / reach + 1..)
        .find(|&per_tile| room % per_tile < fixed)
        .expect("a tile whose bytes leave less than its own over");
    let most = tiles_a_pass(engine, per_tile, fixed).expect("a tile fits") as u64;
    assert_eq!(most, (room - fixed) / per_tile);
    assert!(most < room / per_tile, "{most} of {per_tile} past {fixed} in {room}");
    assert_eq!(tiles_a_pass(engine, 0, fixed), Some(reach as usize));
    assert_eq!(tiles_a_pass(engine, 1, 0), Some(reach as usize));
    assert_eq!(tiles_a_pass(engine, room, 0), Some(1));
    assert!(tiles_a_pass(engine, room, 1).is_none());
}

// A binding holds the rows that fit past a step it may begin short of their
// first; none, refused, where not one row does.
#[test]
fn a_binding_holds_the_rows_that_fit_past_a_step() {
    assert_eq!(rows_a_binding(1_000, 256, 100), Some(7));
    assert_eq!(rows_a_binding(1_056, 256, 100), Some(8));
    assert_eq!(rows_a_binding(356, 256, 100), Some(1));
    assert!(rows_a_binding(355, 256, 100).is_none());
    assert!(rows_a_binding(100, 256, 1).is_none());
    assert_eq!(rows_a_binding(1_000, 256, 0), Some(u64::MAX));
}

// A band grows while what it binds of each plane fits, each counted from
// the multiple of the step its binding begins on — worked by hand: rows of
// 25 words (100 bytes), and of 50 (200).
#[test]
fn a_band_takes_the_rows_every_plane_s_binding_holds() {
    let narrow = |band: Range<u32>| u64::from(band.start) * 25..u64::from(band.end) * 25;
    let wide = |band: Range<u32>| u64::from(band.start) * 50..u64::from(band.end) * 50;
    // Rows 0-9 bind 1,000 bytes from 0. Row 10 begins at byte 1,000, its
    // binding at 768: rows 10-13, 632.
    assert_eq!(bands(0..14, 1, (1_000, 256), |band| vec![narrow(band)]), Some(vec![0..10, 10..14]));
    // Four rows a step: 0-7 bind 800, 0-11 would 1,200; from 8, the
    // binding begins at 768, and the last unit is the two rows left.
    assert_eq!(bands(0..14, 4, (1_000, 256), |band| vec![narrow(band)]), Some(vec![0..8, 8..14]));
    // The wider plane bounds them: 0-1 bind 400 of it; 2 begins at byte
    // 400, bound from 256 (344); 3 at 600, from 512 (288).
    let both = |band: Range<u32>| vec![narrow(band.clone()), wide(band)];
    assert_eq!(bands(0..4, 1, (500, 256), both), Some(vec![0..2, 2..3, 3..4]));
    // A plane a band reads nothing of binds a word.
    assert_eq!(bands(0..3, 1, (4, 256), |_| vec![0..0]), Some(vec![0..3]));
    assert!(bands(0..4, 1, (99, 256), |band| vec![narrow(band)]).is_none());
    assert_eq!(last_error(), "a row of a pass binds 100 bytes, past a binding of 99");
    assert!(bands(0..8, 4, (399, 256), |band| vec![narrow(band)]).is_none());
    assert_eq!(last_error(), "4 rows of a pass bind 400 bytes, past a binding of 399");
}

/// A kernel of its own for a test: no other asks for these sources, so the
/// engine has none of it till the test does.
fn a_kernel_named(name: &str) -> String {
    let body = "override lit: bool = true;\n@compute @workgroup_size(1)\nfn main() { _ = lit; }";
    format!("// {name}\n{body}\n")
}

/// How many kernels this thread has waited on a compile of.
fn waited_here() -> u64 {
    super::gpu_engine_kernels_built_here()
}

// 🚨The engine compiles a kernel once (gpu-canonical-store ④, 2026-11-11;
// `Kernels` in device.rs has why): who asks again has the same pipeline,
// and waits on no compile.
#[test]
fn a_kernel_the_engine_has_is_the_same_one_and_no_ones_wait() {
    let engine = first_engine();
    let source = a_kernel_named("asked for twice");
    let before = waited_here();
    let first = pipeline(engine, &[&source], "main");
    assert_eq!(waited_here() - before, 1, "⛔CONTROL: the first to ask waits for its compile");
    let again = pipeline(engine, &[&source], "main");
    assert_eq!(waited_here() - before, 1, "who asks again waits on none");
    assert!(first == again, "and has the pipeline the first has");
}

// What a kernel is compiled of is all of it: other constants — one of
// another value too —, other sources, or its workgroup memory left as the
// device hands it, are other kernels.
#[test]
fn a_kernel_of_other_sources_constants_or_memory_is_another() {
    let engine = first_engine();
    let source = a_kernel_named("of its own");
    let plain = pipeline(engine, &[&source], "main");
    let before = waited_here();
    let unlit = super::pipeline_with(engine, &[&source], "main", &[("lit", 0.0)]);
    let lit = super::pipeline_with(engine, &[&source], "main", &[("lit", 1.0)]);
    let unzeroed = super::pipeline_unzeroed(engine, &[&source], "main", &[]);
    let other = pipeline(engine, &[&source, "// and a line more"], "main");
    assert_eq!(waited_here() - before, 4, "each is compiled");
    let all = [&plain, &unlit, &lit, &unzeroed, &other];
    for (at, one) in all.iter().enumerate() {
        for another in &all[at + 1..] {
            assert!(one != another, "each is a kernel of its own");
        }
    }
    assert!(unlit == super::pipeline_with(engine, &[&source], "main", &[("lit", 0.0)]));
}

// Asked for by two at once, a kernel is compiled by one and waited for by
// the other: what a pen put down finds, where the list the app compiles
// ahead is at the stroke's own kernels. ↩️The two were held behind the
// engine's one thread for compiling till 2026-11-13; each asks on a thread
// of its own now (`CompilerTurn`, in `device.rs`), at once.
#[test]
fn two_that_ask_for_a_kernel_at_once_have_the_one() {
    let engine = first_engine();
    let source = a_kernel_named("asked for by two at once");
    let at_once = std::sync::Barrier::new(2);
    let (first, second) = std::thread::scope(|scope| {
        let ask = || {
            scope.spawn(|| {
                at_once.wait();
                pipeline(engine, &[&source], "main")
            })
        };
        let (first, second) = (ask(), ask());
        (first.join().expect("the first"), second.join().expect("the second"))
    });
    assert!(first == second, "each compiled its own");
}

// 🚨A cell being made holds up no other that comes for it
// (the-ui-thread-never-enters-the-driver, 2026-11-14; `kept_or_made` has
// why): the other makes its own meanwhile, and the first through is the
// one both have.
#[test]
fn a_cell_being_made_holds_up_no_other_that_comes_for_it() {
    let kept = &OnceLock::new();
    let (let_go, released) = std::sync::mpsc::channel::<()>();
    let (began, begun) = std::sync::mpsc::channel();
    std::thread::scope(|scope| {
        let slow = scope.spawn(move || {
            *super::kept_or_made(kept, move || {
                let _ = began.send(());
                let _ = released.recv_timeout(std::time::Duration::from_secs(20));
                "the slow one's"
            })
        });
        begun.recv().expect("the slow one began");
        assert_eq!(*super::kept_or_made(kept, || "the other's"), "the other's");
        let _ = let_go.send(());
        assert_eq!(slow.join().expect("the slow one made its own"), "the other's");
    });
}

// Each pass's words on the plan where a uniform binding may start, and the
// last with the room its binding takes past it: a pile's run and a blur's
// dispatch bind 16 bytes at their start, of two words (`passes_on_the_plan`).
#[test]
fn the_passes_on_a_plan_start_where_a_binding_may_and_leave_the_last_its_room() {
    let engine = first_engine();
    let stride = engine.device().limits().min_uniform_buffer_offset_alignment as usize / 4;
    let (before, passes) = (3, [[1, 2], [3, 4]]);
    let mut words = vec![7; 5];
    let starts = passes_on_the_plan(engine, before, &mut words, passes);
    assert_eq!(starts.len(), passes.len());
    for (&at, pass) in starts.iter().zip(passes) {
        assert_eq!(at % stride, 0, "{at} is no uniform's start");
        assert_eq!(words[at - before..][..2], pass);
    }
    let last = starts.last().expect("a last pass");
    assert!(before + words.len() >= last + 16 / 4, "no room for the last pass's binding");
}
