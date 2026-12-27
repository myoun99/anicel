//! The turn in HLS on a real GPU, checked against what is worked out by hand
//! from hls.wgsl's head and against the ledger — never against a CPU copy of
//! the formula (`kernels/mod.rs` has why; the one the app's eyedropper keeps
//! is held against this kernel on the app's side). The turns are the app's
//! to make; these are made to put one question each.

use std::sync::OnceLock;

use super::tests::{Pixel, hashed, law, pinned, through_law};
use super::{HEXCONE_WGSL, HLS_WGSL, HLS_WORDS, hls_words};

use crate::testing::assert_pinned;

type Turn = [u32; HLS_WORDS];

const ONE: u32 = 1 << 16;
const FULL: u32 = 65535;

const HUE_OVER: u32 = 1;
const LIGHT_OVER: u32 = 2;
const CHROMA_OVER: u32 = 4;

/// Red's, as light as 50000 of 131070, its channels 30000 of the 50000 there
/// is room for apart.
const BRICK: Pixel = [40000, 10000, 10000, 300];
const GREY: Pixel = [10000, 10000, 10000, 7];

/// Each pixel through its turn on the GPU, and the pixels that came out.
fn through(cases: &[(Turn, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let law = LAW.get_or_init(|| law("hls_16(pixel)", HLS_WORDS, &[HEXCONE_WGSL, HLS_WGSL]));
    let held = |&(turn, pixel): &(Turn, Pixel)| (hls_words(turn).expect("a turn in range"), pixel);
    through_law(law, &cases.iter().map(held).collect::<Vec<_>>())
}

/// `pixel` with what `does` says of it turned over.
fn over(does: u32, pixel: Pixel) -> Pixel {
    through(&[([does, ONE], pixel)])[0]
}

/// Nothing turned over a colour is itself, and its hue and its lightness are
/// its red, green and blue so — but for one where a hue is told no finer.
#[test]
fn a_hue_and_a_lightness_turned_over_are_the_channels_turned_over() {
    let of: Vec<Pixel> = hashed(1 << 14).collect();
    let turned = |does| through(&of.iter().map(|&pixel| ([does, ONE], pixel)).collect::<Vec<_>>());
    assert!(turned(0) == of);
    for (was, is) in of.iter().zip(turned(HUE_OVER | LIGHT_OVER)) {
        let near = (0..3).all(|at| is[at].abs_diff(FULL - was[at]) <= 1);
        assert!(near && is[3] == was[3], "{was:?}: {is:?}");
    }
}

#[test]
fn a_hue_turned_over_is_the_one_across_from_it() {
    assert_eq!(over(HUE_OVER, [60000, 40000, 20000, 300]), [20000, 40000, 60000, 300]);
    assert_eq!(over(HUE_OVER, BRICK), [10000, 40000, 40000, 300]);
    assert_eq!(over(HUE_OVER, GREY), GREY);
}

/// 131070 less 50000 is 81070, the channels as far apart as they were.
#[test]
fn a_lightness_turned_over_is_what_was_left_to_white() {
    assert_eq!(over(LIGHT_OVER, BRICK), [55535, 25535, 25535, 300]);
    assert_eq!(over(LIGHT_OVER, GREY), [55535, 55535, 55535, 7]);
}

/// Of the 50000 there is room for, the 20000 it did not have; all of its
/// room is a grey, and a grey stays one.
#[test]
fn a_saturation_turned_over_is_what_was_left_of_its_room() {
    assert_eq!(over(CHROMA_OVER, BRICK), [35000, 15000, 15000, 300]);
    assert_eq!(over(CHROMA_OVER, [40000, 0, 0, 300]), [20000, 20000, 20000, 300]);
    assert_eq!(over(CHROMA_OVER, GREY), GREY);
    assert_eq!(over(LIGHT_OVER | CHROMA_OVER, BRICK), [50535, 30535, 30535, 300]);
}

#[test]
fn a_part_of_it_is_laid_over_what_was() {
    assert_eq!(through(&[([LIGHT_OVER, ONE / 2], BRICK)]), [[47768, 17768, 17768, 300]]);
    assert_eq!(through(&[([LIGHT_OVER, 0], BRICK)]), [BRICK]);
}

#[test]
fn a_turn_is_its_words_in_range_and_nothing_past_it() {
    assert_eq!(hls_words([7, ONE]), Some([7, ONE]));
    for past in [[8, ONE], [7, ONE + 1]] {
        assert_eq!(hls_words(past), None, "{past:?}");
    }
}

/// Turns with no exact sums over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_turns_in_hls() {
    assert_pinned("effects/hls-turn", &pinned(&[[7, 50001], [5, ONE], [4, 40000]], through));
}
