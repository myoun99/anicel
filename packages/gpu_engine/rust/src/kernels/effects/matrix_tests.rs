//! The colour matrix on a real GPU, checked against sums worked out by hand
//! from matrix.wgsl's head and against the ledger — never against a CPU
//! copy of the formula (`kernels/mod.rs` has why). The matrices are the
//! app's to make; these are made to put one question each, their
//! multipliers and translations exact in Q.16 so a hand sum is the sum.

use std::sync::OnceLock;

use super::tests::{rgba, run_cases};
use super::{MATRIX_WGSL, MATRIX_WORDS, matrix_words};
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::composite::tests::mix;
use crate::kernels::shared::{ISQRT_WGSL, pipeline};
use crate::testing::{assert_pinned, first_engine};

pub(crate) type Matrix = [f64; MATRIX_WORDS];

/// matrix_cases.wgsl's entry points.
const ENTRIES: [&str; 3] = ["run_matrices", "run_matrices_widened", "run_matrices_16"];

/// The matrix's cases at entry point `ENTRIES[entry]`, compiled once for
/// the whole test process.
fn compiled(entry: usize) -> &'static wgpu::ComputePipeline {
    static PIPELINES: [OnceLock<wgpu::ComputePipeline>; 3] = [const { OnceLock::new() }; 3];
    PIPELINES[entry].get_or_init(|| {
        let sources = [ISQRT_WGSL, BLEND_WGSL, MATRIX_WGSL, include_str!("matrix_cases.wgsl")];
        pipeline(first_engine(), &sources, ENTRIES[entry])
    })
}

fn tables(matrices: &[Matrix]) -> Vec<u32> {
    matrices
        .iter()
        .flat_map(|matrix| matrix_words(matrix).expect("a matrix in range"))
        .collect()
}

/// Each pixel through its matrix of `matrices` on the GPU — `(matrix,
/// texel)` a case — and the words that came out.
fn through(matrices: &[Matrix], cases: &[(usize, u32)]) -> Vec<u32> {
    through_at(0, matrices, cases)
}

/// [`through`] at entry point `ENTRIES[entry]` — the widened one's words
/// as the bytes' are.
fn through_at(entry: usize, matrices: &[Matrix], cases: &[(usize, u32)]) -> Vec<u32> {
    let words: Vec<u32> = cases
        .iter()
        .flat_map(|&(matrix, texel)| [(matrix * MATRIX_WORDS) as u32, texel])
        .collect();
    run_cases(compiled(entry), &tables(matrices), &words, cases.len())
}

/// Each straight pixel on the 16-bit scale through `matrix` — matrix_16's
/// own cases — and the pixels that came out.
fn each_16(matrix: Matrix, pixels: &[[u32; 4]]) -> Vec<[u32; 4]> {
    let words: Vec<u32> = pixels
        .iter()
        .flat_map(|&[r, g, b, a]| [0, r | (g << 16), b | (a << 16)])
        .collect();
    run_cases(compiled(2), &tables(&[matrix]), &words, pixels.len() * 2)
        .chunks_exact(2)
        .map(|pair| [pair[0] & 0xffff, pair[0] >> 16, pair[1] & 0xffff, pair[1] >> 16])
        .collect()
}

/// Every pixel of `pixels` through `matrix`.
pub(crate) fn each(matrix: Matrix, pixels: &[u32]) -> Vec<u32> {
    let cases: Vec<_> = pixels.iter().map(|&texel| (0, texel)).collect();
    through(&[matrix], &cases)
}

/// Colour rows that scale their own channel by `scale` and add `offset`,
/// the alpha row the identity — Brightness & Contrast's shape.
pub(crate) fn graded(scale: f64, offset: f64) -> Matrix {
    let mut matrix = [0.0; MATRIX_WORDS];
    for row in 0..3 {
        matrix[row * 6] = scale;
        matrix[row * 5 + 4] = offset;
    }
    matrix[18] = 1.0;
    matrix
}

/// `matrix` with row `row` given as `values`.
fn with_row(mut matrix: Matrix, row: usize, values: [f64; 5]) -> Matrix {
    matrix[row * 5..row * 5 + 5].copy_from_slice(&values);
    matrix
}

fn identity() -> Matrix {
    graded(1.0, 0.0)
}

