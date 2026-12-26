//! A colour made stronger where it is weak on a real GPU, checked against
//! what is worked out by hand from vibrance.wgsl's head and against the
//! ledger — never against a CPU copy of the kernel (`kernels/mod.rs` has
//! why; the one the app's eyedropper keeps is held against this kernel on
//! the app's side).

use std::sync::OnceLock;

use super::change_tests::oklab_table;
use super::tests::{Pixel, hashed, law, pinned, through_table};
use super::{HEXCONE_WGSL, LINEAR_WGSL, OKLAB_WGSL, VIBRANCE_NAMED, VIBRANCE_WGSL, VIBRANCE_WORDS, vibrance_words};

use crate::testing::assert_pinned;

type Moved = [u32; VIBRANCE_WORDS];

const ONE: i32 = 1 << 16;
const FULL: u32 = 65535;

const fn moved(vibrance: i32, saturation: i32) -> Moved {
    [vibrance as u32, saturation as u32]
}

fn named(words: Moved) -> [u32; VIBRANCE_NAMED] {
    [&words[..], &oklab_table()[..]].concat().try_into().expect("as many as the law takes")
}

/// Each pixel through its vibrance and its saturation on the GPU.
fn livened(cases: &[(Moved, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let sources = [HEXCONE_WGSL, LINEAR_WGSL, OKLAB_WGSL, VIBRANCE_WGSL];
    let law = LAW.get_or_init(|| law("vibrance_16(pixel)", VIBRANCE_WORDS, &sources));
    for &(words, _) in cases {
        assert!(vibrance_words(named(words)).is_some(), "a vibrance in range");
    }
    through_table(law, &oklab_table(), cases)
}

/// The value that shows `light`, by sRGB's curve.
fn shown(light: f64) -> f64 {
    65535.0 * if light <= 0.0031308 { light * 12.92 } else { 1.055 * libm::pow(light, 1.0 / 2.4) - 0.055 }
}

/// The straight colour as light as 0.6, `red` and `yellow` in OKLab, by
/// Ottosson's figures.
fn lying(red: f64, yellow: f64) -> [f64; 3] {
    let cones = [
        0.6 + 0.396_337_78 * red + 0.215_803_76 * yellow,
        0.6 - 0.105_561_35 * red - 0.063_854_17 * yellow,
        0.6 - 0.089_484_18 * red - 1.291_485_5 * yellow,
    ]
    .map(|cone| cone * cone * cone);
    [
        [4.076_741_7, -3.307_711_6, 0.230_969_93],
        [-1.268_438, 2.609_757_4, -0.341_319_4],
        [-0.004_196_09, -0.703_418_6, 1.707_614_7],
    ]
    .map(|row: [f64; 3]| shown(row[0] * cones[0] + row[1] * cones[1] + row[2] * cones[2]))
}

/// A colour 0.04 strong, a tenth of the way to where a vibrance ends, its
/// hue at `degrees`, comes out `times` as strong.
fn assert_goes(words: Moved, degrees: f64, times: f64) {
    let (sin, cos) = degrees.to_radians().sin_cos();
    let at = |strong: f64| lying(strong * cos, strong * sin);
    let [r, g, b] = at(0.04).map(|channel| channel.round() as u32);
    let made = livened(&[(words, [r, g, b, 300])])[0];
    assert_eq!(made[3], 300);
    for (is, wants) in made.into_iter().zip(at(0.04 * times)) {
        assert!((f64::from(is) - wants).abs() < 40.0, "{degrees}: {made:?}, not {:?}", at(0.04 * times));
    }
}

/// To a third of a byte, as OKLab has it back.
#[test]
fn a_colour_nothing_moves_is_itself() {
    let cases: Vec<_> = hashed(1 << 14).map(|pixel| (moved(0, 0), pixel)).collect();
    for ((_, was), is) in cases.iter().zip(livened(&cases)) {
        assert!((0..3).all(|at| is[at].abs_diff(was[at]) < 86) && is[3] == was[3], "{was:?}: {is:?}");
    }
}

/// Nine tenths of the way of a hue no skin has; half of that of a skin's, at
/// 55 degrees, and the more the farther from it: 30 degrees off the fourth
/// power of the cosine is 9 of 16.
#[test]
fn a_vibrance_goes_as_far_as_a_colour_is_weak_and_a_skin_s_half_so_far() {
    for degrees in [150.0, 235.0, 320.0] {
        assert_goes(moved(ONE, 0), degrees, 1.9);
        assert_goes(moved(-ONE, 0), degrees, 0.1);
    }
    assert_goes(moved(ONE, 0), 55.0, 1.45);
    assert_goes(moved(-ONE / 2, 0), 55.0, 0.775);
    for degrees in [25.0, 85.0] {
        assert_goes(moved(ONE, 0), degrees, 1.0 + 0.9 * (1.0 - 9.0 / 32.0));
    }
}

#[test]
fn a_saturation_is_of_every_colour_alike_and_after_the_other() {
    for degrees in [55.0, 145.0, 235.0, 325.0] {
        assert_goes(moved(0, ONE), degrees, 2.0);
        assert_goes(moved(0, -ONE), degrees, 0.0);
    }
    assert_goes(moved(ONE, ONE / 2), 235.0, 1.9 * 1.5);
}

/// Blue is 0.3132 strong, 0.217 of the way left: by none of that it is as
/// strong as it was.
#[test]
fn a_strong_colour_is_moved_little_and_a_grey_not_at_all() {
    let [r, g, b, _] = livened(&[(moved(-ONE, 0), [0, 0, FULL, 300])])[0];
    // (0.45201, −0.03246 · 0.783, −0.31153 · 0.783) in OKLab.
    for (is, wants) in [r, g, b].into_iter().zip([1422, 14696, 56134]) {
        assert!(is.abs_diff(wants) < 120, "{r} {g} {b}");
    }
    for way in [ONE, -ONE] {
        for level in [0, 777, 30000, FULL] {
            let grey = livened(&[(moved(way, way), [level, level, level, 300])])[0];
            assert!(grey[..3].iter().all(|&is| is.abs_diff(level) <= 10), "{level}: {grey:?}");
        }
    }
}


#[test]
fn a_vibrance_goes_no_farther_than_the_whole_way() {
    let good = named(moved(ONE, -ONE));
    assert!(vibrance_words(good).is_some());
    for (word, is) in [(0, ONE as u32 + 1), (1, (-ONE - 1) as u32), (VIBRANCE_WORDS + 1, 0)] {
        let mut words = good;
        words[word] = is;
        assert!(vibrance_words(words).is_none(), "word {word}");
    }
}

/// Vibrances over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_vibrances() {
    let ways = [moved(40000, 0), moved(-50000, 0), moved(30000, 20000), moved(0, -25000)];
    assert_pinned("effects/vibrance", &pinned(&ways, livened));
}
