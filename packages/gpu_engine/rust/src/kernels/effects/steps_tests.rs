//! The cut to steps on a real GPU, checked against what is worked out by
//! hand from steps.wgsl's head — never against a CPU copy of the formula
//! (`kernels/mod.rs` has why; the one the app's eyedropper keeps is held
//! against this kernel on the app's side).

use std::sync::OnceLock;

use super::tests::{Pixel, law, pinned, through_law};
use super::{STEPS_WGSL, STEPS_WORDS, steps_words};
use crate::kernels::shared::LUMA_WGSL;
use crate::testing::assert_pinned;

type Steps = [u32; STEPS_WORDS];

const FULL: u32 = 65535;

/// Each pixel through its cut on the GPU, and the pixels that came out.
fn through(cases: &[(Steps, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let law = LAW.get_or_init(|| law("steps_16(pixel)", STEPS_WORDS, &[LUMA_WGSL, STEPS_WGSL]));
    let held = |&(steps, pixel): &(Steps, Pixel)| (steps_words(steps).expect("steps there are"), pixel);
    through_law(law, &cases.iter().map(held).collect::<Vec<_>>())
}

fn one(steps: Steps, pixel: Pixel) -> Pixel {
    through(&[(steps, pixel)])[0]
}

fn whitest(from: u32) -> impl Fn(Pixel) -> Pixel {
    move |pixel| one([0, from], pixel)
}

/// Red is as bright as 0.2126 of white, 13933, green as 46871 and blue as
/// 4732.
#[test]
fn as_bright_as_it_says_is_white_and_all_else_black() {
    let (white, black) = ([FULL, FULL, FULL, 300], [0, 0, 0, 300]);
    for (pixel, bright) in [([FULL, 0, 0, 300], 13933), ([0, FULL, 0, 300], 46871), ([0, 0, FULL, 300], 4732)] {
        assert_eq!(whitest(bright)(pixel), white, "{pixel:?}");
        assert_eq!(whitest(bright + 1)(pixel), black, "{pixel:?}");
    }
    assert_eq!(whitest(FULL)([FULL, FULL, FULL, 300]), white, "white itself, however bright is asked");
    assert_eq!(whitest(FULL)([FULL, FULL, 60000, 300]), black);
    assert_eq!(whitest(1)([0, 0, 0, 300]), black);
}

/// Of three, a third of the way is the middle's first, and two thirds, 170
/// of a byte's 255, the last's.
#[test]
fn a_channel_goes_to_the_step_its_share_falls_in() {
    assert_eq!(one([1, 3], [21844, 21845, 43689, 300]), [0, 32768, 32768, 300]);
    assert_eq!(one([1, 3], [43690, FULL, 0, 300]), [FULL, FULL, 0, 300]);
    assert_eq!(one([1, 2], [32767, 32768, 20000, 300]), [0, FULL, 0, 300]);
    // 36 and 37 of 255 of seven, 42.5 of 255 apart.
    assert_eq!(one([1, 7], [36 * 257, 37 * 257, 219 * 257, 300]), [0, 10923, FULL, 300]);
}

#[test]
fn a_cut_is_one_of_two_with_steps_a_byte_can_tell() {
    for good in [[0, 0], [0, FULL], [1, 2], [1, 255]] {
        assert_eq!(steps_words(good), Some(good));
    }
    for past in [[0, FULL + 1], [1, 1], [1, 256], [2, 7]] {
        assert_eq!(steps_words(past), None, "{past:?}");
    }
}

/// Cuts over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_cuts() {
    let cuts: [Steps; 4] = [[0, 32768], [1, 5], [1, 100], [1, 255]];
    assert_pinned("effects/steps", &pinned(&cuts, through));
}