#[test]
fn the_identity_gives_every_pixel_back() {
    let pixels: Vec<u32> = (0..256)
        .map(|v| rgba(v, 255 - v, (v * 7) % 256, (v * 13 + 5) % 256))
        .collect();
    assert_eq!(each(identity(), &pixels), pixels);
}

/// 1.5·c − 63.75, and a half goes up on either side of zero.
#[test]
fn a_scale_and_a_translation_round_their_sum_half_up() {
    let contrast = each(graded(1.5, -63.75), &[rgba(100, 200, 42, 77), rgba(43, 255, 0, 0)]);
    assert_eq!(contrast, [rgba(86, 236, 0, 77), rgba(1, 255, 0, 0)]);
    let pixels = [rgba(0, 1, 254, 255), rgba(255, 0, 0, 9)];
    assert_eq!(each(graded(1.0, 0.5), &pixels), [rgba(1, 2, 255, 255), rgba(255, 1, 1, 9)]);
    assert_eq!(each(graded(1.0, -0.5), &pixels), pixels);
}

/// Red takes green, green blue, blue alpha and alpha red, each with its
/// own row's translation.
#[test]
fn each_channel_reads_its_own_row() {
    let mut turned = [0.0; MATRIX_WORDS];
    for (row, column) in [(0, 1), (1, 2), (2, 3), (3, 0)] {
        turned[row * 5 + column] = 1.0;
        turned[row * 5 + 4] = (row + 1) as f64;
    }
    assert_eq!(each(turned, &[rgba(10, 20, 30, 40)]), [rgba(21, 32, 43, 14)]);
}

/// 0.5·r − 0.25·g + 0.125·b + 0.0625·a − 3.5: a negative multiplier and a
/// negative translation take their low halves from below their whole.
#[test]
fn a_row_weighs_each_byte_by_its_own_multiplier() {
    let weighed = with_row(identity(), 0, [0.5, -0.25, 0.125, 0.0625, -3.5]);
    let pixels = [rgba(100, 40, 16, 32), rgba(255, 0, 255, 255)];
    assert_eq!(each(weighed, &pixels), [rgba(41, 40, 16, 32), rgba(172, 0, 255, 255)]);
}

/// −0.25·r + 100 for r of 2, 3, 6, 201 and 255: 99.5, 99.25, 98.5, 49.75
/// and 36.25.
#[test]
fn a_fraction_below_zero_rounds_as_its_sum_does() {
    let lowered = with_row(identity(), 0, [-0.25, 0.0, 0.0, 0.0, 100.0]);
    let reds = [2, 3, 6, 201, 255];
    let pixels: Vec<u32> = reds.iter().map(|&red| rgba(red, 7, 8, 9)).collect();
    let wanted: Vec<u32> = [100, 99, 99, 50, 36].iter().map(|&red| rgba(red, 7, 8, 9)).collect();
    assert_eq!(each(lowered, &pixels), wanted);
}

/// An onion skin's tint: the tint's colour, half the pixel's alpha. A
/// pixel left no alpha keeps the colour its rows give, as a key leaves one
/// (key.wgsl) — what lays it premultiplies.
#[test]
fn a_tint_takes_its_colour_and_scales_the_alpha() {
    let mut tint = [0.0; MATRIX_WORDS];
    tint[4] = 12.0;
    tint[9] = 34.0;
    tint[14] = 56.0;
    tint[18] = 0.5;
    let pixels = [rgba(9, 99, 199, 201), rgba(1, 1, 1, 1), rgba(200, 0, 0, 0)];
    let wanted = [rgba(12, 34, 56, 101), rgba(12, 34, 56, 1), rgba(12, 34, 56, 0)];
    assert_eq!(each(tint, &pixels), wanted);
}

#[test]
fn every_channel_clamps_to_a_byte_both_ways() {
    let steep = with_row(graded(4.0, -300.0), 3, [0.0, 0.0, 0.0, 4.0, -300.0]);
    assert_eq!(each(steep, &[rgba(0, 75, 76, 200)]), [rgba(0, 0, 4, 255)]);
}

/// Multipliers at the range's end sum exactly: 32767·2 is past a byte,
/// −32767·2 + 255 below nothing, and 32767.75 against −32767.75 cancels to
/// what the third column adds.
#[test]
fn the_largest_multipliers_sum_without_wrapping() {
    assert_eq!(each(widest(), &[rgba(2, 2, 7, 9)]), [rgba(255, 0, 7, 9)]);
}

fn widest() -> Matrix {
    let mut wide = identity();
    wide = with_row(wide, 0, [32767.0, 0.0, 0.0, 0.0, 0.0]);
    wide = with_row(wide, 1, [0.0, -32767.0, 0.0, 0.0, 255.0]);
    with_row(wide, 2, [32767.75, -32767.75, 1.0, 0.0, 0.0])
}

/// Every row at the range's end over every channel, the first adding and
/// the second taking away: past what an i32 holds 256 times over.
fn steepest() -> Matrix {
    let mut steep = identity();
    steep = with_row(steep, 0, [32767.0; 5]);
    with_row(steep, 1, [-32767.0, -32767.0, -32767.0, -32767.0, 0.0])
}

#[test]
fn each_case_reads_its_own_matrix() {
    let matrices = [graded(1.0, 10.0), graded(1.0, -10.0)];
    let pixel = rgba(50, 60, 70, 80);
    assert_eq!(
        through(&matrices, &[(0, pixel), (1, pixel)]),
        [rgba(60, 70, 80, 80), rgba(40, 50, 60, 80)]
    );
}

/// A matrix's words are its values in Q.16 as an i32's bits, below 2^15 in
/// magnitude and numbers.
#[test]
fn a_matrix_is_its_words_in_range_and_nothing_past_it() {
    let words = matrix_words(&with_row(identity(), 0, [1.0, -0.5, 0.0, 0.0, -32767.0]))
        .expect("in range");
    assert_eq!(&words[..6], [65536, 0xffff_8000, 0, 0, 0x8001_0000, 0]);
    for past in [32768.0, -32768.0, f64::NAN, f64::INFINITY] {
        assert!(matrix_words(&with_row(identity(), 3, [0.0, 0.0, 0.0, 1.0, past])).is_none());
    }
}

/// Four matrices with no exact sums — a turn of the colours, a contrast, a
/// tint and one that mixes every channel into every other.
fn pinned() -> [Matrix; 4] {
    let turned = [
        0.7713, 0.5521, -0.3234, 0.0, 0.0, //
        -0.1782, 1.1004, 0.0778, 0.0, 0.0, //
        0.2161, -0.6539, 1.4378, 0.0, 0.0, //
        0.0, 0.0, 0.0, 1.0, 0.0,
    ];
    let mut tint = [0.0; MATRIX_WORDS];
    tint[4] = 231.0;
    tint[9] = 17.0;
    tint[14] = 88.0;
    tint[18] = 160.0 / 255.0;
    let mixed = [
        0.3, 0.3, 0.3, 0.1, 12.7, //
        0.2, 0.5, -0.1, 0.4, -7.3, //
        -0.4, 0.2, 0.9, 0.3, 3.3, //
        0.1, -0.2, 0.3, 0.8, 5.5,
    ];
    [turned, graded(1.37, -41.2), tint, mixed]
}

/// [`pinned`] over a hashed 64 × 64 picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_matrices() {
    let matrices = pinned();
    let cases: Vec<(usize, u32)> = (0..matrices.len())
        .flat_map(|matrix| (0..64 * 64).map(move |at| (matrix, mix(at ^ 0x2545_f491))))
        .collect();
    let words = through(&matrices, &cases);
    let tinted = &words[2 * 64 * 64..3 * 64 * 64];
    assert!(tinted.iter().all(|word| word & 0xff_ffff == rgba(231, 17, 88, 0)));
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/colour-matrix", &bytes);
}

/// 🚨A byte b widened to 257·b and run on the 16-bit scale is the byte's
/// matrix once rounded back (matrix.wgsl's matrix_16): the matrices here,
/// the ledger's and those at the range's end, over a hashed picture and
/// every byte in every channel — so a chain that hands a colour its pixels
/// unrounded runs the walk's very matrix (I-226 ①).
#[test]
fn a_byte_widened_runs_the_bytes_own_matrix() {
    let mut matrices = pinned().to_vec();
    matrices.extend([
        graded(1.5, -63.75),
        graded(1.0, 0.5),
        graded(1.0, -0.5),
        with_row(graded(4.0, -300.0), 3, [0.0, 0.0, 0.0, 4.0, -300.0]),
        with_row(identity(), 0, [-0.25, 0.0, 0.0, 0.0, 100.0]),
        widest(),
        steepest(),
    ]);
    let pixels: Vec<u32> = (0..64 * 64)
        .map(|at| mix(at ^ 0x6a09_e667))
        .chain((0..256).map(|v| rgba(v, 255 - v, (v * 7) % 256, (v * 13 + 5) % 256)))
        .chain((0..256).map(|v| rgba(v, v, v, v)))
        .collect();
    let cases: Vec<(usize, u32)> = (0..matrices.len())
        .flat_map(|matrix| pixels.iter().map(move |&texel| (matrix, texel)))
        .collect();
    let bytes = through(&matrices, &cases);
    assert_eq!(through_at(1, &matrices, &cases), bytes);
    assert!(bytes.iter().any(|&word| word & 0xff == 255) && bytes.iter().any(|&word| word & 0xff == 0));
}

/// A channel on the 16-bit scale is its row's sum at 257 times a byte's
/// translation, rounded once, half up, and clamped: worked out by hand.
#[test]
fn a_pixel_on_the_16_bit_scale_rounds_its_sum_once() {
    let pixels = [[0x1234, 0xfedc, 0x0001, 0x8000]];
    assert_eq!(each_16(identity(), &pixels), pixels);
    // 1.5·c − 63.75·257: 43616.25, 0.75 and −0.75.
    let contrast = each_16(graded(1.5, -63.75), &[[40000, 10923, 10922, 0x8001]]);
    assert_eq!(contrast, [[43616, 1, 0, 0x8001]]);
    // c + 128.5.
    let lifted = each_16(graded(1.0, 0.5), &[[0, 1000, 65535, 7]]);
    assert_eq!(lifted, [[129, 1129, 65535, 7]]);
    // 20000 − 1000 + 200 + 200 − 899.5.
    let weighed = with_row(identity(), 0, [0.5, -0.25, 0.125, 0.0625, -3.5]);
    assert_eq!(each_16(weighed, &[[40000, 4000, 1600, 3200]]), [[18501, 4000, 1600, 3200]]);
    // 25700 − 0.25, − 0.5 and − 0.75.
    let lowered = with_row(identity(), 0, [-0.25, 0.0, 0.0, 0.0, 100.0]);
    let lowered = each_16(lowered, &[[1, 7, 8, 9], [2, 7, 8, 9], [3, 7, 8, 9]]);
    let reds: Vec<u32> = lowered.iter().map(|&[red, ..]| red).collect();
    assert_eq!(reds, [25700, 25700, 25699]);
}

/// A multiplier's low half over a channel's high byte passes 2^16, and
/// what passes is carried whole: 65535/65536 of 65535, 43981 and 256, and
/// 32769/65536 of 43981 (21991.17).
#[test]
fn what_a_low_half_carries_is_kept() {
    let just_under = graded(65535.0 / 65536.0, 0.0);
    let pixels = [[65535, 0xabcd, 256, 0x4321]];
    assert_eq!(each_16(just_under, &pixels), [[65534, 43980, 256, 0x4321]]);
    let half_past = with_row(identity(), 0, [32769.0 / 65536.0, 0.0, 0.0, 0.0, 0.0]);
    assert_eq!(each_16(half_past, &[[0xabcd, 1, 2, 3]]), [[21991, 1, 2, 3]]);
}

/// A row whose high bytes alone weigh 2^22 or past it is past the scale on
/// their side, whatever the rest: 32767 of 0x8100 and 0xff00 less 0x0100
/// one way and the other — and four channels of 0xffff at the range's end,
/// past what an i32 holds 256 times over, the same.
#[test]
fn a_sum_past_the_scale_by_its_high_bytes_is_clamped_by_their_sign() {
    let wide = with_row(widest(), 2, [32767.0, -32767.0, 0.0, 0.0, 0.0]);
    let pixels = [
        [3, 2, 0, 9],
        [0x8100, 0x8100, 0, 9],
        [0xff00, 0x0100, 0, 9],
        [0x0100, 0xff00, 0, 9],
    ];
    let wanted = [
        [65535, 1, 32767, 9],
        [65535, 0, 0, 9],
        [65535, 0, 65535, 9],
        [65535, 0, 0, 9],
    ];
    assert_eq!(each_16(wide, &pixels), wanted);
    let whitest = [[0xffff; 4]];
    assert_eq!(each_16(steepest(), &whitest), [[65535, 0, 65535, 65535]]);
}
